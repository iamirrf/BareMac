import Foundation

/// The only web addresses in BareMac. They open in your browser when you click
/// them; the app itself never connects to anything.
enum Links {
    static let repository = url("https://github.com/iamirrf/BareMac")
    static let safety = url("https://github.com/iamirrf/BareMac/blob/main/docs/safety.md")
    static let releases = url("https://github.com/iamirrf/BareMac/releases")
    static let issues = url("https://github.com/iamirrf/BareMac/issues")

    /// Builds one of the fixed addresses above without a force unwrap. The
    /// strings are shipped in the source and known to be valid, but if one is
    /// ever edited into an invalid string the app should land on a harmless
    /// local file URL instead of crashing before it can show anything.
    private static func url(_ string: String) -> URL {
        URL(string: string) ?? URL(fileURLWithPath: "/")
    }
}
