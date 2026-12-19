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
                Headline(bytes: $0.cleanableBytes, caption: "of build data, package caches, app web caches and AI models. BareMac suggests \(Format.bytes($0.suggestedBytes)).")
            },
            copy: ModuleCopy(
                readyTitle: "Find developer and AI files",
                readyMessage: "BareMac checks the folders Xcode, package managers, Chromium-based apps and local AI tools use for files they can make again. Models are never picked for you.",
                emptyTitle: "Nothing to clean here",
                emptyMessage: "No build data, package caches, app web caches or local AI models were found.",
                accents: ["hammer", "shippingbox", "cpu"]
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                List {
                    ForEach(result.sections.filter { !$0.items.isEmpty }) { section in
                        Section {
                            ForEach(section.items) { item in
                                ItemRow(item: item, isChecked: store.isChecked(item), badges: badges(item)) {
                                    store.toggle(item)
                                }
                                .contextMenu {
                                    Button("Always Leave Out") {
                                        model.ignore(item.url)
                                        model.scan(.developer)
                                    }
                                }
                            }
                        } header: {
                            SectionTitle(
                                title: section.title,
                                subtitle: section.explanation,
                                bytes: section.items.totalBytes,
                                state: section.items.contains(where: \.isCleanable) ? .some(store.state(of: section.items)) : .none,
                                onSetAll: { store.set(section.items, to: $0) }
                            )
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
    }

    private func badges(_ item: FoundItem) -> [Tag] {
        var tags: [Tag] = []
        if item.isSuggested { tags.append(Tag(text: "Safe to clean", symbol: "checkmark.shield", tint: .green)) }
        if item.url.path.contains("/.ollama/") || item.url.path.contains("/huggingface/") || item.url.path.contains("lm-studio") || item.url.path.contains(".lmstudio") {
            tags.append(Tag(text: "Model", tint: .purple))
        }
        return tags
    }
}
