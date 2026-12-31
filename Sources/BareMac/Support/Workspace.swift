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
        openSettings("x-apple.systempreferences:com.apple.Battery-Settings.extension")
    }

    static func openWiFiSettings() {
        openSettings("x-apple.systempreferences:com.apple.wifi-settings-extension")
    }

    /// One pane of Privacy & Security, for example "Privacy_Camera".
    static func openPrivacySettings(anchor: String) {
        openSettings("x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    /// Builds one System Settings address and opens it through the same
    /// open path as everything else in this enum. A string that cannot
    /// form a URL opens nothing, the same quiet outcome the inline
    /// versions above always had.
    private static func openSettings(_ string: String) {
        if let url = URL(string: string) { open(url) }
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
