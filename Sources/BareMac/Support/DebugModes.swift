#if DEBUG
@preconcurrency import ScreenCaptureKit
import AppKit
import BareMacCore
import SwiftUI

/// Debug-only helpers for screenshots. Compiled out of release builds.
///
/// - `BAREMAC_DEMO_HOME=/path` points every scanner at a synthetic home folder, so
///   screenshots never show anyone's real files.
/// - `BAREMAC_SNAPSHOT_DIR=/path` makes the app visit every screen, render its window
///   to PNG files, and quit. `BAREMAC_APPEARANCE=dark` renders in dark mode.
enum DebugModes {
    /// The synthetic home folder for screenshot runs, when one is set.
    static var demoHome: URL? {
        ProcessInfo.processInfo.environment["BAREMAC_DEMO_HOME"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// The scan environment to run in: the demo home when one is set, so
    /// screenshots stay synthetic, and the live environment otherwise.
    static func environment() -> ScanEnvironment {
        guard let home = demoHome else { return .live() }
        return ScanEnvironment(
            home: home,
            applicationsDirectories: [home.appending(path: "Applications", directoryHint: .isDirectory)],
            systemLaunchAgentsDirectory: home.appending(path: "System/LaunchAgents"),
            systemLaunchDaemonsDirectory: home.appending(path: "System/LaunchDaemons"),
            preferredLanguages: ["en"]
        )
    }
}

/// Drives the app through every screen for screenshot runs and writes one
/// PNG per module. Only runs when `BAREMAC_SNAPSHOT_DIR` is set, and quits
/// the app when the pass is done.
@MainActor
enum Snapshotter {
    /// Runs the screenshot pass when a snapshot directory was requested;
    /// does nothing at all on a normal launch.
    static func runIfRequested(_ model: AppModel) {
        let env = ProcessInfo.processInfo.environment
        guard let directory = env["BAREMAC_SNAPSHOT_DIR"] else { return }
        Feedback.isMuted = true
        if env["BAREMAC_APPEARANCE"] == "dark" { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if env["BAREMAC_APPEARANCE"] == "light" { NSApp.appearance = NSAppearance(named: .aqua) }
        let suffix = env["BAREMAC_APPEARANCE"] == "dark" ? "-dark" : ""
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)

        Task { @MainActor in
            await waitUntilIdle(model)
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return NSApp.terminate(nil) }
            main.setContentSize(NSSize(width: env["BAREMAC_SNAPSHOT_WIDTH"].flatMap(Double.init) ?? 1200, height: 760))
            placeOnSharpestDisplay(main)

            let only = env["BAREMAC_SNAPSHOT_ONLY"].map { Set($0.split(separator: ",").map(String.init)) }
            func wants(_ name: String) -> Bool { only?.contains(name) ?? true }

            // On request: does a real click on the bar at the top arrive?
            if only?.contains("clicks") == true {
                NSLog("BareMac tour: sounds that don't load: %@", Feedback.missing.joined(separator: ", "))
                for (x, expected) in [(792.0, Destination.files), (310, .cleanup), (446, .protection)] {
                    let point = NSPoint(x: x, y: main.frame.height - TopBar.height / 2)
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                          windowNumber: main.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                            NSApp.postEvent(event, atStart: false)
                        }
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    await settle()
                    NSLog("BareMac tour: a click for %@ opened %@", expected.rawValue, model.place.rawValue)
                }
                return NSApp.terminate(nil)
            }

            // On request: frames from the middle of a section change.
            if only?.contains("transition") == true {
                // One capture is slower than the change itself, so replay it and look a little later each time.
                for delay in stride(from: 0, through: 350, by: 50) {
                    model.open(.cleanup)
                    await settle()
                    model.open(.speed)
                    try? await Task.sleep(for: .milliseconds(delay))
                    await capture(main, name: String(format: "transition-%03d", delay), directory: directory)
                }
                return NSApp.terminate(nil)
            }

            // Front page and results of every section.
            for destination in Destination.allCases where destination != .history && (wants("front-\(destination.rawValue)") || (destination == .checkup && wants("review"))) {
                model.open(destination)
                await settle()
                await capture(main, name: "front-\(destination.rawValue)\(suffix)", directory: directory)
                model.begin(destination)
                while model.stage == .scanning { try? await Task.sleep(for: .milliseconds(100)) }
                NSLog("BareMac tour: %@ ended on %@", destination.rawValue, String(describing: model.stage))
                await settle()
                await capture(main, name: "results-\(destination.rawValue)\(suffix)", directory: directory)
            }

            // Every list.
            for module in Module.allCases where module != .checkup && wants(module.rawValue) {
                model.review(module)
                switch module {
                case .largeFiles, .duplicates, .spaceMap:
                    model.scan(module)
                case .uninstaller:
                    if let app = model.uninstaller.apps(model.context).first(where: { $0.name.hasPrefix("Pixel") }) ?? model.uninstaller.apps(model.context).first {
                        model.uninstaller.select(app, context: model.context)
                    }
                default:
                    break
                }
                try? await Task.sleep(for: .milliseconds(400))
                await waitUntilIdle(model)
                await settle()
                await capture(main, name: module.rawValue + suffix, directory: directory)
            }

            // The page after Run. With a demo home it really moves the demo files, into the
            // demo home's own Trash; without one this page is skipped.
            if wants("done"), DebugModes.demoHome != nil {
                model.open(.checkup)
                if model.stage != .results {
                    model.begin(.checkup)
                    while model.stage == .scanning { try? await Task.sleep(for: .milliseconds(100)) }
                }
                model.run()
                for _ in 0..<100 where model.clean.stage != .confirming { try? await Task.sleep(for: .milliseconds(100)) }
                model.clean.confirm(engine: model.engine)
                while model.stage == .results { try? await Task.sleep(for: .milliseconds(50)) }
                await settle()
                await capture(main, name: "tidying" + suffix, directory: directory)
                while model.stage != .done { try? await Task.sleep(for: .milliseconds(20)) }
                for delay in [0, 100, 100, 2000] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    await capture(main, name: delay == 2000 ? "done" + suffix : "done-\(Int(Date().timeIntervalSince1970 * 1000) % 100_000)", directory: directory)
                }
                if let report = model.clean.report { model.restore(report.moved.map(\.record)) }
                model.closeDone()
                for _ in 0..<100 where !model.canClean(.checkup) { try? await Task.sleep(for: .milliseconds(100)) }
                await waitUntilIdle(model)
                guard only == nil else { return NSApp.terminate(nil) }
            }

            // The review sheet, which is then cancelled.
            guard wants("review") else { return NSApp.terminate(nil) }
            model.open(.checkup)
            model.requestClean(.checkup)
            for _ in 0..<100 where model.clean.stage != .confirming { try? await Task.sleep(for: .milliseconds(100)) }
            await settle()
            if let sheet = main.attachedSheet { await capture(sheet, name: "review" + suffix, directory: directory) }
            model.clean.cancel(engine: model.engine)

            guard only == nil else { return NSApp.terminate(nil) }
            await capture(MenuBarPanel().environment(model), name: "panel" + suffix, directory: directory)
            await capture(MenuBarLabel().environment(model).foregroundStyle(.primary).padding(EdgeInsets(top: 34, leading: 24, bottom: 14, trailing: 24)), name: "numbers" + suffix, directory: directory)
            await capture(SettingsView().environment(model), name: "settings" + suffix, directory: directory)
            await capture(OnboardingView().environment(model).neutralSheet().background { SmallBackdrop() }, name: "welcome" + suffix, directory: directory)
            NSApp.terminate(nil)
        }
    }

    /// A window that just opened can take a moment to show up in the list.
    @available(macOS 14.4, *)
    private static func shareable(_ window: NSWindow) async -> SCWindow? {
        for _ in 0..<20 {
            if let content = try? await SCShareableContent.currentProcess,
               let match = content.windows.first(where: { Int($0.windowID) == window.windowNumber }) { return match }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return nil
    }

    /// Centers the window on the display with the highest backing
    /// scale factor, so captures render at the sharpest resolution
    /// available. Does nothing when there is no display to measure.
    private static func placeOnSharpestDisplay(_ window: NSWindow) {
        guard let area = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor })?.visibleFrame else { return }
        window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
    }

    /// A fixed pause before a capture, so animations and layout
    /// finish and the picture shows the screen at rest.
    private static func settle() async { try? await Task.sleep(for: .seconds(1.2)) }

    /// Polls until no module reports a scan in flight, so a capture never
    /// lands mid scan. Gives up after the poll budget either way.
    private static func waitUntilIdle(_ model: AppModel) async {
        for _ in 0..<600 {
            let busy = Module.allCases.contains { model.isScanning($0) }
            if !busy { return }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Shows a view that normally lives outside the main window, just long enough to picture it.
    private static func capture(_ view: some View, name: String, directory: String) async {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.title = ""
        window.isReleasedWhenClosed = false
        placeOnSharpestDisplay(window)
        window.orderFront(nil)
        await settle()
        await capture(window, name: name, directory: directory)
        window.close()
    }

    /// Glass is drawn by the window server, so only a real window capture shows it.
    /// Asking for this process's own windows needs no screen recording permission.
    private static func capture(_ window: NSWindow, name: String, directory: String) async {
        let file = URL(filePath: directory).appending(path: "\(name).png")
        if #available(macOS 14.4, *),
           let target = await shareable(window) {
            let configuration = SCStreamConfiguration()
            let filter = SCContentFilter(desktopIndependentWindow: target)
            configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration),
               let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                try? data.write(to: file)
                return
            }
        }
        NSLog("BareMac tour: no window capture for %@, drawing it instead", name)
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: file) }
    }
}
#endif
