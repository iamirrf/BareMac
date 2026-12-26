import BareMacCore
import SwiftUI

struct SystemJunkView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.junk
        let state = store.task.moduleState { $0.allItems.isEmpty }
        ModuleScaffold(
            module: .systemJunk,
            state: state,
            headline: store.result.map { Headline(bytes: $0.cleanableBytes, caption: "of junk") },
            copy: ModuleCopy(
                readyTitle: "Find system junk",
                readyMessage: "BareMac looks only in your own Library folder. It measures every item and explains what it is before you decide.",
                emptyTitle: "Nothing to clean",
                emptyMessage: "BareMac didn't find caches, logs or damaged settings worth moving."
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                VStack(spacing: 0) {
                    if !model.hasFullDiskAccess {
                        PermissionBanner().padding(.horizontal, 18).padding(.bottom, 12)
                    }
                    CategoryBrowser(categories: result.sections.filter { !$0.items.isEmpty }.map { section in
                        ItemCategory(id: section.id.rawValue, title: section.title, detail: section.explanation, symbol: symbol(section.kind), items: section.items, notice: section.notice)
                    }, store: store)
                }
            }
        }
    }

    private func symbol(_ kind: SystemJunkResult.SectionKind) -> String {
        switch kind {
        case .userCaches: "square.stack.3d.up"
        case .appCaches: "app"
        case .logs, .systemLogs: "doc.text"
        case .brokenPreferences: "gearshape"
        case .deviceBackups: "iphone"
        case .languageFiles: "globe"
        }
    }
}

struct LeftoversView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.leftovers
        let state: ModuleState = {
            if store.result == nil, model.inventory.isRunning { return .scanning(ScanProgress(phase: "Listing installed apps")) }
            return store.task.moduleState { $0.groups.isEmpty }
        }()
        ModuleScaffold(
            module: .leftovers,
            state: state,
            headline: store.result.map { Headline(bytes: $0.cleanableBytes, caption: "from \(Format.count($0.groups.filter { !$0.isAmbiguous }.count, "removed app"))") },
            copy: ModuleCopy(
                readyTitle: "Find files from apps you removed",
                readyMessage: "BareMac matches Library files to apps by their app ID. If any installed app could still use a file, it is shown for information only.",
                emptyTitle: "No leftovers",
                emptyMessage: "Every app file BareMac found belongs to an app that is still installed."
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                CategoryBrowser(categories: result.groups.map { group in
                    ItemCategory(id: group.id, title: group.app.name, detail: group.identifier, symbol: "app.dashed", app: group.app, items: group.items, notice: group.note)
                }, store: store)
            }
        }
    }
}

struct InstallersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.installers
        ModuleScaffold(
            module: .installers,
            state: store.task.moduleState { $0.items.isEmpty && $0.hiddenFolders.isEmpty },
            headline: store.result.map { Headline(bytes: $0.cleanableBytes, caption: "in \(Format.count($0.items.count, "installer"))") },
            copy: ModuleCopy(
                readyTitle: "Find old installers",
                readyMessage: "BareMac looks in Downloads, Desktop and Documents for disk images and packages. Nothing is ticked for you.",
                emptyTitle: "No installers left over",
                emptyMessage: "There are no disk images or packages in Downloads, Desktop or Documents."
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                VStack(spacing: 0) {
                    if !result.hiddenFolders.isEmpty {
                        PermissionBanner(message: "macOS didn't let BareMac look in \(result.hiddenFolders.joined(separator: ", ")).").padding(.horizontal, 18).padding(.bottom, 12)
                    }
                    List {
                        Section {
                            ForEach(result.items) { item in
                                ItemRow(item: item, isChecked: store.isChecked(item)) { store.toggle(item) }.listRowSeparator(.hidden)
                            }
                        } header: {
                            if !result.items.isEmpty {
                                SectionTitle(title: "Installed already? You can let these go.", subtitle: nil, bytes: nil, state: .some(store.state(of: result.items)), onSetAll: { store.set(result.items, to: $0) })
                            }
                        }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
            }
        }
    }
}
