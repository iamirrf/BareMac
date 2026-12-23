import Foundation

/// A place where developer tools and AI apps keep files they can make again.
///
/// Zones are the allowlist for `.developerCache`: `SafetyPolicy` accepts a path only
/// when it is exactly a zone (`.whole`) or directly inside one (`.children`).
/// `*` matches any single folder name.
public struct DeveloperZone: Sendable, Hashable, Identifiable {
    public enum Group: String, Sendable, CaseIterable, Hashable {
        case xcode, packages, appCaches, aiModels
    }

    public enum Shape: Sendable, Hashable {
        /// The folder itself is one item.
        case whole
        /// Each folder inside is its own item.
        case children
        /// Each folder inside is its own item; the newest `n` (by date) are never suggested.
        case childrenKeepingNewest(Int)
    }

    public let id: String
    public let group: Group
    /// Home-relative path components. `*` matches one component.
    public let path: [String]
    public let shape: Shape
    public let title: String
    public let explanation: String
    public let suggested: Bool
    /// Bundle IDs of apps that use this folder; while one is open nothing here is suggested.
    public let users: [String]

    public init(id: String, group: Group, path: String, shape: Shape, title: String, explanation: String,
                suggested: Bool, users: [String] = []) {
        self.id = id
        self.group = group
        self.path = path.split(separator: "/").map(String.init)
        self.shape = shape
        self.title = title
        self.explanation = explanation
        self.suggested = suggested
        self.users = users
    }

    /// Folder names an app-cache wildcard never matches.
    static let excludedAppFolders: Set<String> = ["baremac", "mobilesync", "addressbook", "callhistorydb", "clouddocs", "knowledge"]

    /// Whether home-relative `components` name this zone (`.whole`) or an item directly inside it.
    public func accepts(_ components: [String]) -> Bool {
        let expected: Int
        switch shape {
        case .whole: expected = path.count
        case .children, .childrenKeepingNewest: expected = path.count + 1
        }
        guard components.count == expected else { return false }
        for (component, pattern) in zip(components, path) {
            if pattern == "*" {
                let lowered = component.lowercased()
                if lowered.hasPrefix("com.apple.") || lowered == "apple" || Self.excludedAppFolders.contains(lowered) || component.hasPrefix(".") {
                    return false
                }
            } else if component != pattern {
                return false
            }
        }
        if expected > path.count, let last = components.last, last.hasPrefix(".") { return false }
        return true
    }

    // MARK: - The zones

    public static let all: [DeveloperZone] = xcode + packages + appCaches + aiModels

    static let xcode: [DeveloperZone] = [
        DeveloperZone(
            id: "xcode.derivedData", group: .xcode, path: "Library/Developer/Xcode/DerivedData", shape: .children,
            title: "Build data", explanation: "Intermediate build files and indexes for one project. Xcode rebuilds them the next time you build.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.iosDeviceSupport", group: .xcode, path: "Library/Developer/Xcode/iOS DeviceSupport", shape: .childrenKeepingNewest(2),
            title: "iPhone and iPad support files", explanation: "Debug symbols Xcode copied from a device running this iOS version. Xcode copies them again if you connect that device.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.watchDeviceSupport", group: .xcode, path: "Library/Developer/Xcode/watchOS DeviceSupport", shape: .childrenKeepingNewest(1),
            title: "Apple Watch support files", explanation: "Debug symbols for one watchOS version. Xcode copies them again when needed.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.tvDeviceSupport", group: .xcode, path: "Library/Developer/Xcode/tvOS DeviceSupport", shape: .childrenKeepingNewest(1),
            title: "Apple TV support files", explanation: "Debug symbols for one tvOS version. Xcode copies them again when needed.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.visionDeviceSupport", group: .xcode, path: "Library/Developer/Xcode/visionOS DeviceSupport", shape: .childrenKeepingNewest(1),
            title: "Vision Pro support files", explanation: "Debug symbols for one visionOS version. Xcode copies them again when needed.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.deviceLogs", group: .xcode, path: "Library/Developer/Xcode/iOS Device Logs", shape: .whole,
            title: "Device logs", explanation: "Crash and console logs Xcode pulled from your devices.",
            suggested: true, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.archives", group: .xcode, path: "Library/Developer/Xcode/Archives", shape: .children,
            title: "Archives", explanation: "App builds you archived for release, with their debug symbols. Keep the ones you may need to read crash reports for.",
            suggested: false, users: ["com.apple.dt.Xcode"]
        ),
        DeveloperZone(
            id: "xcode.simulatorCaches", group: .xcode, path: "Library/Developer/CoreSimulator/Caches", shape: .whole,
            title: "Simulator caches", explanation: "Files the Simulator keeps to start faster. It makes them again.",
            suggested: true, users: ["com.apple.dt.Xcode", "com.apple.iphonesimulator"]
        ),
    ]

