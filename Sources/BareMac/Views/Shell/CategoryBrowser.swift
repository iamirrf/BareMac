import BareMacCore
import SwiftUI

/// Kinds on the left with their size, the chosen kind's items on the right.
struct ItemCategory: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    var app: AppRef?
    let items: [FoundItem]
    var notice: String?
}

struct CategoryBrowser<Store: Checklist>: View {
    let categories: [ItemCategory]
    let store: Store
    var onIgnore: ((FoundItem) -> Void)?

    @State private var chosen: String?

    var body: some View {
        let current = categories.first { $0.id == chosen } ?? categories.first
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(categories) { category in
                        CategoryRow(category: category, isSelected: category.id == current?.id) { chosen = category.id }
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .frame(width: 236)
            Rectangle().fill(Neutral.ivory.opacity(0.08)).frame(width: 1)
            if let current { items(current) }
        }
    }

    private func items(_ category: ItemCategory) -> some View {
        let counts = Dictionary(grouping: category.items.compactMap(\.note), by: { $0 }).mapValues(\.count)
        let shared = category.items.compactMap(\.note).reduce(into: [String]()) { list, note in
            if counts[note, default: 0] > 1, !list.contains(note) { list.append(note) }
        }
        return List {
            Section {
                ForEach(category.items) { item in
                    ItemRow(item: item, isChecked: store.isChecked(item), showOwnerIcon: category.app == nil, isNoteShared: item.note.map(shared.contains) ?? false) { store.toggle(item) }
                        .contextMenu {
                            ItemMenu(url: item.url)
                            if let onIgnore { Button("Always Leave Out") { onIgnore(item) } }
                        }
                        .listRowSeparator(.hidden)
                }
                ForEach(shared, id: \.self) { note in
                    Label(note, systemImage: "exclamationmark.circle")
                        .font(.caption).foregroundStyle(Neutral.ochre)
                        .padding(.top, 6)
                        .listRowSeparator(.hidden)
                }
            } header: {
                SectionTitle(
                    title: category.title, subtitle: category.notice, bytes: nil,
                    state: category.items.contains(where: \.isCleanable) ? .some(store.state(of: category.items)) : .none,
                    onSetAll: { store.set(category.items, to: $0) }
                )
                .help(category.detail)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }
}

private struct CategoryRow: View {
    let category: ItemCategory
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let app = category.app {
                    ItemIcon(url: app.url ?? URL(filePath: "/Applications"), owner: app, size: 30, dashed: app.url == nil)
                } else {
                    Image(systemName: category.symbol).font(.system(size: 17, weight: .light)).foregroundStyle(Neutral.sand).frame(width: 30, height: 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(category.title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(Format.bytes(category.items.totalBytes)).font(.system(size: 11)).foregroundStyle(Neutral.ivory.opacity(0.5)).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Neutral.ivory.opacity(hovering && !isSelected ? 0.06 : 0)))
            .rowHighlight(isSelected, radius: 12)
        }
        .buttonStyle(QuietStyle())
        .onHover { hovering = $0 }
        .help(category.detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
