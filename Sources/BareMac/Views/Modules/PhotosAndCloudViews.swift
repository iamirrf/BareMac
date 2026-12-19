import AppKit
import BareMacCore
import QuickLookThumbnailing
import SwiftUI

// MARK: - Similar Photos

@MainActor @Observable
final class SimilarPhotosStore: Checklist {
    let task = ScanTask<SimilarImagesResult>()
    var checked: Set<String> = []

    var result: SimilarImagesResult? { task.value }
    var items: [FoundItem] { result?.groups.flatMap(\.others) ?? [] }
    var checkedItems: [FoundItem] { items.filter { isChecked($0) } }
    var checkedBytes: Int64 { checkedItems.totalBytes }

    func scan(_ context: ScanContext) {
        let scanner = SimilarImagesScanner(environment: context.environment, policy: context.policy)
        checked = []
        task.run({ progress in try await scanner.scan(progress: progress) })
    }

    func request() -> CleanRequest {
        CleanRequest(origin: Module.similarPhotos.title, entries: checkedItems.map(CleanRequest.Entry.init))
    }
}

struct SimilarPhotosView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.similarPhotos
        ModuleScaffold(
            module: .similarPhotos,
            state: store.task.moduleState { $0.groups.isEmpty },
            headline: store.result.map { Headline(bytes: $0.reclaimableBytes, caption: "in \(Format.count($0.groups.count, "group")) of look-alike photos, out of \(Format.count($0.imagesCompared, "photo")) compared on your Mac.") },
            copy: ModuleCopy(
                readyTitle: "Find photos that look alike",
                readyMessage: "BareMac looks at images in Pictures, Desktop, Downloads and Documents with Apple's on-device Vision, comparing photos taken close together. Nothing leaves your Mac, and your Photos library isn't touched.",
                emptyTitle: "No look-alike photos", emptyMessage: "Every photo BareMac compared looks different enough to keep.",
                accents: ["photo.on.rectangle", "camera", "sparkles"]
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(result.groups) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("\(group.others.count + 1) similar photos").font(.headline)
                                    Spacer()
                                    Button("Select All but the Best") { store.set(group.others, to: true) }
                                        .buttonStyle(.link)
                                }
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        PhotoTile(item: group.best, isBest: true, isChecked: false) {}
                                        ForEach(group.others) { item in
                                            PhotoTile(item: item, isBest: false, isChecked: store.isChecked(item)) { store.toggle(item) }
                                        }
                                    }
                                }
                            }
                            .padding(18)
                            .glass(.rounded(20))
                        }
                    }
                    .padding(28)
                }
            }
        }
    }
}

private struct PhotoTile: View {
    let item: FoundItem
    let isBest: Bool
    let isChecked: Bool
    let onToggle: () -> Void
    @State private var thumbnail: NSImage?

    var body: some View {
        Button(action: onToggle) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFill() } else { Color.secondary.opacity(0.15) }
                    }
                    .frame(width: 150, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if isBest {
                        Tag(text: "Keep", symbol: "star.fill", tint: .yellow).padding(6)
                    } else {
                        Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                            .font(.title3).foregroundStyle(isChecked ? Color.accentColor : .white)
                            .shadow(radius: 2).padding(6)
                    }
                }
                Text(item.name).font(.caption).lineLimit(1).frame(width: 150, alignment: .leading)
                Text(Format.bytes(item.bytes)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(isBest || !item.isCleanable)
        .contextMenu {
            Button("Show in Finder") { Workspace.reveal(item.url) }
        }
        .task(id: item.url) {
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 300, height: 224), scale: 2, representationTypes: .thumbnail)
            thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
        .accessibilityLabel("\(item.name), \(Format.spokenBytes(item.bytes))\(isBest ? ", kept" : isChecked ? ", selected" : "")")
    }
}

// MARK: - Cloud

