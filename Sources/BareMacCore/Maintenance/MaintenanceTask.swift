import Foundation

/// A maintenance task: a fixed command, explained in plain words. Commands are
/// constants; nothing a user types or a scanner finds is ever added to them.
public struct MaintenanceTask: Sendable, Hashable, Identifiable {
    public enum ID: String, Sendable, CaseIterable, Codable, Hashable {
        case reregisterApps, resetQuickLook, clearFontCaches, deleteUnavailableSimulators
        case flushDNS, reindexSpotlight, thinSnapshots, repairHomePermissions, purgeMemory, emptyTrash
        case restartWiFi, lowPowerOn, lowPowerOff, restartDock, restartFinder
    }

    /// The script behind Restart Wi-Fi. It finds the Wi-Fi port itself, so the
    /// command stays a constant: nothing from outside is spliced into it.
    static let restartWiFiScript = """
    dev=$(/usr/sbin/networksetup -listallhardwareports | /usr/bin/awk '/^Hardware Port: (Wi-Fi|AirPort)$/ { getline; print $2; exit }')
    [ -n "$dev" ] || { echo "This Mac has no Wi-Fi."; exit 1; }
    /usr/sbin/networksetup -setairportpower "$dev" off || exit 1
    /bin/sleep 2
    /usr/sbin/networksetup -setairportpower "$dev" on || exit 1
    echo "Wi-Fi ($dev) turned off and on again. It reconnects to your usual network in a few seconds."
    """

    public let id: ID
    public let title: String
    public let summary: String
    /// When it helps, in one sentence.
    public let whenToRun: String
    public let executable: String
    public let arguments: [String]
    /// Runs as administrator: macOS asks for the password for this one run.
    public let needsAdmin: Bool
    /// Only offered when Advanced mode is on.
    public let isAdvanced: Bool
    public let symbol: String
    /// Shown before running, for example "The Mac may feel slower for an hour."
    public let caution: String?

