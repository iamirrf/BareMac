import Foundation

/// Paths the user asked BareMac to leave out of every scan. An ignored folder hides
/// everything inside it too.
public struct IgnoreList: Sendable, Hashable, Codable {
    public private(set) var paths: [String]

    public init(paths: [String] = []) {
        self.paths = Array(Set(paths.map(Self.normalize))).sorted()
    }

    public func contains(_ url: URL) -> Bool {
        let path = Self.normalize(url.path)
        return paths.contains { PathTools.isInsideOrEqual(path, $0) }
    }

    public mutating func add(_ url: URL) {
        let path = Self.normalize(url.path)
        guard !paths.contains(path) else { return }
        paths.append(path)
        paths.sort()
    }

    public mutating func remove(_ path: String) {
        paths.removeAll { $0 == Self.normalize(path) }
    }

    static func normalize(_ path: String) -> String {
        var path = (path as NSString).standardizingPath
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path
    }

    // MARK: Storage

    /// `~/Library/Application Support/BareMac/ignore-list.json`
    public static func defaultURL(home: URL) -> URL {
        LibraryPaths(home: home).bareMacSupport.appending(path: "ignore-list.json")
    }

    public static func load(from url: URL) -> IgnoreList {
        guard let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode(IgnoreList.self, from: data) else {
            return IgnoreList()
        }
        return IgnoreList(paths: list.paths)
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
