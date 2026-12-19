import SwiftUI

/// The seven places in the sidebar. Each one holds one or more screens, shown as tabs
/// at the top of the window, so the sidebar stays short and calm.
enum Destination: String, CaseIterable, Identifiable, Hashable {
    case checkup, cleanup, protection, speed, apps, files, history

    var id: String { rawValue }

    var modules: [Module] {
        switch self {
        case .checkup: [.checkup]
        case .cleanup: [.systemJunk, .developer, .leftovers, .trash]
        case .protection: [.protection]
        case .speed: [.memory, .maintenance, .startupItems]
        case .apps: [.uninstaller]
        case .files: [.overview, .largeFiles, .duplicates, .similarPhotos, .cloud, .spaceMap]
        case .history: [.history]
        }
    }

    var title: String {
        switch self {
        case .checkup: "Check-up"
        case .cleanup: "Cleanup"
        case .protection: "Protection"
        case .speed: "Speed"
        case .apps: "Apps"
        case .files: "Files & Storage"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .checkup: "stethoscope"
        case .cleanup: "sparkles"
        case .protection: "checkmark.shield.fill"
        case .speed: "gauge.with.dots.needle.67percent"
        case .apps: "square.grid.2x2.fill"
        case .files: "internaldrive.fill"
        case .history: "clock.arrow.circlepath"
        }
    }

    var tint: Color {
        switch self {
        case .checkup: .pink
        case .cleanup: .teal
        case .protection: .red
        case .speed: .blue
        case .apps: .orange
        case .files: .indigo
        case .history: .gray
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

    /// The short name used on a tab.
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
