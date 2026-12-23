import AppKit
import BareMacCore
import SwiftUI
import UserNotifications

@main
struct BareMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("BareMac", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: 1040, minHeight: 680)
                .task {
                    await model.start()
                    #if DEBUG
                    Snapshotter.runIfRequested(model)
                    #endif
                }
        }
        .defaultSize(width: 1200, height: 760)
        .windowStyle(.hiddenTitleBar)
        .commands { BareMacCommands(model: model) }

        Settings {
            SettingsView()
                .environment(model)
        }

        MenuBarExtra(isInserted: $showsMenuBar) {
            MenuBarPanel()
                .environment(model)
        } label: {
            MenuBarLabel()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }

    @AppStorage(AppDelegate.menuBarKey) private var showsMenuBar = true
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static let menuBarKey = "showsMenuBar"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Notifications need a real app bundle; a bare debug binary has none.
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }
    }

    /// Clicking "Slack is in the Trash" opens App Leftovers.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            NotificationCenter.default.post(name: TrashWatcher.openLeftovers, object: nil)
            NSApplication.shared.activate()
        }
    }

    /// With the menu bar panel on, closing the window keeps BareMac in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !(UserDefaults.standard.object(forKey: Self.menuBarKey) as? Bool ?? true)
    }
}

struct BareMacCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {}

        CommandGroup(replacing: .appInfo) {
            Button("About BareMac") { AboutPanel.show() }
        }

        CommandMenu("Scan") {
            Button(model.stage == .manager ? "Scan This List Again" : "Scan \(model.place.title)") {
                if model.stage == .manager { model.scan(model.selection) } else { model.begin(model.place) }
            }
            .keyboardShortcut("r")
            .disabled(model.stage == .scanning || (model.stage == .manager && (!model.selection.canScan || model.isScanning(model.selection))))
            Button("Stop Scanning") {
                if model.stage == .scanning { model.stopScan(model.place) } else { model.stop(model.selection) }
            }
            .keyboardShortcut(".")
            .disabled(model.stage != .scanning && !model.isScanning(model.selection))
            Divider()
            Button("Move Selected to Trash…") { model.requestClean(model.selection) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!model.canClean(model.selection))
        }

        CommandGroup(before: .sidebar) {
            ForEach(Destination.allCases) { destination in
                Button(destination.title) { model.open(destination) }
                    .keyboardShortcut(destination.shortcut)
            }
            Divider()
        }

        CommandMenu("Go") {
            Button("Back") { model.back() }
                .keyboardShortcut("[")
                .disabled(model.stage != .manager)
            Divider()
            ForEach(Destination.allCases.filter { $0 != .checkup }) { destination in
                ForEach(destination.modules) { module in
                    Button(module.title) { model.review(module) }
                }
                if destination != .history { Divider() }
            }
        }

        CommandGroup(replacing: .help) {
            Button("How BareMac Stays Safe") { Workspace.open(Links.safety) }
            Button("BareMac Source Code") { Workspace.open(Links.repository) }
            Button("Report a Problem") { Workspace.open(Links.issues) }
            Divider()
            Button("Show Action Log in Finder") { Workspace.reveal(model.log.fileURL) }
                .disabled(!FileManager.default.fileExists(atPath: model.log.fileURL.path))
        }
    }
}

/// The standard About panel, with the safety promise in the credits.
@MainActor
enum AboutPanel {
    static func show() {
        let credits = NSMutableAttributedString(
            string: "The Mac cleaner that shows its work.\n\nTrash only · Zero network · Open source (MIT)\n",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        )
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "BareMac",
            .applicationVersion: BareMacIdentity.version,
            .credits: credits,
        ])
        NSApplication.shared.activate()
    }
}
