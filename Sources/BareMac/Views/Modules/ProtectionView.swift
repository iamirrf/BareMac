import AppKit
import BareMacCore
import SwiftUI

@MainActor @Observable
final class ProtectionStore {
    let audit = ScanTask<StartupAuditResult>()
    private(set) var grants: [PermissionGrant]?
    private(set) var grantsLoaded = false

    func scan(_ context: ScanContext) {
        let auditor = StartupAuditor(environment: context.environment)
        audit.run({ progress in try await auditor.audit(progress: progress) })
        loadGrants(home: context.environment.home)
    }

    func loadGrants(home: URL) {
        Task {
            grants = await Task.detached(priority: .utility) { PrivacyPermissions.grants(home: home) }.value
            grantsLoaded = true
        }
    }
}

struct ProtectionView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = Tab.background

    enum Tab: String, CaseIterable, Identifiable {
        case background = "Background items"
        case permissions = "App permissions"
        var id: String { rawValue }
    }

    var body: some View {
        let store = model.protection
        let flagged = store.audit.value?.flagged.count
        ModuleScaffold(
            module: .protection,
            state: store.audit.moduleState { _ in false },
            headline: flagged.map { count in
                Headline(text: count == 0 ? "Nothing unusual" : "\(count) to look at",
                         caption: count == 0 ? "Every background item is signed and starts from where apps normally live." : "Background items with signs that malware and adware often leave. Each one says why.")
            },
            copy: ModuleCopy(
                readyTitle: "Check what runs in the background",
                readyMessage: "BareMac reads every login and background item, checks who signed the program it starts, and points out the signs malware and adware leave. macOS's own XProtect keeps scanning for known malware too.",
                emptyTitle: "", emptyMessage: "", accents: ["shield", "lock", "checkmark.seal"]
            ),
            rescanProgress: store.audit.isRunning && store.audit.value != nil ? store.audit.progress : nil
        ) {
            Picker("Show", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 320)
        } content: {
            switch tab {
            case .background: BackgroundList(result: store.audit.value)
            case .permissions: PermissionsList(grants: store.grants, loaded: store.grantsLoaded)
            }
        }
    }
}

private struct BackgroundList: View {
    let result: StartupAuditResult?

    var body: some View {
        if let result {
            List {
                ForEach(result.findings) { finding in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: symbol(finding.level))
                            .foregroundStyle(color(finding.level))
                            .font(.title3)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(finding.label).font(.body.weight(.medium)).lineLimit(1)
                            Text(finding.origin.plainName + (finding.signature.map { " · " + $0.plainDescription } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(finding.reasons, id: \.self) { reason in
                                Text("• " + reason).font(.callout).foregroundStyle(finding.level >= .worth ? .primary : .secondary)
                            }
                            if let program = finding.programPath {
                                Text(program).font(.caption.monospaced()).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        Spacer()
                        Button("Show") { Workspace.reveal(finding.plistURL) }
                            .help("Show its settings file in Finder")
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
    }

    private func symbol(_ level: StartupFinding.Level) -> String {
        switch level {
        case .fine: "checkmark.shield"
        case .note: "info.circle"
        case .worth: "exclamationmark.circle"
        case .suspicious: "exclamationmark.triangle.fill"
        }
    }

    private func color(_ level: StartupFinding.Level) -> Color {
        switch level {
        case .fine: .green
        case .note: .secondary
        case .worth: .orange
        case .suspicious: .red
        }
    }
}

private struct PermissionsList: View {
    @Environment(AppModel.self) private var model
    let grants: [PermissionGrant]?
    let loaded: Bool

    var body: some View {
        if !loaded {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let grants {
            List {
                ForEach(PrivacyPermissions.services, id: \.key) { service in
                    let rows = grants.filter { $0.service == service.key && $0.allowed }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { grant in
                                HStack(spacing: 10) {
                                    icon(grant).resizable().frame(width: 22, height: 22)
                                    Text(name(grant)).lineLimit(1)
                                    Spacer()
                                    if let date = grant.lastModified {
                                        Text("since \(Format.day(date))").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                Label(service.title, systemImage: service.symbol)
                                Spacer()
                                Button("Change in Settings") { Workspace.openPrivacySettings(anchor: service.settingsAnchor) }
                                    .buttonStyle(.link)
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        } else {
            PermissionBanner(message: "Give BareMac Full Disk Access to see which apps can use your camera, microphone, screen and files. BareMac only reads the list.")
                .padding(28)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func appURL(_ grant: PermissionGrant) -> URL? {
        grant.clientIsBundle ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: grant.client) : nil
    }

    private func name(_ grant: PermissionGrant) -> String {
        if let url = appURL(grant) { return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "") }
        return grant.clientIsBundle ? grant.client : (grant.client as NSString).lastPathComponent
    }

    private func icon(_ grant: PermissionGrant) -> Image {
        if let url = appURL(grant) { return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)) }
        return Image(nsImage: NSWorkspace.shared.icon(forFile: grant.clientIsBundle ? "/Applications" : grant.client))
    }
}
