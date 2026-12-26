import Foundation
import ImageIO
import Vision

/// Photos that look alike: bursts, retakes, edits saved twice. Found with Apple's
/// on-device Vision feature prints, compared only with photos taken close in time, so
/// the work grows with the number of photos instead of its square.
public struct SimilarImageGroup: Sendable, Identifiable, Hashable {
    public var id: String { best.id }
    /// The one BareMac would keep: the most pixels, then the largest file, then the newest.
    public let best: FoundItem
    public let others: [FoundItem]
    public var reclaimableBytes: Int64 { others.cleanableBytes }
}

public struct SimilarImagesResult: Sendable {
    public let groups: [SimilarImageGroup]
    public let imagesCompared: Int
    public var reclaimableBytes: Int64 { groups.reduce(0) { $0 + $1.reclaimableBytes } }
}

public struct SimilarImagesScanner: Sendable {
    public let environment: ScanEnvironment
    public let policy: SafetyPolicy
    public let roots: [URL]
    /// Feature-print distance under which two photos count as similar.
    public let threshold: Float
    /// Only photos taken within this many seconds of each other are compared.
    public let window: TimeInterval
    public let limit: Int

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp"]

    public init(environment: ScanEnvironment, policy: SafetyPolicy, roots: [URL]? = nil,
                threshold: Float = 0.4, window: TimeInterval = 15 * 60, limit: Int = 8_000) {
        self.environment = environment
        self.policy = policy
        let home = environment.home
        self.roots = roots ?? ["Pictures", "Desktop", "Downloads", "Documents"].map { home.appending(path: $0, directoryHint: .isDirectory) }
        self.threshold = threshold
        self.window = window
        self.limit = limit
    }

    struct Candidate {
        let url: URL
        let date: Date
        let bytes: Int64
        var pixels: Int = 0
        var print: VNFeaturePrintObservation?
    }

    @concurrent public func scan(progress: ProgressHandler? = nil) async throws -> SimilarImagesResult {
        var candidates: [Candidate] = []
        let walk = UserFileWalk(home: environment.home, roots: roots.filter { fileStatus($0.path) != nil })
        try walk.run { file in
            guard candidates.count < limit,
                  Self.imageExtensions.contains((file.path as NSString).pathExtension.lowercased()),
                  file.logicalBytes > 20_000
            else { return }
            candidates.append(Candidate(url: URL(filePath: file.path), date: Self.captureDate(file.path) ?? file.modified, bytes: file.allocatedBytes))
        }
        candidates.sort { $0.date < $1.date }

        var throttle = ProgressThrottle()
        for index in candidates.indices {
            if index & 0x0F == 0 { try checkCancellation() }
            if let progress, throttle.shouldEmit() {
                progress(ScanProgress(phase: "Looking at photos", currentPath: candidates[index].url.lastPathComponent,
                                      itemsVisited: index, fraction: Double(index) / Double(max(candidates.count, 1))))
            }
            let request = VNGenerateImageFeaturePrintRequest()
            let handler = VNImageRequestHandler(url: candidates[index].url, options: [:])
            try? handler.perform([request])
            candidates[index].print = request.results?.first
            candidates[index].pixels = Self.pixelCount(candidates[index].url)
        }

        // Union photos that are similar to a neighbor taken close in time.
        var parent = Array(candidates.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in candidates.indices {
            guard let a = candidates[i].print else { continue }
            var j = i + 1
            while j < candidates.count, candidates[j].date.timeIntervalSince(candidates[i].date) <= window {
                if let b = candidates[j].print {
                    var distance: Float = .greatestFiniteMagnitude
                    if (try? a.computeDistance(&distance, to: b)) != nil, distance < threshold {
                        parent[root(j)] = root(i)
                    }
                }
                j += 1
            }
        }

        var clusters: [Int: [Int]] = [:]
        for i in candidates.indices where candidates[i].print != nil { clusters[root(i), default: []].append(i) }
        let builder = ItemBuilder(policy: policy)
        var groups: [SimilarImageGroup] = []
        for members in clusters.values where members.count > 1 {
            try checkCancellation()
            let ranked = members.sorted {
                let a = candidates[$0], b = candidates[$1]
                return (a.pixels, a.bytes, a.date) > (b.pixels, b.bytes, b.date)
            }
            let items = try ranked.map { index -> FoundItem in
                let candidate = candidates[index]
                return try builder.make(url: candidate.url, category: .userFile, name: candidate.url.lastPathComponent,
                                        explanation: "Looks very much like the other photos in this group.", suggested: false)
            }
            groups.append(SimilarImageGroup(best: items[0].informationOnly("BareMac keeps the best photo of each group."), others: Array(items.dropFirst())))
        }
        groups.sort { $0.reclaimableBytes > $1.reclaimableBytes }
        return SimilarImagesResult(groups: groups, imagesCompared: candidates.count)
    }

    static func pixelCount(_ url: URL) -> Int {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return 0 }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        return width * height
    }

    /// When the photo was taken, from its EXIF data.
    static func captureDate(_ path: String) -> Date? {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String
        else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }
}