@MainActor @Observable
final class CloudStore {
    let task = ScanTask<CloudResult>()
    var selected: Set<String> = []
    var message: String?

    var result: CloudResult? { task.value }
    var selectedFiles: [CloudFile] { result?.files.filter { selected.contains($0.id) } ?? [] }

    func scan(_ context: ScanContext) {
        let scanner = CloudScanner(environment: context.environment)
        selected = []
        task.run({ progress in try await scanner.scan(progress: progress) })
    }

    func removeDownloads(_ context: ScanContext) {
        let files = selectedFiles
        guard !files.isEmpty else { return }
        let bytes = files.reduce(0) { $0 + $1.allocatedBytes }
        Task {
            let failures = await Task.detached { CloudScanner.removeDownloads(files).map { ($0.0.url.lastPathComponent, $0.1) } }.value
            message = failures.isEmpty
                ? "Removed the downloads of \(Format.count(files.count, "file")). About \(Format.bytes(bytes)) is free again; they stay in iCloud."
                : "\(Format.count(failures.count, "file")) couldn't be removed: \(failures.first?.1 ?? "")"
            scan(context)
        }
    }
}

struct CloudView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmRemove = false

    var body: some View {
        let store = model.cloud
        ModuleScaffold(
            module: .cloud,
            state: store.task.moduleState { $0.files.isEmpty },
            headline: store.result.map { result in
                result.isAvailable
                    ? Headline(bytes: result.totalBytes, caption: "of iCloud Drive files are downloaded to this Mac. Removing a download keeps the file in iCloud.")
                    : Headline(text: "iCloud Drive is off", caption: "Turn on iCloud Drive in System Settings to use this.")
            },
            copy: ModuleCopy(
                readyTitle: "Free space without deleting anything",
                readyMessage: "BareMac lists iCloud Drive files that are downloaded to this Mac. Remove the download and the file stays in iCloud and on your other devices; it downloads again when you open it.",
                emptyTitle: "Nothing big is downloaded", emptyMessage: "Your iCloud Drive files over 1 MB are already stored only in iCloud.",
                accents: ["icloud", "icloud.and.arrow.down", "externaldrive"]
            ),
            rescanProgress: store.task.isRunning && store.result != nil ? store.task.progress : nil
        ) {
            if let result = store.result {
                VStack(spacing: 0) {
                    if let message = store.message {
                        NoticeBanner(text: message) { store.message = nil }.padding(.horizontal, 28).padding(.vertical, 10)
                    }
                    List(result.files) { file in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { store.selected.contains(file.id) },
                                set: { if $0 { store.selected.insert(file.id) } else { store.selected.remove(file.id) } }
                            ))
                            .labelsHidden()
                            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.url.lastPathComponent).lineLimit(1)
                                Text(file.lastOpened.map { "Opened \(Format.relative($0))" } ?? "Not opened recently")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Format.bytes(file.allocatedBytes)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .contextMenu { Button("Show in Finder") { Workspace.reveal(file.url) } }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                }
                .safeAreaInset(edge: .bottom) {
                    let bytes = store.selectedFiles.reduce(0) { $0 + $1.allocatedBytes }
                    Button {
                        confirmRemove = true
                    } label: {
                        Label(store.selected.isEmpty ? "Select files to remove their downloads" : "Remove \(Format.bytes(bytes)) of Downloads", systemImage: "icloud.and.arrow.up")
                            .padding(.horizontal, 10)
                    }
                    .prominentButton()
                    .controlSize(.large)
                    .disabled(store.selected.isEmpty)
                    .padding(.bottom, 18)
                    .confirmationDialog("Remove the downloads of \(Format.count(store.selectedFiles.count, "file"))?", isPresented: $confirmRemove) {
                        Button("Remove Downloads") { store.removeDownloads(model.context) }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("About \(Format.bytes(bytes)) comes back on this Mac. The files stay in iCloud and on your other devices, and download again when you open them.")
                    }
                }
            }
        }
    }
}
