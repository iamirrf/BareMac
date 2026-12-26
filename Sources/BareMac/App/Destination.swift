import SwiftUI

/// The seven places in the bar at the top. Each one opens on a front page; its lists sit one
/// and two levels below, so no screen has to show everything.
enum Destination: String, CaseIterable, Identifiable, Hashable {
    case checkup, cleanup, protection, speed, apps, files, history

    var id: String { rawValue }

    var modules: [Module] {
        switch self {
        case .checkup: [.checkup]
        case .cleanup: [.systemJunk, .developer, .leftovers, .installers, .trash]
        case .protection: [.protection]
        case .speed: [.memory, .network, .battery, .maintenance, .startupItems]
        case .apps: [.uninstaller]
        case .files: [.overview, .largeFiles, .duplicates, .similarPhotos, .cloud, .spaceMap]
        case .history: [.history]
        }
    }

    var title: String {
        switch self {
        case .checkup: "Smart Scan"
        case .cleanup: "Cleanup"
        case .protection: "Protection"
        case .speed: "Speed"
        case .apps: "Apps"
        case .files: "Files"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .checkup: "lifepreserver"
        case .cleanup: "trash"
        case .protection: "checkmark.shield"
        case .speed: "gauge.with.needle"
        case .apps: "square.grid.2x2"
        case .files: "folder"
        case .history: "hourglass"
        }
    }

    /// ⌘1 … ⌘7
    var shortcut: KeyEquivalent {
        KeyEquivalent(Character(String((Destination.allCases.firstIndex(of: self) ?? 0) + 1)))
    }
}

extension Module {
    var destination: Destination {
        Destination.allCases.first { $0.modules.contains(self) } ?? .checkup
    }

    /// The short name used in lists.
    var tabTitle: String {
        switch self {
        case .overview: "Storage"
        case .systemJunk: "System Junk"
        case .developer: "Developer & AI"
        case .leftovers: "Leftovers"
        case .startupItems: "Startup"
        case .largeFiles: "Large Files"
        case .similarPhotos: "Similar Photos"
        case .cloud: "iCloud"
        default: title
        }
    }
}