    static let packages: [DeveloperZone] = [
        DeveloperZone(id: "pkg.npm", group: .packages, path: ".npm/_cacache", shape: .whole,
                      title: "npm download cache", explanation: "Packages npm downloaded before. npm downloads them again when a project needs them.", suggested: true),
        DeveloperZone(id: "pkg.pnpm", group: .packages, path: "Library/pnpm/store", shape: .whole,
                      title: "pnpm store", explanation: "pnpm's shared package store. Projects re-link packages on the next install.", suggested: false),
        DeveloperZone(id: "pkg.bun", group: .packages, path: ".bun/install/cache", shape: .whole,
                      title: "Bun download cache", explanation: "Packages Bun downloaded before. Bun downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.gradle", group: .packages, path: ".gradle/caches", shape: .whole,
                      title: "Gradle caches", explanation: "Downloaded libraries and build caches. The next Gradle build downloads what it needs.", suggested: true,
                      users: ["com.google.android.studio"]),
        DeveloperZone(id: "pkg.cargo", group: .packages, path: ".cargo/registry/cache", shape: .whole,
                      title: "Cargo download cache", explanation: "Rust crates Cargo downloaded before. Cargo downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.go", group: .packages, path: "go/pkg/mod/cache/download", shape: .whole,
                      title: "Go module download cache", explanation: "Go modules downloaded before. Go downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.pub", group: .packages, path: ".pub-cache/hosted", shape: .whole,
                      title: "Dart and Flutter packages", explanation: "Packages from pub.dev. Run flutter pub get in a project to fetch them again.", suggested: false),
        DeveloperZone(id: "pkg.android", group: .packages, path: ".android/cache", shape: .whole,
                      title: "Android SDK cache", explanation: "Temporary files from Android tools. They're made again when needed.", suggested: true,
                      users: ["com.google.android.studio"]),
        DeveloperZone(id: "pkg.cocoapodsRepos", group: .packages, path: ".cocoapods/repos", shape: .children,
                      title: "CocoaPods spec repos", explanation: "Copies of CocoaPods spec repositories. pod install fetches them again.", suggested: false),
        DeveloperZone(id: "pkg.uv", group: .packages, path: ".cache/uv", shape: .whole,
                      title: "uv cache", explanation: "Python packages uv downloaded before. uv downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.yarn", group: .packages, path: ".yarn/berry/cache", shape: .whole,
                      title: "Yarn cache", explanation: "Packages Yarn downloaded before. Yarn downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.nodeGyp", group: .packages, path: ".node-gyp", shape: .whole,
                      title: "Node build headers", explanation: "Headers for building Node add-ons. They're downloaded again when needed.", suggested: true),
        DeveloperZone(id: "pkg.composer", group: .packages, path: ".composer/cache", shape: .whole,
                      title: "Composer cache", explanation: "PHP packages Composer downloaded before. Composer downloads them again when needed.", suggested: true),
        DeveloperZone(id: "pkg.preCommit", group: .packages, path: ".cache/pre-commit", shape: .whole,
                      title: "pre-commit environments", explanation: "Tools pre-commit set up for your hooks. It sets them up again on the next commit.", suggested: true),
        DeveloperZone(id: "pkg.puppeteer", group: .packages, path: ".cache/puppeteer", shape: .whole,
                      title: "Puppeteer browsers", explanation: "Browsers Puppeteer downloaded for tests. Reinstall Puppeteer in a project to get them back.", suggested: false),
        DeveloperZone(id: "pkg.maven", group: .packages, path: ".m2/repository", shape: .whole,
                      title: "Maven repository", explanation: "Libraries Maven downloaded, and any you installed yourself. Maven downloads public ones again.", suggested: false),
        DeveloperZone(id: "pkg.nuget", group: .packages, path: ".nuget/packages", shape: .whole,
                      title: "NuGet packages", explanation: "Packages .NET projects share. dotnet restore downloads them again.", suggested: false),
    ]

