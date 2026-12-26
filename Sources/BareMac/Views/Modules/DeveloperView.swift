import BareMacCore
import SwiftUI

struct DeveloperView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.developer
        let state = store.task.moduleState { $0.allItems.isEmpty }
        ModuleScaffold(
            module: .developer,
            state: state,
            headline: store.result.map {
                Headline(bytes: $0.cleanableBytes, caption: "of build files and models")
            },
            copy: ModuleCopy(
                readyTitle: "Find developer and AI files",
                readyMessage: "BareMac checks the folders Xcode, package managers, Chromium-based apps and local AI tools use for files they can make again. Models are never picked for you.",
                emptyTitle: "Nothing to clean",
                emptyMessage: "No build data, package caches, app web caches or local AI models were found."
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                CategoryBrowser(categories: result.sections.filter { !$0.items.isEmpty }.map { section in
                    ItemCategory(id: section.id.rawValue, title: section.title, detail: section.explanation, symbol: symbol(section.group), items: section.items)
                }, store: store) { item in
                    model.ignore(item.url)
                    model.scan(.developer)
                }
            }
        }
    }

    private func symbol(_ group: DeveloperZone.Group) -> String {
        switch group {
        case .xcode: "hammer"
        case .packages: "shippingbox"
        case .appCaches: "globe"
        case .aiModels: "cpu"
        }
    }
}
