import Foundation

/// iCloud Drive files that are downloaded to this Mac. "Remove download" keeps the file
/// in iCloud and on your other devices and only frees the space here. Nothing is
/// moved or deleted: the file stays in Finder with a cloud icon and downloads again
/// when you open it.
public struct CloudFile: Sendable, Hashable, Identifiable {
    public var id: String { url.path }
    public let url: URL
    public let allocatedBytes: Int64
    public let lastOpened: Date?
}

public struct CloudResult: Sendable {
    public let files: [CloudFile]
    /// `false` when iCloud Drive isn't set up on this Mac or can't be read.
    public let isAvailable: Bool
    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.allocatedBytes } }
}

public struct CloudScanner: Sendable {
    public let environment: ScanEnvironment
    public let minimumBytes: Int64

    public init(environment: ScanEnvironment, minimumBytes: Int64 = 1_000_000) {
        self.environment = environment
        self.minimumBytes = minimumBytes
    }

    public var iCloudDrive: URL {
        environment.home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
    }

    @concurrent public func scan(progress: ProgressHandler? = nil) async throws -> CloudResult {
        guard fileStatus(iCloudDrive.path)?.isDirectory == true else { return CloudResult(files: [], isAvailable: false) }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
                                      .totalFileAllocatedSizeKey, .contentAccessDateKey]
        guard let enumerator = FileManager.default.enumerator(at: iCloudDrive, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
            return CloudResult(files: [], isAvailable: false)
        }
        var files: [CloudFile] = []
        var visited = 0
        var throttle = ProgressThrottle()
        while let url = enumerator.nextObject() as? URL {
            visited += 1
            if visited & 0xFF == 0 { try checkCancellation() }
            if let progress, throttle.shouldEmit() {
                progress(ScanProgress(phase: "Looking through iCloud Drive", currentPath: url.lastPathComponent, itemsVisited: visited,
                                      bytesSeen: files.reduce(0) { $0 + $1.allocatedBytes }))
            }
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus == .current
            else { continue }
            let bytes = Int64(values.totalFileAllocatedSize ?? 0)
            guard bytes >= minimumBytes else { continue }
            files.append(CloudFile(url: url, allocatedBytes: bytes, lastOpened: values.contentAccessDate))
        }
        files.sort { $0.allocatedBytes > $1.allocatedBytes }
        return CloudResult(files: files, isAvailable: true)
    }

    /// Removes the local copies. Returns the files macOS refused, with its reason.
    public static func removeDownloads(_ files: [CloudFile]) -> [(CloudFile, String)] {
        var failures: [(CloudFile, String)] = []
        for file in files {
            do {
                try FileManager.default.evictUbiquitousItem(at: file.url)
            } catch {
                failures.append((file, error.localizedDescription))
            }
        }
        return failures
    }
}
