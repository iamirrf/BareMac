import CoreServices
import Foundation

/// Facts the Uninstaller sorts and groups apps by. Each one is read from the app itself
/// or from Spotlight, on this Mac.
public struct AppFacts: Sendable, Hashable {
    public enum Source: String, Sendable, Hashable {
        case appStore, setapp, direct

        public var title: String {
            switch self {
            case .appStore: "Mac App Store"
            case .setapp: "Setapp"
            case .direct: "Downloaded"
            }
        }
    }

    /// When you last opened it, as Spotlight recorded. `nil` means never recorded.
    public let lastUsed: Date?
    public let source: Source
    /// Runs only on Intel processors, so it needs Rosetta on Apple silicon.
    public let isIntelOnly: Bool

    public static func read(_ app: InstalledApp) -> AppFacts {
        let url = app.url
        var lastUsed: Date?
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) {
            lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        let source: Source
        if fileStatus(url.appending(path: "Contents/_MASReceipt/receipt").path) != nil {
            source = .appStore
        } else if url.path.contains("/Setapp/") {
            source = .setapp
        } else {
            source = .direct
        }
        let architectures = Bundle(url: url)?.executableArchitectures?.map(\.intValue) ?? []
        let intelOnly = !architectures.isEmpty && !architectures.contains(NSBundleExecutableArchitectureARM64)
        return AppFacts(lastUsed: lastUsed, source: source, isIntelOnly: intelOnly)
    }

    /// Not opened in the last `days` days (or never recorded).
    public func isUnused(days: Int = 180, now: Date = Date()) -> Bool {
        guard let lastUsed else { return true }
        return now.timeIntervalSince(lastUsed) > Double(days) * 86_400
    }
}
