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
            headline: Headline(bytes: nil, text: Format.count(batches.count, "clean"), caption: ""),
            copy: ModuleCopy(
                readyTitle: "",
                readyMessage: "",
                emptyTitle: "Nothing moved yet",
                emptyMessage: "When BareMac moves something to the Trash or turns a background item off, it shows up here with a way to undo it.", emptySymbol: "hourglass"
            )
        ) {
            Button("Show Log") { Workspace.reveal(model.log.fileURL) }
                .clearButton()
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
                                subtitle: Format.dateTime(batch.date),
                                bytes: batch.kind == .trashed ? batch.bytes : nil
                            )
                            let restorable = store.restorable(in: batch)
                            if batch.kind == .trashed, restorable.count > 1 {
                                Button("Put All Back") { model.restore(restorable) }
                                    .clearButton()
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
        case .trashed: batch.origin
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
                PathLine(path: record.originalPath)
            }
            Spacer()
            if record.kind == .trashed { SizeLabel(bytes: record.bytes) }
            switch status {
            case .inTrash:
                Button("Put Back") { model.restore([record]) }
                    .clearButton()
                    .accessibilityLabel("Put back \(record.label)")
            case .restored:
                Tag(text: "Put back")
            case .gone:
                Tag(text: "Gone")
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
    @AppStorage(MenuBarNumber.key) private var numbers = ""
    @AppStorage(PathDisplay.key) private var showsPaths = false
    @AppStorage(Feedback.soundKey) private var playsSounds = true
    @AppStorage(Feedback.hapticKey) private var usesHaptics = true
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @AppStorage(AutoScan.key) private var autoScan = AutoScan.weekly.rawValue

    private enum Tab: String, CaseIterable {
        case general = "General", menuBar = "Menu Bar", privacy = "Privacy", leaveOut = "Leave Out", advanced = "Advanced"
    }
    @State private var tab = Tab.general

    var body: some View {
        VStack(spacing: 0) {
            Segments(options: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab)
                .padding(EdgeInsets(top: 6, leading: 20, bottom: 4, trailing: 20))
            switch tab {
            case .general: general
            case .menuBar: menuBar
            case .privacy: privacy
            case .leaveOut: leaveOut
            case .advanced: advanced
            }
        }
        .scrollContentBackground(.hidden)
        .frame(width: 560, height: 540)
        .foregroundStyle(Neutral.ivory)
        .tint(Neutral.gold)
        .background { SmallBackdrop() }
        .preferredColorScheme(.dark)
    }

    private var general: some View {
        Form {
            Section {
                Toggle("Open BareMac when you log in", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                if let loginError {
                    Text(loginError).font(.callout).foregroundStyle(Neutral.alert)
                }
            }
            Section("Feel") {
                Toggle("Sounds", isOn: $playsSounds).onChange(of: playsSounds) { if playsSounds { Feedback.play(.ready) } }
                Toggle("Trackpad taps", isOn: $usesHaptics).onChange(of: usesHaptics) { if usesHaptics { Feedback.play(.tap) } }
            }
            Section("Smart Scan") {
                Picker("Scan automatically", selection: $autoScan) {
                    ForEach(AutoScan.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Text("It only measures. Nothing moves until you review it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Lists") {
                Toggle("Show file locations", isOn: $showsPaths)
                Picker("Large files are bigger than", selection: Binding(get: { model.largeFiles.minimumMB }, set: { model.largeFiles.minimumMB = $0 })) {
                    ForEach(LargeFilesStore.thresholds, id: \.self) { Text(Format.bytes(Int64($0) * 1_000_000)).tag($0) }
                }
                Picker("Compare duplicates bigger than", selection: Binding(get: { model.duplicates.minimumKB }, set: { model.duplicates.minimumKB = $0 })) {
                    ForEach(DuplicatesStore.thresholds, id: \.self) { Text(Format.bytes(Int64($0) * 1_000)).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var menuBar: some View {
        Form {
            Section {
                Toggle("Show BareMac in the menu bar", isOn: $showsMenuBar)
                    .onChange(of: showsMenuBar) { model.monitor.showsNumbers = MenuBarNumber.isSampling }
            }
            Section("Numbers in the menu bar") {
                ForEach(MenuBarNumber.allCases) { number in
                    Toggle(number.title, isOn: Binding(
                        get: { MenuBarNumber.chosen(numbers).contains(number) },
                        set: { isOn in
                            numbers = MenuBarNumber.raw(MenuBarNumber.allCases.filter { $0 == number ? isOn : MenuBarNumber.chosen(numbers).contains($0) })
                            model.monitor.showsNumbers = MenuBarNumber.isSampling
                        }
                    ))
                }
                .disabled(!showsMenuBar)
            }
        }
        .formStyle(.grouped)
    }

    private var privacy: some View {
        Form {
            Section("Full Disk Access") {
                LabeledContent("Status", value: model.hasFullDiskAccess ? "Allowed" : "Not allowed")
                Text("With Full Disk Access, BareMac can measure your Trash, device backups and App Store app caches. It only reads names and sizes.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Open Privacy & Security Settings") { Workspace.openFullDiskAccessSettings() }
            }
            Section("Network") {
                Label("No account, analytics or update checks. Only Check Connection uses the network, when you press it: it looks up one address and pings your router and 1.1.1.1.", systemImage: "hand.raised")
            }
            Section("Action log") {
                LabeledContent("Location", value: Format.path(model.log.fileURL, home: model.environment.home))
                Button("Show in Finder") { Workspace.reveal(model.log.fileURL) }
                    .disabled(!FileManager.default.fileExists(atPath: model.log.fileURL.path))
            }
        }
        .formStyle(.grouped)
    }

    private var leaveOut: some View {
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
    }

    private var advanced: some View {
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
