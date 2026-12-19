import BareMacCore
import Foundation

/// Formatting shared by every screen.
enum Format {
    /// "2.31 GB"
    static func bytes(_ value: Int64) -> String { ByteText.string(value) }

    /// 0.423 → "42%"
    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// 93_784 seconds → "1d 2h"; 4_000 → "1h 6m".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let days = total / 86_400, hours = (total % 86_400) / 3_600, minutes = (total % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// ("2.31", "GB") for big headline numbers.
    static func splitBytes(_ value: Int64) -> (number: String, unit: String) {
        let text = ByteText.string(value)
        guard let index = text.lastIndex(where: { $0 == " " || $0 == "\u{00A0}" || $0 == "\u{202F}" }) else {
            return (text, "")
        }
        return (String(text[..<index]), String(text[text.index(after: index)...]))
    }

    /// "Zero KB" reads oddly in a headline; say "0 bytes".
    static func headline(_ value: Int64) -> String {
        value == 0 ? "0 bytes" : bytes(value)
    }

    /// "1 item" or "3 items", with the number locale formatted.
    /// Pass an explicit plural for words where adding "s" is wrong.
    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        let number = value.formatted(.number)
        return "\(number) \(value == 1 ? singular : (plural ?? singular + "s"))"
    }

    /// "just now" inside a minute, otherwise a full relative phrase
    /// such as "2 hours ago". `now` is injectable so tests stay steady.
    static func relative(_ date: Date, now: Date = Date()) -> String {
        if abs(date.timeIntervalSince(now)) < 60 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }

    /// Abbreviated day only, such as "Dec 18, 2026", no time.
    static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Abbreviated day plus a shortened time, for detail rows.
    static func dateTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Home relative path for display, so "/Users/name/Library" reads
    /// as "~/Library". Both overloads share the one abbreviation rule.
    static func path(_ url: URL, home: URL) -> String {
        PathTools.abbreviated(url.path, home: home.path)
    }

    /// The string form of the path overload above.
    static func path(_ path: String, home: URL) -> String {
        PathTools.abbreviated(path, home: home.path)
    }

    /// Accessible spoken size, e.g. "2.3 gigabytes".
    static func spokenBytes(_ value: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        formatter.includesActualByteCount = false
        return formatter.string(fromByteCount: value)
            .replacingOccurrences(of: "KB", with: "kilobytes")
            .replacingOccurrences(of: "MB", with: "megabytes")
            .replacingOccurrences(of: "GB", with: "gigabytes")
            .replacingOccurrences(of: "TB", with: "terabytes")
    }
}