    /// Electron and Chromium-based apps keep web caches inside Application Support.
    static let appCaches: [DeveloperZone] = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache"].map { folder in
        DeveloperZone(
            id: "app.\(folder)", group: .appCaches, path: "Library/Application Support/*/\(folder)", shape: .whole,
            title: folder, explanation: "Web content cache kept by an app built on Chromium. The app makes it again when needed.",
            suggested: true
        )
    }

    static let aiModels: [DeveloperZone] = [
        DeveloperZone(id: "ai.ollama", group: .aiModels, path: ".ollama/models", shape: .whole,
                      title: "Ollama models", explanation: "Local AI models downloaded by Ollama. Download them again with ollama pull.", suggested: false),
        DeveloperZone(id: "ai.huggingface", group: .aiModels, path: ".cache/huggingface/hub", shape: .children,
                      title: "Hugging Face model", explanation: "A model or dataset downloaded from Hugging Face. Tools download it again when they need it.", suggested: false),
        DeveloperZone(id: "ai.lmstudio", group: .aiModels, path: ".lmstudio/models", shape: .children,
                      title: "LM Studio models", explanation: "Local AI models downloaded in LM Studio, grouped by publisher.", suggested: false),
        DeveloperZone(id: "ai.lmstudioOld", group: .aiModels, path: ".cache/lm-studio/models", shape: .children,
                      title: "LM Studio models", explanation: "Local AI models downloaded in older versions of LM Studio, grouped by publisher.", suggested: false),
        DeveloperZone(id: "ai.whisper", group: .aiModels, path: ".cache/whisper", shape: .whole,
                      title: "Whisper models", explanation: "Speech-to-text models downloaded by Whisper tools.", suggested: false),
        DeveloperZone(id: "ai.torch", group: .aiModels, path: ".cache/torch/hub", shape: .whole,
                      title: "PyTorch models", explanation: "Models PyTorch downloaded from its hub. It downloads them again when a script needs them.", suggested: false),
    ]
}

public struct DeveloperJunkResult: Sendable {
    public struct Section: Sendable, Identifiable, Hashable {
        public var id: DeveloperZone.Group { group }
        public let group: DeveloperZone.Group
        public let title: String
        public let explanation: String
        public let items: [FoundItem]
    }

    public let sections: [Section]
    public var allItems: [FoundItem] { sections.flatMap(\.items) }
    public var cleanableBytes: Int64 { allItems.cleanableBytes }
    public var suggestedBytes: Int64 { allItems.suggestedBytes }
}

/// Xcode build data, package manager caches, Chromium app caches and local AI models.
public struct DeveloperJunkScanner: Sendable {
    public let environment: ScanEnvironment
    public let policy: SafetyPolicy
    public let inventory: AppInventory?
    public let runningBundleIdentifiers: Set<String>
    public let ignored: IgnoreList

    public init(environment: ScanEnvironment, policy: SafetyPolicy, inventory: AppInventory? = nil,
                runningBundleIdentifiers: Set<String> = [], ignored: IgnoreList = IgnoreList()) {
        self.environment = environment
        self.policy = policy
        self.inventory = inventory
        self.runningBundleIdentifiers = Set(runningBundleIdentifiers.map { $0.lowercased() })
        self.ignored = ignored
    }

