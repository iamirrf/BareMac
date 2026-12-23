import CoreServices
import Foundation

/// Things BareMac can learn about an app without opening it: when it was last used,
/// where it came from, and whether it only runs on Intel processors.
///
/// Spotlight often has no "last opened" date, even for apps in daily use, so a missing
/// date never counts as "never opened". BareMac then looks at when the app last wrote its
/// own settings and caches, and when it has no evidence at all it says so.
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

    /// Why an app can be busy without anyone opening it.
    public enum Background: String, Sendable, Hashable {
        case safariExtension, other
    }

    /// The latest sign that you used it: Spotlight's record or its own settings and
    /// caches, whichever is newer. `nil` means there's no sign either way.
    public let lastUsed: Date?
    /// When it arrived on this Mac.
    public let added: Date?
    /// Set for Safari extensions, Finder extensions, keyboards, VPNs and login helpers.
    public let background: Background?
    public let source: Source
    /// Runs only on Intel processors, so it needs Rosetta on Apple silicon.
    public let isIntelOnly: Bool

    public init(lastUsed: Date?, added: Date?, background: Background?, source: Source, isIntelOnly: Bool) {
        self.lastUsed = lastUsed
        self.added = added
        self.background = background
        self.source = source
        self.isIntelOnly = isIntelOnly
    }

    /// `home` is where the app keeps its files. Without Full Disk Access BareMac stays out
    /// of other apps' containers, so macOS has nothing to ask about.
    public static func read(_ app: InstalledApp, home: URL, hasFullDiskAccess: Bool = false, isRunning: Bool = false, now: Date = Date()) -> AppFacts {
        let url = app.url
        var dates: [Date] = isRunning ? [now] : []
        var added: Date?
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) {
            // Without a use count the date is made up: the day the file or macOS itself arrived.
            let opens = MDItemCopyAttribute(item, "kMDItemUseCount" as CFString) as? Int ?? 0
            if opens > 0, let opened = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { dates.append(opened) }
            added = MDItemCopyAttribute(item, "kMDItemDateAdded" as CFString) as? Date
        }
        if let written = lastWritten(app, home: home, hasFullDiskAccess: hasFullDiskAccess) { dates.append(written) }
        if added == nil, let status = fileStatus(url.path) {
            added = Date(timeIntervalSince1970: TimeInterval(status.st_birthtimespec.tv_sec))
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
        return AppFacts(lastUsed: dates.filter { $0 <= now }.max(), added: added, background: background(of: url), source: source, isIntelOnly: intelOnly)
    }

    /// True only with evidence: the last sign of use is old, or there is none although the
    /// app has been here that long. Apps that work without being opened never count.
    public func isUnused(days: Int = 180, now: Date = Date()) -> Bool {
        guard background == nil, let date = lastUsed ?? added else { return false }
        return now.timeIntervalSince(date) > Double(days) * 86_400
    }

    // MARK: Evidence

    /// When the app last wrote its own settings, saved windows, caches or web data.
    static func lastWritten(_ app: InstalledApp, home: URL, hasFullDiskAccess: Bool) -> Date? {
        let id = app.bundleIdentifier
        var places = [
            "Library/Preferences/\(id).plist", "Library/Saved Application State/\(id).savedState", "Library/Caches/\(id)",
            "Library/HTTPStorages/\(id)", "Library/Application Support/\(id)", "Library/Application Support/\(app.name)", "Library/Logs/\(app.name)",
        ]
        if hasFullDiskAccess {
            places += ["Library/Containers/\(id)/Data/Library/Preferences/\(id).plist", "Library/Containers/\(id)/Data/Library/Caches",
                       "Library/Containers/\(id)/Data/Library/Saved Application State/\(id).savedState"]
        }
        return places.compactMap { fileStatus(home.appending(path: $0).path)?.modificationDate }.max()
    }

    private static let backgroundPoints = ["com.apple.networkextension", "com.apple.findersync", "com.apple.keyboard-service", "com.apple.fileprovider"]

    static func background(of url: URL) -> Background? {
        let contents = url.appending(path: "Contents")
        var found: Background?
        for folder in ["PlugIns", "Extensions"] {
            for plugin in DirectoryListing.of(contents.appending(path: folder)).urls where plugin.pathExtension == "appex" {
                guard let info = AppInventory.bundleInfo(at: plugin) else { continue }
                let point = ((info["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String)
                    ?? ((info["EXAppExtensionAttributes"] as? [String: Any])?["EXExtensionPointIdentifier"] as? String) ?? ""
                let lowered = point.lowercased()
                if lowered.hasPrefix("com.apple.safari.") { return .safariExtension }
                if backgroundPoints.contains(where: lowered.hasPrefix) { found = .other }
            }
        }
        for folder in ["Library/SystemExtensions", "Library/LoginItems"] where !DirectoryListing.of(contents.appending(path: folder)).urls.isEmpty {
            found = .other
        }
        return found
    }
}
