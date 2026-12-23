import AppKit
import BareMacCore
import SwiftUI

/// Live numbers right in the menu bar, for people who like to see them. All off at
/// first. The small-label-over-value look follows Stats (github.com/exelban/stats, MIT).
enum MenuBarNumber: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network, battery

    static let key = "menuBarNumbers"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: "Processor"
        case .memory: "Memory"
        case .disk: "Free space"
        case .network: "Network speed"
        case .battery: "Battery"
        }
    }

    static func chosen(_ raw: String) -> [MenuBarNumber] {
        let names = raw.split(separator: ",").map(String.init)
        return allCases.filter { names.contains($0.rawValue) }
    }

    static func raw(_ chosen: [MenuBarNumber]) -> String { chosen.map(\.rawValue).joined(separator: ",") }

    /// Numbers are on, and the menu bar item is showing.
    static var isSampling: Bool {
        let defaults = UserDefaults.standard
        return (defaults.object(forKey: AppDelegate.menuBarKey) as? Bool ?? true) && !chosen(defaults.string(forKey: key) ?? "").isEmpty
    }
}

/// What sits in the menu bar: BareMac's gauge, or the numbers you picked.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @AppStorage(MenuBarNumber.key) private var raw = ""

    var body: some View {
        let chosen = MenuBarNumber.chosen(raw)
        if chosen.isEmpty {
            Image(systemName: "gauge.with.dots.needle.67percent").accessibilityLabel("BareMac")
        } else {
            let columns = chosen.map { column($0) }
            Image(nsImage: MenuBarImage.draw(columns))
                .accessibilityLabel("BareMac. " + columns.map { "\($0.top) \($0.bottom)" }.joined(separator: ", "))
        }
    }

    private func column(_ number: MenuBarNumber) -> MenuBarImage.Column {
        let monitor = model.monitor
        return switch number {
        case .cpu: .init(top: "CPU", bottom: monitor.cpuLoad.map { Format.percent($0) } ?? "–", widest: "100%")
        case .memory: .init(top: "RAM", bottom: monitor.memory.map { Format.percent($0.usedFraction) } ?? "–", widest: "100%")
        case .disk: .init(top: "SSD", bottom: model.disk.map { Format.bytes($0.availableForImportantUsageBytes) } ?? "–", widest: "888 GB")
        case .battery: .init(top: "BAT", bottom: monitor.battery.map { "\($0.percent)%" } ?? "–", widest: "100%")
        case .network: .init(top: "↑ " + speed(monitor.uploadPerSecond), bottom: "↓ " + speed(monitor.downloadPerSecond), widest: "↓ 888.8 MB/s", isPair: true)
        }
    }

    private func speed(_ value: Double?) -> String { value.map { Format.bytes(Int64($0)) + "/s" } ?? "–" }
}

/// Draws the numbers as one template image, so macOS colours them for any menu bar.
@MainActor
enum MenuBarImage {
    struct Column {
        let top: String
        let bottom: String
        /// The longest text expected here, so the menu bar doesn't shuffle as numbers change.
        let widest: String
        var isPair = false
    }

    private static let caption = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let value = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
    private static let pair = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)

    static func draw(_ columns: [Column]) -> NSImage {
        let height: CGFloat = 22, gap: CGFloat = 9
        let widths = columns.map { column in
            let font = column.isPair ? pair : value
            return ceil(max(width(column.widest, font), width(column.bottom, font), width(column.top, column.isPair ? pair : caption)))
        }
        let size = NSSize(width: widths.reduce(0, +) + gap * CGFloat(max(columns.count - 1, 0)), height: height)
        let image = NSImage(size: size)
        image.lockFocus()
        var x: CGFloat = 0
        for (column, width) in zip(columns, widths) {
            if column.isPair {
                text(column.top, pair, x: x, y: 10.5)
                text(column.bottom, pair, x: x, y: 0.5)
            } else {
                text(column.top, caption, x: x, y: 12.5)
                text(column.bottom, value, x: x, y: 0)
            }
            x += width + gap
        }
        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private static func width(_ string: String, _ font: NSFont) -> CGFloat { (string as NSString).size(withAttributes: [.font: font]).width }

    private static func text(_ string: String, _ font: NSFont, x: CGFloat, y: CGFloat) {
        (string as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: NSColor.black])
    }
}
