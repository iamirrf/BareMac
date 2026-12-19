import AppKit
import BareMacCore
import SystemConfiguration

/// Small wrappers around Finder and System Settings. None of them move or change files.
@MainActor
enum Workspace {
    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func openFullDiskAccessSettings() {
        openSettings(Permissions.fullDiskAccessSettingsURL)
    }

    static func openAppManagementSettings() {
        openSettings(Permissions.appManagementSettingsURL)
    }

    static func openLoginItemsSettings() {
        openSettings(Permissions.loginItemsSettingsURL)
    }

    static func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") { openSettings(url) }
    }

    static func openWiFiSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") { openSettings(url) }
    }

    /// One pane of Privacy & Security, for example "Privacy_Camera".
    static func openPrivacySettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            openSettings(url)
        }
    }

    /// Opens one System Settings page. The three settings shortcuts above
    /// share this single path, so how a settings page opens lives in one place.
    private static func openSettings(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func openTrash(home: URL) {
        NSWorkspace.shared.open(LibraryPaths(home: home).trash)
    }

    static func copyPath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    /// Asks an app to quit, the same way ⌘Q does. It can still ask to save documents.
    @discardableResult
    static func quit(bundleIdentifier: String) -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        apps.forEach { $0.terminate() }
        return !apps.isEmpty
    }

    /// The Mac's name from System Settings › General › Sharing, read locally.
    static var computerName: String? {
        #if DEBUG
        if DebugModes.demoHome != nil { return "MacBook Air" }
        #endif
        return SCDynamicStoreCopyComputerName(nil, nil) as String?
    }
}
