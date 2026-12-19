import BareMacCore
import Foundation

/// The Mac's health out of 100, from a formula anyone can read:
/// free disk space 30, memory pressure 20, background items 20, battery 10,
/// broken startup items 10, maintenance 10. Every point taken off has a reason.
struct HealthScore: Equatable {
    struct Deduction: Equatable, Identifiable {
        var id: String { reason }
        let points: Int
        let reason: String
        let module: Module
    }

    let score: Int
    let deductions: [Deduction]

    var label: String {
        switch score {
        case 90...: "Excellent"
        case 75..<90: "Good"
        case 55..<75: "Fair"
        case 35..<55: "Poor"
        default: "Critical"
        }
    }

    @MainActor
    static func compute(model: AppModel) -> HealthScore {
        var deductions: [Deduction] = []

        if let disk = model.disk, disk.totalBytes > 0 {
            let free = Double(disk.availableForImportantUsageBytes) / Double(disk.totalBytes)
            let points: Int = switch free {
            case ..<0.05: 30
            case ..<0.10: 22
            case ..<0.15: 14
            case ..<0.20: 7
            default: 0
            }
            if points > 0 {
                deductions.append(Deduction(points: points, reason: "Only \(Format.percent(free)) of the disk is free.", module: .overview))
            }
        }

        if let memory = model.monitor.memory {
            switch memory.pressure {
            case .critical: deductions.append(Deduction(points: 20, reason: "Memory pressure is high.", module: .memory))
            case .warning: deductions.append(Deduction(points: 10, reason: "Memory is tight.", module: .memory))
            case .normal:
                if memory.total > 0, Double(memory.swapUsed) / Double(memory.total) > 0.5 {
                    deductions.append(Deduction(points: 5, reason: "A lot of memory has been swapped to disk.", module: .memory))
                }
            }
        }

        if let audit = model.protection.audit.value {
            let suspicious = audit.findings.filter { $0.level == .suspicious }.count
            let worth = audit.findings.filter { $0.level == .worth }.count
            let points = min(20, suspicious * 10 + worth * 3)
            if points > 0 {
                deductions.append(Deduction(points: points, reason: "\(Format.count(suspicious + worth, "background item")) to look at.", module: .protection))
            }
            let broken = audit.findings.filter { $0.reasons.contains { $0.hasPrefix("The program it starts is gone") } }.count
            if broken > 0 {
                deductions.append(Deduction(points: min(10, broken * 2), reason: "\(Format.count(broken, "startup item")) point to apps that are gone.", module: .startupItems))
            }
        }

        if let battery = model.monitor.battery, let health = battery.health, health < 0.8 {
            deductions.append(Deduction(points: health < 0.7 ? 10 : 5, reason: "The battery holds \(Format.percent(health)) of its original charge.", module: .overview))
        }

        let lastMaintenance = model.maintenance.lastRuns.values.map(\.date).max()
        if lastMaintenance.map({ Date().timeIntervalSince($0) > 30 * 86_400 }) ?? true {
            deductions.append(Deduction(points: 5, reason: "No maintenance task has run in the last 30 days.", module: .maintenance))
        }

        let total = deductions.reduce(0) { $0 + $1.points }
        return HealthScore(score: max(0, 100 - total), deductions: deductions.sorted { $0.points > $1.points })
    }
}
