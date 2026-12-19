import BareMacCore
import Foundation
import UserNotifications

/// Notices when you drag an app to the Trash and offers to find the files it left
/// behind. It watches one folder with a kernel event, so it costs nothing while idle.
@MainActor
final class TrashWatcher {
    static let openLeftovers = Notification.Name("BareMacOpenLeftovers")

    private let trash: URL
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private let onAppTrashed: @MainActor (String) -> Void

    init(home: URL, onAppTrashed: @escaping @MainActor (String) -> Void) {
        trash = LibraryPaths(home: home).trash
        self.onAppTrashed = onAppTrashed
    }

    func start() {
        guard source == nil else { return }
        let descriptor = open(trash.path, O_EVTONLY)
        guard descriptor >= 0 else { return } // Without Full Disk Access macOS hides the Trash; nothing to watch.
        known = Set(appsInTrash())
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.trashChanged() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func appsInTrash() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.lowercased().hasSuffix(".app") }
    }

    private func trashChanged() {
        let now = Set(appsInTrash())
        let added = now.subtracting(known)
        known = now
        for name in added.sorted() {
            let appName = (name as NSString).deletingPathExtension
            onAppTrashed(appName)
            Self.notify(appName)
        }
    }

    static func notify(_ appName: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(appName) is in the Trash"
            content.body = "BareMac can show the files it left behind, so you can move them too."
            center.add(UNNotificationRequest(identifier: "trashed-\(appName)", content: content, trigger: nil))
        }
    }
}
