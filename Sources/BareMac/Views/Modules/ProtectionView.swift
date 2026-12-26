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
        case background = "Background"
        case permissions = "Permissions"
        var id: String { rawValue }
    }

    var body: some View {
        let store = model.protection
        let flagged = store.audit.value?.flagged.count
        ModuleScaffold(
            module: .protection,
            state: store.audit.moduleState { _ in false },
            headline: flagged.map { count in
                Headline(text: count == 0 ? "Nothing unusual" : "\(count)", caption: count == 0 ? "" : "to look at")
            },
            copy: ModuleCopy(
                readyTitle: "Check what runs in the background",
                readyMessage: "BareMac reads every login and background item, checks who signed the program it starts, and points out the signs malware and adware leave. macOS's own XProtect keeps scanning for known malware too.",
                emptyTitle: "", emptyMessage: ""
            ),
            rescanProgress: store.audit.isRunning && store.audit.value != nil ? store.audit.progress : nil
        ) {
            Segments(options: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab).frame(width: 240)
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
                ForEach(result.findings.sorted { $0.level > $1.level }) { finding in
                    HStack(spacing: 12) {
                        Image(systemName: symbol(finding.level))
                            .foregroundStyle(color(finding.level))
                            .font(.title3)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(BundleID.displayName(for: finding.label)).font(.body.weight(.medium)).lineLimit(1)
                            // Only what needs a decision explains itself; the rest is on hover.
                            if finding.level >= .worth, let reason = finding.reasons.first {
                                Text(reason).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                            if let program = finding.programPath { PathLine(path: program) }
                        }
                        Spacer()
                        if finding.level >= .worth { Button("Show") { Workspace.reveal(finding.plistURL) }.clearButton().help("Show its settings file in Finder") }
                    }
                    .listRowSeparator(.hidden)
                    .contextMenu { ItemMenu(url: finding.plistURL) }
                    .help(([finding.label, finding.origin.plainName, finding.signature?.plainDescription].compactMap { $0 } + finding.reasons).joined(separator: "\n"))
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
        case .fine, .note: Neutral.stone
        case .worth: Neutral.ochre
        case .suspicious: Neutral.clay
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
                                }
                            }
                        } header: {
                            HStack {
                                Label(service.title, systemImage: service.symbol)
                                Spacer()
                                Button("Change") { Workspace.openPrivacySettings(anchor: service.settingsAnchor) }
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
