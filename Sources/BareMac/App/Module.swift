import SwiftUI

/// Every screen in the sidebar.
enum Module: String, CaseIterable, Identifiable, Hashable {
    case checkup
    case overview
    case systemJunk
    case developer
    case leftovers
    case trash
    case uninstaller
    case protection
    case memory
    case network
    case battery
    case maintenance
    case startupItems
    case largeFiles
    case duplicates
    case similarPhotos
    case cloud
    case spaceMap
    case history

    var id: String { rawValue }

    enum Section: String, CaseIterable, Identifiable {
        case main, clean, protect, speed, apps, files, activity
        var id: String { rawValue }
        var title: String? {
            switch self {
            case .main: nil
            case .clean: "Clean"
            case .protect: "Protect"
            case .speed: "Speed"
            case .apps: "Apps"
            case .files: "Files"
            case .activity: "Activity"
            }
        }
    }

    var section: Section {
        switch self {
        case .checkup, .overview: .main
        case .systemJunk, .developer, .leftovers, .trash: .clean
        case .protection: .protect
        case .memory, .network, .battery, .maintenance, .startupItems: .speed
        case .uninstaller: .apps
        case .largeFiles, .duplicates, .similarPhotos, .cloud, .spaceMap: .files
        case .history: .activity
        }
    }

    var title: String {
        switch self {
        case .checkup: "Check-up"
        case .overview: "Overview"
        case .systemJunk: "System Junk"
        case .developer: "Developer & AI"
        case .leftovers: "App Leftovers"
        case .trash: "Trash"
        case .uninstaller: "Uninstaller"
        case .protection: "Protection"
        case .memory: "Memory"
        case .network: "Network"
        case .battery: "Battery"
        case .maintenance: "Maintenance"
        case .startupItems: "Startup Items"
        case .largeFiles: "Large & Old Files"
        case .duplicates: "Duplicates"
        case .similarPhotos: "Similar Photos"
        case .cloud: "iCloud Downloads"
        case .spaceMap: "Space Map"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .checkup: "heart.text.square"
        case .overview: "internaldrive"
        case .systemJunk: "tray.full"
        case .developer: "hammer"
        case .leftovers: "app.dashed"
        case .trash: "trash"
        case .uninstaller: "shippingbox.and.arrow.backward"
        case .protection: "checkmark.shield"
        case .memory: "memorychip"
        case .network: "wifi"
        case .battery: "battery.75percent"
        case .maintenance: "wrench.and.screwdriver"
        case .startupItems: "power"
        case .largeFiles: "doc.badge.clock"
        case .duplicates: "doc.on.doc"
        case .similarPhotos: "photo.stack"
        case .cloud: "icloud.and.arrow.up"
        case .spaceMap: "rectangle.split.3x3"
        case .history: "clock.arrow.circlepath"
        }
    }

    /// A tint used only for illustrations, never for controls (controls follow the system accent).
    var tint: Color {
        switch self {
        case .checkup: .pink
        case .overview: .blue
        case .systemJunk: .teal
        case .developer: .mint
        case .leftovers: .indigo
        case .trash: .gray
        case .uninstaller: .orange
        case .protection: .red
        case .memory: .blue
        case .network: .cyan
        case .battery: .green
        case .maintenance: .orange
        case .startupItems: .green
        case .largeFiles: .purple
        case .duplicates: .pink
        case .similarPhotos: .yellow
        case .cloud: .cyan
        case .spaceMap: .cyan
        case .history: .brown
        }
    }

    /// One plain sentence that says what the screen is for.
    var tagline: String {
        switch self {
        case .checkup: "Your Mac's health and everything worth doing, in one look."
        case .overview: "Your disk at a glance, measured live."
        case .systemJunk: "Caches, logs and damaged settings that apps rebuild on their own."
        case .developer: "Build data, package caches, app web caches and local AI models."
        case .leftovers: "Files left behind by apps you already removed."
        case .trash: "What's in your Trash, and how much space it holds."
        case .uninstaller: "Remove an app together with every file it made."
        case .protection: "Background items checked for the signs malware leaves, and app permissions."
        case .memory: "How hard macOS is working for memory, and which apps use it."
        case .network: "Your Wi-Fi signal, a step-by-step connection check, and one-click fixes."
        case .battery: "Battery health, what's using energy right now, and Low Power Mode."
        case .maintenance: "Tasks that fix common slowdowns, each shown before it runs."
        case .startupItems: "What starts when you log in, in plain words."
        case .largeFiles: "Your biggest files, and when you last opened them."
        case .duplicates: "Files with exactly the same content, byte for byte."
        case .similarPhotos: "Photos that look alike: bursts, retakes and copies."
        case .cloud: "iCloud Drive files stored on this Mac, ready to keep only in iCloud."
        case .spaceMap: "See which folders take the most space."
        case .history: "Everything BareMac moved, and a way to put it back."
        }
    }

    /// ⌘1 … ⌘9 and ⌘0.
    var shortcut: KeyEquivalent? {
        switch self {
        case .checkup: "0"
        case .overview: "1"
        case .systemJunk: "2"
        case .developer: nil
        case .leftovers: "3"
        case .trash: "4"
        case .uninstaller: "5"
        case .protection: nil
        case .memory: nil
        case .network: nil
        case .battery: nil
        case .maintenance: nil
        case .startupItems: "6"
        case .largeFiles: "7"
        case .duplicates: "8"
        case .similarPhotos: nil
        case .cloud: nil
        case .spaceMap: "9"
        case .history: nil
        }
    }

    /// Modules with a "Move to Trash" button.
    var canClean: Bool {
        switch self {
        case .checkup, .systemJunk, .developer, .leftovers, .uninstaller, .largeFiles, .duplicates, .similarPhotos: true
        default: false
        }
    }

    /// Modules with a scan.
    var canScan: Bool { ![.history, .network, .battery].contains(self) }
}
