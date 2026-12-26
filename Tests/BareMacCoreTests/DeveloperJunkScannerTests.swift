import Darwin
import Foundation
import Testing
@testable import BareMacCore

@Suite("Developer & AI")
struct DeveloperJunkScannerTests {
    private func scan(_ fx: Fixture, running: Set<String> = [], ignored: IgnoreList = IgnoreList()) async throws -> DeveloperJunkResult {
        let environment = fx.environment()
        let inventory = AppInventory.scan(environment: environment)
        return try await DeveloperJunkScanner(
            environment: environment, policy: fx.policy(), inventory: inventory,
            runningBundleIdentifiers: running, ignored: ignored
        ).scan()
    }

    private func item(_ result: DeveloperJunkResult, _ url: URL) -> FoundItem? {
        result.allItems.first { $0.url.path == url.path }
    }

    @Test("Finds Xcode build data per project with exact sizes and suggests it")
    func derivedData() async throws {
        let fx = try Fixture()
        let project = try fx.directory("Library/Developer/Xcode/DerivedData/MyApp-abcdefghijklmnopqrstuvwxyz")
        try fx.file("Build/a.o", size: 200_000, under: project)
        let result = try await scan(fx)
        let found = try #require(item(result, project))
        #expect(found.isCleanable && found.isSuggested)
        #expect(found.name == "MyApp build data")
        #expect(found.bytes == foundationAllocatedSize(project))
        #expect(found.category == .developerCache)
    }

    @Test("Nothing in Xcode's folders is suggested while Xcode is open")
    func xcodeOpen() async throws {
        let fx = try Fixture()
        let project = try fx.directory("Library/Developer/Xcode/DerivedData/MyApp-abcdefghijklmnopqrstuvwxyz")
        try fx.file("a", size: 5_000, under: project)
        let result = try await scan(fx, running: ["com.apple.dt.Xcode"])
        let found = try #require(item(result, project))
        #expect(found.isCleanable && !found.isSuggested)
        #expect(found.note?.contains("Xcode is open") == true)
    }

    @Test("Keeps the newest two iOS support folders unpicked")
    func deviceSupportKeepsNewest() async throws {
        let fx = try Fixture()
        var folders: [URL] = []
        for (index, version) in ["16.0", "17.0", "18.0"].enumerated() {
            let folder = try fx.directory("Library/Developer/Xcode/iOS DeviceSupport/\(version)")
            try fx.file("Symbols/x", size: 10_000, under: folder)
            var times = [timeval(tv_sec: 1_700_000_000 + index * 1000, tv_usec: 0), timeval(tv_sec: 1_700_000_000 + index * 1000, tv_usec: 0)]
            utimes(folder.path, &times)
            folders.append(folder)
        }
        let result = try await scan(fx)
        #expect(item(result, folders[0])?.isSuggested == true)
        #expect(item(result, folders[1])?.isSuggested == false)
        #expect(item(result, folders[2])?.isSuggested == false)
    }

    @Test("Archives and AI models are offered but never suggested")
    func neverSuggested() async throws {
        let fx = try Fixture()
        let archive = try fx.directory("Library/Developer/Xcode/Archives/2026-12-01")
        try fx.file("App.xcarchive/Info.plist", size: 1_000, under: archive)
        let ollama = try fx.directory(".ollama/models")
        try fx.file("blobs/sha256-1", size: 50_000, under: ollama)
        let hf = try fx.directory(".cache/huggingface/hub/models--meta-llama--Llama-3-8B")
        try fx.file("blobs/x", size: 30_000, under: hf)
        let result = try await scan(fx)
        for url in [archive, ollama, hf] {
            let found = try #require(item(result, url))
            #expect(found.isCleanable && !found.isSuggested)
        }
        #expect(item(result, hf)?.name == "meta-llama/Llama-3-8B")
    }

    @Test("Package caches are found in their exact folders")
    func packageCaches() async throws {
        let fx = try Fixture()
        let npm = try fx.directory(".npm/_cacache")
        try fx.file("content/a", size: 8_000, under: npm)
        let npmConfig = try fx.file(".npm/_logs/x.log", size: 100)
        let gradle = try fx.directory(".gradle/caches")
        try fx.file("modules/a.jar", size: 8_000, under: gradle)
        let result = try await scan(fx)
        #expect(item(result, npm)?.isSuggested == true)
        #expect(item(result, gradle)?.isSuggested == true)
        #expect(!result.allItems.contains { $0.url.path.hasPrefix(npmConfig.deletingLastPathComponent().path) })
    }

    @Test("Chromium app caches are suggested only for an app BareMac can identify")
    func appCaches() async throws {
        let fx = try Fixture()
        try fx.app("Slack", bundleID: "com.tinyspeck.slackmacgap")
        let slack = try fx.directory("Library/Application Support/Slack/Cache")
        try fx.file("data_1", size: 20_000, under: slack)
        let unknown = try fx.directory("Library/Application Support/Mystery/Code Cache")
        try fx.file("js/x", size: 20_000, under: unknown)
        let apple = try fx.directory("Library/Application Support/com.apple.something/Cache")
        try fx.file("x", size: 20_000, under: apple)

        let result = try await scan(fx)
        #expect(item(result, slack)?.isSuggested == true)
        #expect(item(result, slack)?.name == "Slack: Cache")
        let mystery = try #require(item(result, unknown))
        #expect(mystery.isCleanable && !mystery.isSuggested)
        #expect(item(result, apple) == nil)

        let open = try await scan(fx, running: ["com.tinyspeck.slackmacgap"])
        #expect(item(open, slack)?.isSuggested == false)
    }

    @Test("Ignored folders are left out")
    func ignoreList() async throws {
        let fx = try Fixture()
        let npm = try fx.directory(".npm/_cacache")
        try fx.file("a", size: 8_000, under: npm)
        let result = try await scan(fx, ignored: IgnoreList(paths: [npm.path]))
        #expect(item(result, npm) == nil)
    }

    @Test("The allowlist accepts zones exactly and nothing around them")
    func policy() throws {
        let fx = try Fixture()
        let policy = fx.policy()
        let derived = try fx.directory("Library/Developer/Xcode/DerivedData")
        let project = try fx.directory("Proj-abc", under: derived)
        let inner = try fx.directory("Build", under: project)
        let userData = try fx.directory("Library/Developer/Xcode/UserData")
        let ssh = try fx.directory(".ssh")
        let npmRoot = try fx.directory(".npm")

        #expect(policy.evaluate(project, as: .developerCache) == .allowed)
        #expect(!policy.evaluate(derived, as: .developerCache).isAllowed)
        #expect(!policy.evaluate(inner, as: .developerCache).isAllowed)
        #expect(!policy.evaluate(userData, as: .developerCache).isAllowed)
        #expect(!policy.evaluate(ssh, as: .developerCache).isAllowed)
        #expect(!policy.evaluate(npmRoot, as: .developerCache).isAllowed)

        // A symbolic link can't smuggle another folder in.
        let outsideTarget = try fx.directory("Secret", under: fx.outside)
        let link = derived.appending(path: "Sneaky-abc")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsideTarget)
        #expect(!policy.evaluate(link, as: .developerCache).isAllowed)
    }

    @Test("IgnoreList matches folders and everything inside them")
    func ignoreListMatching() {
        let list = IgnoreList(paths: ["/Users/a/Projects/", "/Users/a/Projects"])
        #expect(list.paths == ["/Users/a/Projects"])
        #expect(list.contains(URL(filePath: "/Users/a/Projects/x/y")))
        #expect(!list.contains(URL(filePath: "/Users/a/ProjectsOld")))
    }
}