    @concurrent public func scan(progress: ProgressHandler? = nil) async throws -> DeveloperJunkResult {
        let builder = ItemBuilder(policy: policy)
        let groups = DeveloperZone.Group.allCases
        var throttle = ProgressThrottle()
        var visited = 0
        var sections: [DeveloperJunkResult.Section] = []

        for (index, group) in groups.enumerated() {
            try checkCancellation()
            progress?(ScanProgress(phase: "Measuring \(Self.title(group).lowercased())", itemsVisited: visited,
                                   fraction: Double(index) / Double(groups.count)))
            var items: [FoundItem] = []
            for zone in DeveloperZone.all where zone.group == group {
                for candidate in candidates(for: zone) {
                    try checkCancellation()
                    visited += 1
                    if let progress, throttle.shouldEmit() {
                        progress(ScanProgress(phase: "Measuring \(Self.title(group).lowercased())",
                                              currentPath: PathTools.abbreviated(candidate.url.path, home: environment.home.path),
                                              itemsVisited: visited, bytesSeen: items.totalBytes,
                                              fraction: Double(index) / Double(groups.count)))
                    }
                    guard !ignored.contains(candidate.url) else { continue }
                    let item = try builder.make(
                        url: candidate.url, category: .developerCache, name: candidate.name,
                        explanation: zone.explanation, owner: candidate.owner,
                        suggested: candidate.suggested, note: candidate.note
                    )
                    if item.bytes > 0 { items.append(item) }
                }
            }
            items.sort { $0.bytes > $1.bytes }
            sections.append(.init(group: group, title: Self.title(group), explanation: Self.explanation(group), items: items))
        }
        return DeveloperJunkResult(sections: sections)
    }

    // MARK: - Candidates

    struct Candidate {
        let url: URL
        let name: String
        let owner: AppRef?
        let suggested: Bool
        let note: String?
    }

    func candidates(for zone: DeveloperZone) -> [Candidate] {
        let roots = expand(zone.path)
        var result: [Candidate] = []
        for root in roots {
            let wildcardName = wildcardComponent(in: root, zone: zone)
            let owner = wildcardName.flatMap(app(named:))
            let users = zone.users.map { $0.lowercased() } + (owner.map { [$0.bundleIdentifier.lowercased()] } ?? [])
            let openApp = users.first { runningBundleIdentifiers.contains($0) }
            var note = openApp.map { "\(appName(for: $0)) is open. Quit it first for the cleanest result." }
            // A cache inside an unknown app's folder is offered, never suggested: BareMac
            // can't check whether its app is open.
            let ownerKnown = wildcardName == nil || owner != nil
            if !ownerKnown { note = "BareMac can't tell which app made this, so it isn't picked for you. Quit that app before moving it." }
            let canSuggest = zone.suggested && openApp == nil && ownerKnown

            switch zone.shape {
            case .whole:
                guard fileStatus(root.path)?.isDirectory == true else { continue }
                let name = wildcardName.map { "\(owner?.name ?? $0): \(zone.title)" } ?? zone.title
                result.append(Candidate(url: root, name: name, owner: owner, suggested: canSuggest, note: note))

            case .children, .childrenKeepingNewest:
                let children = DirectoryListing.of(root).urls.filter { fileStatus($0.path)?.isDirectory == true }
                var keep: Set<URL> = []
                if case let .childrenKeepingNewest(count) = zone.shape {
                    let newest = children.sorted {
                        (fileStatus($0.path)?.modificationDate ?? .distantPast) > (fileStatus($1.path)?.modificationDate ?? .distantPast)
                    }
                    keep = Set(newest.prefix(count))
                }
                for child in children {
                    let kept = keep.contains(child)
                    result.append(Candidate(
                        url: child, name: Self.childName(child.lastPathComponent, zone: zone), owner: owner,
                        suggested: canSuggest && !kept,
                        note: kept ? "One of the newest, so BareMac keeps it for the devices you use now." : note
                    ))
                }
            }
        }
        return result
    }

