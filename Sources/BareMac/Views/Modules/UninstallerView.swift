import BareMacCore
import SwiftUI

struct UninstallerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var store = model.uninstaller
        let apps = store.apps(model.context)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                SearchField(prompt: "Search apps", text: $store.search)
                    .padding([.horizontal, .top], 14)
                    .accessibilityLabel("Search installed apps")
                Segments(options: UninstallerStore.Filter.allCases.map { ($0, $0.rawValue) }, selection: $store.filter)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .help("Unused: no sign of use in six months. Intel: needs Rosetta on Apple silicon.")
                if model.inventory.value == nil {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Listing installed apps…").font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(apps, selection: appSelection(apps)) { app in
                        row(app, isSelected: store.selectedAppID == app.id)
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if apps.isEmpty {
                            Text(store.search.isEmpty ? "No apps you can remove were found." : "No apps match “\(store.search)”.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(width: 290)
            
            Rectangle().fill(Neutral.ivory.opacity(0.08)).frame(width: 1)

            detail
        }
        .onAppear { store.loadFacts(model.context) }
        .onChange(of: model.inventory.value?.apps.count) { store.loadFacts(model.context) }
    }

    private func row(_ app: InstalledApp, isSelected: Bool) -> some View {
        let facts = model.uninstaller.facts[app.id]
        return HStack(spacing: 10) {
            ItemIcon(url: app.url, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text(facts.map(use) ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .tag(app.id)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear.rowHighlight(isSelected).padding(.horizontal, 10))
        .help(caption(app, facts: facts))
        .accessibilityElement(children: .combine)
    }

    /// Only what there's evidence for: a missing record isn't "never opened".
    private func use(_ facts: AppFacts) -> String {
        switch facts.background {
        case .safariExtension: "Safari extension"
        case .other: "Works in the background"
        case nil: facts.lastUsed.map { "Used \(Format.relative($0))" } ?? "No record of use"
        }
    }

    private func caption(_ app: InstalledApp, facts: AppFacts?) -> String {
        var parts: [String] = []
        if let version = app.version { parts.append("Version \(version)") }
        if let facts {
            if let added = facts.added { parts.append("added \(Format.day(added))") }
            if facts.isIntelOnly { parts.append("Intel") }
        }
        return parts.isEmpty ? app.bundleIdentifier : parts.joined(separator: " · ")
    }

    private func appSelection(_ apps: [InstalledApp]) -> Binding<String?> {
        Binding(
            get: { model.uninstaller.selectedAppID },
            set: { id in
                if let id, let app = apps.first(where: { $0.id == id }) {
                    model.uninstaller.select(app, context: model.context)
                }
            }
        )
    }

    @ViewBuilder
    private var detail: some View {
        let store = model.uninstaller
        let state: ModuleState = store.selectedAppID == nil ? .notScanned : store.footprint.moduleState { $0.allItems.isEmpty }
        ModuleScaffold(
            module: .uninstaller,
            state: state,
            headline: store.result.map { Headline(bytes: $0.bytes, caption: $0.app.name) },
            copy: ModuleCopy(
                readyTitle: "Pick an app",
                readyMessage: "BareMac lists the app and every file it made, matched by its app ID. You see each one before anything moves.",
                emptyTitle: "Nothing found",
                emptyMessage: "BareMac couldn't find this app's files."
            )
        ) {
            if let footprint = store.result {
                List {
                    if !footprint.notes.isEmpty || footprint.isRunning {
                        Section {
                            ForEach(footprint.notes, id: \.self) { note in
                                Label(note, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                            }
                            if footprint.isRunning {
                                HStack {
                                    Label("\(footprint.app.name) is open.", systemImage: "exclamationmark.circle")
                                    Spacer()
                                    Button("Quit \(footprint.app.name)") {
                                        Workspace.quit(bundleIdentifier: footprint.app.bundleIdentifier)
                                        Task {
                                            try? await Task.sleep(for: .seconds(1.5))
                                            await model.refreshRunningApps()
                                            model.uninstaller.rescan(model.context)
                                        }
                                    }
                                    .clearButton()
                                }
                            }
                        }
                    }
                    Section("The app") {
                        ItemRow(item: footprint.bundleItem, isChecked: store.isChecked(footprint.bundleItem)) {
                            store.toggle(footprint.bundleItem)
                        }
                        if footprint.bundleItem.infoReason?.contains("App Management") == true || footprint.bundleItem.infoReason?.contains("all users") == true {
                            Button("Open App Management Settings") { Workspace.openAppManagementSettings() }
                                .buttonStyle(.link)
                        }
                    }
                    if !footprint.relatedItems.isEmpty {
                        Section {
                            ForEach(footprint.relatedItems) { item in
                                ItemRow(item: item, isChecked: store.isChecked(item), badges: item.isSuggested ? [] : [Tag(text: "Check", tint: Neutral.ochre)], showOwnerIcon: false) {
                                    store.toggle(item)
                                }
                            }
                        } header: {
                            SectionTitle(
                                title: "Files it made",
                                subtitle: nil,
                                bytes: footprint.relatedItems.totalBytes,
                                state: .some(store.state(of: footprint.relatedItems)),
                                onSetAll: { store.set(footprint.relatedItems, to: $0) }
                            )
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
    }
}
