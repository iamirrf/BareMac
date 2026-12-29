import AppKit
import BareMacCore
import SystemConfiguration

/// Small wrappers around Finder and System Settings. None of them move or change files.
@MainActor
enum Workspace {
    /// Shows the file in Finder, selected, without opening it.
    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Opens the URL with whatever app the system has chosen for it.
    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// The settings shortcuts below open a System Settings page
    /// through the same open path as everything else in this enum.
    static func openFullDiskAccessSettings() {
        open(Permissions.fullDiskAccessSettingsURL)
    }

    static func openAppManagementSettings() {
        open(Permissions.appManagementSettingsURL)
    }

    static func openLoginItemsSettings() {
        open(Permissions.loginItemsSettingsURL)
    }

    static func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") { open(url) }
    }

    static func openWiFiSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") { open(url) }
    }

    /// One pane of Privacy & Security, for example "Privacy_Camera".
    static func openPrivacySettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            open(url)
        }
    }

    /// Opens the user's Trash folder in Finder. Looking only, nothing is emptied.
    static func openTrash(home: URL) {
        open(LibraryPaths(home: home).trash)
    }

    /// Puts the file's path on the clipboard as plain text.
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