    /// Expands `*` components against the real folders in the home folder.
    func expand(_ pattern: [String]) -> [URL] {
        var current: [URL] = [environment.home]
        for component in pattern {
            if component == "*" {
                current = current.flatMap { DirectoryListing.of($0).urls.filter { fileStatus($0.path)?.isDirectory == true } }
            } else {
                current = current.map { $0.appending(path: component, directoryHint: .isDirectory) }
            }
        }
        let home = environment.home.path
        return current.filter { url in
            guard let components = PathTools.components(of: url.path, below: home) else { return false }
            return DeveloperZone(id: "", group: .packages, path: pattern.joined(separator: "/"), shape: .whole, title: "", explanation: "", suggested: false)
                .accepts(components)
        }
    }

    private func wildcardComponent(in url: URL, zone: DeveloperZone) -> String? {
        guard let index = zone.path.firstIndex(of: "*"),
              let components = PathTools.components(of: url.path, below: environment.home.path),
              index < components.count
        else { return nil }
        return components[index]
    }

    /// Application Support folder names that don't match their app's name.
    static let knownAppFolders: [String: String] = [
        "code": "com.microsoft.vscode",
        "code - insiders": "com.microsoft.vscodeinsiders",
        "cursor": "com.todesktop.230313mzl4w4u92",
        "discord": "com.hnc.discord",
        "slack": "com.tinyspeck.slackmacgap",
        "claude": "com.anthropic.claudefordesktop",
        "microsoft teams": "com.microsoft.teams2",
        "notion": "notion.id",
        "figma": "com.figma.desktop",
        "obsidian": "md.obsidian",
        "windsurf": "com.exafunction.windsurf",
        "postman": "com.postmanlabs.mac",
        "spotify": "com.spotify.client",
        "whatsapp": "net.whatsapp.whatsapp",
    ]

    private func app(named name: String) -> AppRef? {
        guard let inventory else { return nil }
        let lowered = name.lowercased()
        if let identifier = Self.knownAppFolders[lowered], let app = inventory.app(withIdentifier: identifier) {
            return app.ref
        }
        return inventory.apps.first { $0.name.lowercased() == lowered || $0.bundleIdentifier.lowercased() == lowered }?.ref
    }

    private func appName(for bundleIdentifier: String) -> String {
        if let app = inventory?.app(withIdentifier: bundleIdentifier) { return app.name }
        switch bundleIdentifier {
        case "com.apple.dt.xcode": return "Xcode"
        case "com.apple.iphonesimulator": return "Simulator"
        default: return BundleID.displayName(for: bundleIdentifier)
        }
    }

    static func childName(_ name: String, zone: DeveloperZone) -> String {
        switch zone.id {
        case "xcode.derivedData":
            // "MyApp-abcdefghijklmnop" → "MyApp"
            if let dash = name.lastIndex(of: "-"), name.distance(from: dash, to: name.endIndex) > 10 {
                return "\(name[..<dash]) build data"
            }
            return "\(name) build data"
        case "xcode.iosDeviceSupport", "xcode.watchDeviceSupport", "xcode.tvDeviceSupport", "xcode.visionDeviceSupport":
            return "\(zone.title.replacingOccurrences(of: " support files", with: "")) \(name)"
        case "xcode.archives":
            return "Archives from \(name)"
        case "ai.huggingface":
            // "models--meta-llama--Llama-3-8B" → "meta-llama/Llama-3-8B"
            let parts = name.components(separatedBy: "--")
            if parts.count >= 3 { return "\(parts[1])/\(parts.dropFirst(2).joined(separator: "--"))" }
            return name
        case "ai.lmstudio", "ai.lmstudioOld":
            return "\(name) models"
        default:
            return name
        }
    }

    public static func title(_ group: DeveloperZone.Group) -> String {
        switch group {
        case .xcode: "Xcode"
        case .packages: "Package managers"
        case .appCaches: "App web caches"
        case .aiModels: "Local AI models"
        }
    }

    public static func explanation(_ group: DeveloperZone.Group) -> String {
        switch group {
        case .xcode: "Build data, device support files and simulator caches Xcode makes again."
        case .packages: "Downloads npm, Gradle, Cargo, Go and other tools keep. They download them again when a project needs them."
        case .appCaches: "Web caches inside apps built on Chromium, such as Slack, Discord, VS Code and many AI apps."
        case .aiModels: "Large model files from local AI tools. BareMac never picks these for you."
        }
    }
}
