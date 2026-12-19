import Foundation
import UserNotifications

/// How often Smart Scan runs on its own. Automatic scans only measure; nothing
/// moves until you open BareMac and review.
enum AutoScan: String, CaseIterable, Identifiable {
    case off, daily, weekly

    static let key = "autoScan"
    static let lastKey = "lastSmartScan"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Never"
        case .daily: "Every day"
        case .weekly: "Every week"
        }
    }

    var interval: TimeInterval? {
        switch self {
        case .off: nil
        case .daily: 86_400
        case .weekly: 7 * 86_400
        }
    }

    static var current: AutoScan {
        AutoScan(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .weekly
    }

    static func notify(_ body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Smart Scan found something worth a look"
            content.body = body + " Nothing has been moved."
            center.add(UNNotificationRequest(identifier: "smart-scan", content: content, trigger: nil))
        }
    }
}
