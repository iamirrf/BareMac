import Foundation

public struct InstallersResult: Sendable {
    public let items: [FoundItem]
    /// Folders macOS wouldn't let BareMac read.
    public let hiddenFolders: [String]
    public var cleanableBytes: Int64 { items.cleanableBytes }
}

/// Disk images and packages you already installed from. They sit in Downloads, on the
/// Desktop or in Documents, so they're your files: BareMac never ticks one for you.
public struct InstallersScanner: Sendable {
    public let environment: ScanEnvironment
    public let policy: SafetyPolicy
    public let ignored: IgnoreList

    public static let folders = ["Downloads", "Desktop", "Documents"]
    public static let extensions: Set<String> = ["dmg", "pkg", "mpkg", "xip"]

    public init(environment: ScanEnvironment, policy: SafetyPolicy, ignored: IgnoreList = IgnoreList()) {
        self.environment = environment
        self.policy = policy
        self.ignored = ignored
    }

    @concurrent public func scan(progress: ProgressHandler? = nil) async throws -> InstallersResult {
        let builder = ItemBuilder(policy: policy)
        var items: [FoundItem] = []
        var hidden: [String] = []
        for name in Self.folders {
            let folder = environment.home.appending(path: name, directoryHint: .isDirectory)
            progress?(ScanProgress(phase: "Looking for installers"))
            let top = DirectoryListing.of(folder)
            if !top.isReadable { hidden.append(name) }
            // The folder itself and one level down; a real directory, never a link or a package.
            let below = top.urls.filter { $0.pathExtension.isEmpty && fileStatus($0.path)?.isDirectory == true }
                .flatMap { DirectoryListing.of($0).urls }
            for url in top.urls + below where Self.extensions.contains(url.pathExtension.lowercased()) && !ignored.contains(url) {
                try checkCancellation()
                guard fileStatus(url.path)?.isRegularFile == true else { continue }
                let item = try builder.make(
                    url: url, category: .userFile, name: url.lastPathComponent,
                    explanation: "An installer you downloaded. Once the app is installed you don't need it, and you can download it again."
                )
                if item.bytes > 0 { items.append(item) }
            }
        }
        return InstallersResult(items: items.sorted { $0.bytes > $1.bytes }, hiddenFolders: hidden)
    }
}
