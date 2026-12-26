import BareMacCore
import Foundation

/// What the Check-up says, in plain words. No score: a headline, and a short list of
/// things worth doing, each with the fact behind it and one button. Nothing is
/// counted against the Mac unless it actually costs space, speed or safety.
struct CheckupStatus: Equatable {
    enum Level: Int, Comparable {
        case fine, worth, urgent
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    enum Action: Equatable {
        case cleanSuggested
        case open(Module)
    }

    struct Item: Equatable, Identifiable {
        var id: String { title }
        let level: Level
        let symbol: String
        let title: String
        let detail: String
        let button: String?
        let action: Action?
    }

    let level: Level
    let headline: String
    let items: [Item]

    @MainActor
    static func compute(model: AppModel) -> CheckupStatus {
        var items: [Item] = []
        var diskHeadline: String?

        if let disk = model.disk, disk.totalBytes > 0 {
            let free = Double(disk.availableForImportantUsageBytes) / Double(disk.totalBytes)
            if free < 0.20 {
                let urgent = free < 0.10
                if urgent { diskHeadline = "Your disk is almost full" }
                items.append(Item(
                    level: urgent ? .urgent : .worth,
                    symbol: "internaldrive",
                    title: "\(Format.bytes(disk.availableForImportantUsageBytes)) free on your disk",
                    detail: urgent
                        ? "macOS slows down and updates can fail when less than 10% is free. Large and old files are the quickest win."
                        : "Under 20% free. A look at your largest files usually frees the most.",
                    button: "See Large Files",
                    action: .open(.largeFiles)
                ))
            }
        }

        let suggested = model.suggestedBytes
        if suggested > 0 {
            items.append(Item(
                level: suggested >= 1_000_000_000 ? .worth : .fine,
                symbol: "sparkles",
                title: "\(Format.bytes(suggested)) of caches and leftovers can go",
                detail: "Only things apps rebuild on their own, like caches, logs and build data. You review the list first, and it all goes to the Trash.",
                button: "Review & Clean",
                action: .cleanSuggested
            ))
        }

        if let audit = model.protection.audit.value {
            let suspicious = audit.findings.filter { $0.level == .suspicious }.count
            if suspicious > 0 {
                items.append(Item(
                    level: .worth,
                    symbol: "exclamationmark.shield",
                    title: "\(Format.count(suspicious, "background item")) looks suspicious",
                    detail: "It runs in the background and carries signs that adware leaves, like no developer signature.",
                    button: "Review",
                    action: .open(.protection)
                ))
            }
            let broken = audit.findings.filter { $0.reasons.contains { $0.hasPrefix("The program it starts is gone") } }.count
            if broken > 0 {
                items.append(Item(
                    level: .fine,
                    symbol: "bolt.horizontal",
                    title: "\(Format.count(broken, "startup item")) points to an app that's gone",
                    detail: "Harmless, but it tries to start at every login. You can turn it off.",
                    button: "Open Startup",
                    action: .open(.startupItems)
                ))
            }
        }

        if let memory = model.monitor.memory, memory.pressure != .normal {
            items.append(Item(
                level: memory.pressure == .critical ? .urgent : .worth,
                symbol: "memorychip",
                title: memory.pressure == .critical ? "Memory is under heavy pressure" : "Memory is tight",
                detail: "Your Mac is compressing and swapping to keep up. Quitting the app that uses the most helps right away.",
                button: "See Memory",
                action: .open(.memory)
            ))
        }

        if let trash = model.trash.result, trash.total.allocatedBytes >= 1_000_000_000 {
            items.append(Item(
                level: .fine,
                symbol: "trash",
                title: "The Trash holds \(Format.bytes(trash.total.allocatedBytes))",
                detail: "That space comes back when you empty the Trash in Finder.",
                button: "Open Trash",
                action: .open(.trash)
            ))
        }

        if let battery = model.monitor.battery, let health = battery.health, health < 0.8 {
            items.append(Item(
                level: .fine,
                symbol: "battery.50percent",
                title: "The battery holds \(Format.percent(health)) of its first charge",
                detail: "Normal wear. Apple suggests a service once it drops below 80%.",
                button: nil,
                action: nil
            ))
        }

        items.sort { $0.level > $1.level }
        let level = items.map(\.level).max() ?? .fine
        let headline: String = switch level {
        case .urgent: diskHeadline ?? "Your Mac needs a little help"
        case .worth: "A few things are worth a look"
        case .fine: "Your Mac is in good shape"
        }
        return CheckupStatus(level: level, headline: headline, items: items)
    }
}
