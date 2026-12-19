import BareMacCore
import ServiceManagement
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.history
        let batches = store.batches
        ModuleScaffold(
            module: .history,
            state: batches.isEmpty ? .empty : .content,
            headline: Headline(bytes: nil, text: Format.count(batches.count, "clean"), caption: "Each one is written to a plain-text log you can read. Put anything back with one click."),
            copy: ModuleCopy(
                readyTitle: "",
                readyMessage: "",
                emptyTitle: "Nothing moved yet",
                emptyMessage: "When BareMac moves something to the Trash or turns a background item off, it shows up here with a way to undo it.",
                emptySymbol: "clock.arrow.circlepath",
                accents: ["arrow.uturn.backward", "doc.text"]
            )
        ) {
            Button("Show Log in Finder") { Workspace.reveal(model.log.fileURL) }
                .secondaryButton()
                .disabled(!FileManager.default.fileExists(atPath: model.log.fileURL.path))
        } content: {
            List {
                ForEach(batches) { batch in
                    Section {
                        ForEach(batch.records) { record in
                            HistoryRow(record: record, status: store.status(of: record))
                        }
                    } header: {
                        HStack {
                            SectionTitle(
                                title: title(batch),
                                subtitle: "\(Format.dateTime(batch.date)) · \(Format.count(batch.records.count, "item"))",
                                bytes: batch.kind == .trashed ? batch.bytes : nil
                            )
                            let restorable = store.restorable(in: batch)
                            if batch.kind == .trashed, restorable.count > 1 {
                                Button("Put All Back") { model.restore(restorable) }
                                    .secondaryButton()
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
        }
        .onAppear { model.history.reload(log: model.log) }
    }

    private func title(_ batch: HistoryStore.Batch) -> String {
        switch batch.kind {
        case .trashed: "\(batch.origin): moved \(Format.bytes(batch.bytes)) to the Trash"
        case .startupItemTurnedOff: "Turned off a background item"
        case .startupItemTurnedOn: "Turned on a background item"
        case .restored: "Put back"
        }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    let record: ActionRecord
    let status: HistoryStore.RecordStatus

    var body: some View {
        HStack(spacing: 10) {
            ItemIcon(url: URL(filePath: status == .inTrash ? (record.trashedPath ?? record.originalPath) : record.originalPath), size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(record.label).lineLimit(1).help(record.label)
                Text(Format.path(record.originalPath, home: model.environment.home))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(record.originalPath)
            }
            Spacer()
            if record.kind == .trashed { SizeLabel(bytes: record.bytes) }
            switch status {
            case .inTrash:
                Button("Put Back") { model.restore([record]) }
                    .secondaryButton()
                    .accessibilityLabel("Put back \(record.label)")
            case .restored:
                Tag(text: "Put back", symbol: "checkmark", tint: .green)
            case .gone:
                Tag(text: "No longer in the Trash", tint: .secondary)
                    .help("The Trash was emptied, so this can't come back.")
            case .startupChange:
                EmptyView()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AppDelegate.menuBarKey) private var showsMenuBar = true
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(AutoScan.key) private var autoScan = AutoScan.weekly.rawValue

    var body: some View {
        TabView {
            Form {
                Section("Menu bar") {
                    Toggle("Show BareMac in the menu bar", isOn: $showsMenuBar)
                    Text("A small panel with live storage, memory, processor, battery and network numbers. It reads them only while it's open.")
                        .font(.callout).foregroundStyle(.secondary)
                    Toggle("Open BareMac when you log in", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                    if let loginError {
                        Text(loginError).font(.callout).foregroundStyle(.red)
                    }
                }
                Section("Smart Scan") {
                    Picker("Scan automatically", selection: $autoScan) {
                        ForEach(AutoScan.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Text("BareMac measures on its own while it's open or in the menu bar, and sends one notification when something is worth a look. It never moves anything until you review.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Section("Large & Old Files") {
                    Picker("Show files bigger than", selection: Binding(get: { model.largeFiles.minimumMB }, set: { model.largeFiles.minimumMB = $0 })) {
                        ForEach(LargeFilesStore.thresholds, id: \.self) { Text(Format.bytes(Int64($0) * 1_000_000)).tag($0) }
                    }
                }
                Section("Duplicates") {
                    Picker("Compare files bigger than", selection: Binding(get: { model.duplicates.minimumKB }, set: { model.duplicates.minimumKB = $0 })) {
                        ForEach(DuplicatesStore.thresholds, id: \.self) { Text(Format.bytes(Int64($0) * 1_000)).tag($0) }
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Section("Full Disk Access") {
                    LabeledContent("Status", value: model.hasFullDiskAccess ? "Allowed" : "Not allowed")
                    Text("With Full Disk Access, BareMac can measure your Trash, device backups and App Store app caches. It only reads names and sizes.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Open Privacy & Security Settings") { Workspace.openFullDiskAccessSettings() }
                }
                Section("Network") {
                    Label("BareMac never connects to the internet. No analytics, no update checks, no license checks.", systemImage: "wifi.slash")
                }
                Section("Action log") {
                    LabeledContent("Location", value: Format.path(model.log.fileURL, home: model.environment.home))
                    Button("Show in Finder") { Workspace.reveal(model.log.fileURL) }
                        .disabled(!FileManager.default.fileExists(atPath: model.log.fileURL.path))
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Privacy", systemImage: "hand.raised") }

            Form {
                Section("Always leave out") {
                    if model.ignoreList.paths.isEmpty {
                        Text("Nothing yet. Right-click an item and choose Always Leave Out.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.ignoreList.paths, id: \.self) { path in
                        HStack {
                            Text(Format.path(path, home: model.environment.home)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("Remove") { model.unignore(path) }.buttonStyle(.link)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Leave Out", systemImage: "eye.slash") }

            Form {
                Section {
                    Toggle("Advanced mode", isOn: $advancedMode)
                    Text(AdvancedMode.explanation)
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } footer: {
                    Text("Off by default. Each Advanced task shows its exact command first, and macOS asks for your password for that one task. No helper tool stays installed.")
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
        .frame(width: 560, height: 460)
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "macOS didn't allow that: \(error.localizedDescription)"
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Advanced mode unlocks tasks that need your password or remove things for good.
enum AdvancedMode {
    static let key = "advancedMode"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    static let explanation = "Turns on maintenance tasks that need your administrator password (flush DNS, rebuild the Spotlight index, remove local Time Machine snapshots), plus Empty the Trash, Low Power Mode and a few tasks that remove files for good. Each one still asks before it runs."
}