    /// The command exactly as it runs, for showing to the user.
    public var commandLine: String {
        ([executable] + arguments).map { $0.contains(" ") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }

    public static func all(userID: uid_t = getuid()) -> [MaintenanceTask] {
        [
            MaintenanceTask(
                id: .restartWiFi, title: "Restart Wi-Fi",
                summary: "Turns Wi-Fi off and on again. Your Mac reconnects to its usual network and gets fresh settings from the router.",
                whenToRun: "Pages stall, the connection drops, or the network check says the router isn't answering.",
                executable: "/bin/sh", arguments: ["-c", restartWiFiScript],
                needsAdmin: false, isAdvanced: false, symbol: "wifi.exclamationmark",
                caution: "You're offline for about five seconds."
            ),
            MaintenanceTask(
                id: .lowPowerOn, title: "Turn on Low Power Mode",
                summary: "Makes macOS save energy: the processor runs slower and background work waits. The same switch as in System Settings › Battery.",
                whenToRun: "You need the battery to last, for example on a flight.",
                executable: "/usr/bin/pmset", arguments: ["-a", "lowpowermode", "1"],
                needsAdmin: true, isAdvanced: true, symbol: "battery.25percent", caution: nil
            ),
            MaintenanceTask(
                id: .lowPowerOff, title: "Turn off Low Power Mode",
                summary: "Returns the Mac to full speed.",
                whenToRun: "You're back on power or need full performance.",
                executable: "/usr/bin/pmset", arguments: ["-a", "lowpowermode", "0"],
                needsAdmin: true, isAdvanced: true, symbol: "battery.100percent", caution: nil
            ),
            MaintenanceTask(
                id: .reregisterApps, title: "Refresh the app list",
                summary: "Asks macOS to re-read every installed app, so Open With menus and file icons are right again.",
                whenToRun: "Open With shows duplicates or missing apps, or documents show blank icons.",
                executable: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
                arguments: ["-r", "-domain", "local", "-domain", "user"],
                needsAdmin: false, isAdvanced: false, symbol: "square.grid.3x3", caution: nil
            ),
            MaintenanceTask(
                id: .resetQuickLook, title: "Reset Quick Look previews",
                summary: "Clears Quick Look's thumbnail cache and reloads its plug-ins.",
                whenToRun: "Previews or thumbnails look wrong, old or blank.",
                executable: "/usr/bin/qlmanage", arguments: ["-r", "cache"],
                needsAdmin: false, isAdvanced: false, symbol: "eye", caution: nil
            ),
            MaintenanceTask(
                id: .restartDock, title: "Restart the Dock",
                summary: "Closes the Dock, and macOS opens it again right away. Mission Control and Spaces restart with it.",
                whenToRun: "The Dock is stuck, an icon won't go away, or Mission Control stops responding.",
                executable: "/usr/bin/killall", arguments: ["Dock"],
                needsAdmin: false, isAdvanced: false, symbol: "dock.rectangle", caution: "The Dock disappears for a moment. Your apps stay open."
            ),
            MaintenanceTask(
                id: .restartFinder, title: "Restart Finder",
                summary: "Closes Finder, and macOS opens it again right away.",
                whenToRun: "Finder is stuck, or the Desktop doesn't show new files.",
                executable: "/usr/bin/killall", arguments: ["Finder"],
                needsAdmin: false, isAdvanced: false, symbol: "macwindow", caution: "Wait until files finish copying first, because this stops a copy that's running."
            ),
            MaintenanceTask(
                id: .clearFontCaches, title: "Clear your font caches",
                summary: "Removes your font cache files; macOS rebuilds them. This removes cache files for good rather than moving them to the Trash.",
                whenToRun: "Text shows in the wrong font or looks garbled.",
                executable: "/usr/bin/atsutil", arguments: ["databases", "-removeUser"],
                needsAdmin: false, isAdvanced: true, symbol: "textformat", caution: "Log out and back in afterwards for the change to take effect."
            ),
            MaintenanceTask(
                id: .deleteUnavailableSimulators, title: "Delete old simulators",
                summary: "Deletes Xcode simulators for iOS versions no longer installed. This removes them for good.",
                whenToRun: "Xcode's simulator folder is large and you've upgraded Xcode.",
                executable: "/usr/bin/xcrun", arguments: ["simctl", "delete", "unavailable"],
                needsAdmin: false, isAdvanced: true, symbol: "iphone.slash", caution: nil
            ),
            MaintenanceTask(
                id: .flushDNS, title: "Flush the DNS cache",
                summary: "Forgets the web addresses macOS looked up, so it asks again.",
                whenToRun: "A website won't load after it moved, or the network acts up after changing Wi-Fi or VPN.",
                executable: "/bin/sh", arguments: ["-c", "/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder"],
                needsAdmin: true, isAdvanced: true, symbol: "network", caution: nil
            ),
            MaintenanceTask(
                id: .reindexSpotlight, title: "Rebuild the Spotlight index",
                summary: "Erases Spotlight's index of your startup disk and builds it again from scratch.",
                whenToRun: "Spotlight misses files you know are there, or search is very slow.",
                executable: "/usr/bin/mdutil", arguments: ["-E", "/"],
                needsAdmin: true, isAdvanced: true, symbol: "magnifyingglass",
                caution: "The Mac works hard for a while, often an hour or more, and search is incomplete until it finishes."
            ),
            MaintenanceTask(
                id: .thinSnapshots, title: "Thin local Time Machine snapshots",
                summary: "Asks macOS to remove local Time Machine snapshots now instead of waiting until space runs low. Backups on your backup disk aren't touched.",
                whenToRun: "Storage shows a lot of purgeable space you need now.",
                executable: "/usr/bin/tmutil", arguments: ["thinlocalsnapshots", "/", "999999999999", "4"],
                needsAdmin: true, isAdvanced: true, symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
                caution: "You can't go back to the moments those snapshots saved."
            ),
            MaintenanceTask(
                id: .repairHomePermissions, title: "Repair home folder permissions",
                summary: "Resets the permissions of your own home folder to macOS's defaults. (Repairing disk permissions has been unnecessary since macOS 10.11; this is the part that still exists.)",
                whenToRun: "You get “permission denied” in your own folders, or apps can't save settings.",
                executable: "/usr/sbin/diskutil", arguments: ["resetUserPermissions", "/", String(userID)],
                needsAdmin: true, isAdvanced: true, symbol: "lock.rotation", caution: nil
            ),
            MaintenanceTask(
                id: .emptyTrash, title: "Empty the Trash",
                summary: "Asks Finder to empty your Trash, the same as Finder › Empty Trash. This is the moment the space comes back, and it removes everything there for good.",
                whenToRun: "You've checked what's in the Trash and want the space back.",
                executable: "/usr/bin/osascript", arguments: ["-e", "tell application \"Finder\" to empty trash"],
                needsAdmin: false, isAdvanced: true, symbol: "trash.slash",
                caution: "Everything in the Trash is removed for good, including items BareMac moved there, so Put Back stops working for them. macOS may ask once whether BareMac may control Finder."
            ),
            MaintenanceTask(
                id: .purgeMemory, title: "Purge disk cache from memory",
                summary: "Drops the files macOS keeps cached in memory. Honest note: it doesn't make apps use less memory, and macOS gives this memory back on its own when an app needs it.",
                whenToRun: "Rarely: only to measure memory from a clean start.",
                executable: "/usr/sbin/purge", arguments: [],
                needsAdmin: true, isAdvanced: true, symbol: "memorychip",
                caution: "Apps may feel slower for a minute while macOS reads files back in."
            ),
        ]
    }
}

/// What happened when a task ran.
public struct MaintenanceRun: Sendable, Codable, Hashable, Identifiable {
    public var id: String { "\(task.rawValue)-\(date.timeIntervalSince1970)" }
    public let task: MaintenanceTask.ID
    public let date: Date
    public let succeeded: Bool
    public let exitCode: Int32
    /// The last lines the command printed, trimmed.
    public let output: String

    public init(task: MaintenanceTask.ID, date: Date, succeeded: Bool, exitCode: Int32, output: String) {
        self.task = task
        self.date = date
        self.succeeded = succeeded
        self.exitCode = exitCode
        self.output = output
    }
}

/// Every maintenance run, one JSON line each, next to the action log.
public struct MaintenanceLog: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) { self.fileURL = fileURL }

    public static func defaultURL(home: URL) -> URL {
        LibraryPaths(home: home).bareMacSupport.appending(path: "maintenance-log.jsonl")
    }

    public func append(_ run: MaintenanceRun) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var line = try encoder.encode(run)
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
            try handle.synchronize()
        } else {
            try line.write(to: fileURL, options: .atomic)
        }
    }

    public func runs() -> [MaintenanceRun] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").compactMap { try? decoder.decode(MaintenanceRun.self, from: Data($0.utf8)) }
    }

    /// The most recent run of each task.
    public func lastRuns() -> [MaintenanceTask.ID: MaintenanceRun] {
        var latest: [MaintenanceTask.ID: MaintenanceRun] = [:]
        for run in runs() where (latest[run.task]?.date ?? .distantPast) <= run.date {
            latest[run.task] = run
        }
        return latest
    }
}
