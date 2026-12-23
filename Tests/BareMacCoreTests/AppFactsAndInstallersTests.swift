import Foundation
import Testing
@testable import BareMacCore

@Suite("App facts")
struct AppFactsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }
    private func facts(used: Date?, added: Date?, background: AppFacts.Background? = nil) -> AppFacts {
        AppFacts(lastUsed: used, added: added, background: background, source: .direct, isIntelOnly: false)
    }

    @Test("No record of use isn't the same as unused")
    func missingDate() {
        #expect(!facts(used: nil, added: nil).isUnused(now: now))
        #expect(!facts(used: nil, added: days(3)).isUnused(now: now))
        #expect(facts(used: nil, added: days(400)).isUnused(now: now))
        #expect(!facts(used: days(2), added: days(400)).isUnused(now: now))
        #expect(facts(used: days(200), added: days(400)).isUnused(now: now))
    }

    @Test("Apps that work without being opened never count as unused")
    func background() {
        #expect(!facts(used: nil, added: days(900), background: .safariExtension).isUnused(now: now))
        #expect(!facts(used: days(900), added: days(900), background: .other).isUnused(now: now))
    }

    private func app(_ fx: Fixture, _ name: String, _ id: String) throws -> InstalledApp {
        let url = try fx.app(name, bundleID: id)
        return try #require(AppInventory.readApp(at: url, isSystem: false, readSignature: false))
    }

    @Test("An app's own settings show that it was used")
    func settingsAreEvidence() throws {
        let fx = try Fixture()
        let app = try app(fx, "Busy", "com.example.busy")
        let written = Date(timeIntervalSinceNow: -5 * 86_400)
        let prefs = try fx.file("Library/Preferences/com.example.busy.plist", size: 100)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: prefs.path)
        let lastUsed = try #require(AppFacts.read(app, home: fx.home).lastUsed)
        #expect(abs(lastUsed.timeIntervalSince(written)) < 2)
        #expect(AppFacts.read(app, home: fx.home, isRunning: true).lastUsed.map { Date().timeIntervalSince($0) < 60 } == true)
    }

    @Test("Containers are only looked at with Full Disk Access")
    func containers() throws {
        let fx = try Fixture()
        let app = try app(fx, "Boxed", "com.example.boxed")
        try fx.file("Library/Containers/com.example.boxed/Data/Library/Preferences/com.example.boxed.plist", size: 100)
        #expect(AppFacts.lastWritten(app, home: fx.home, hasFullDiskAccess: false) == nil)
        #expect(AppFacts.lastWritten(app, home: fx.home, hasFullDiskAccess: true) != nil)
    }

    @Test("Safari extensions, VPNs and login helpers are recognised")
    func backgroundKinds() throws {
        let fx = try Fixture()
        func extend(_ app: InstalledApp, _ point: String) throws {
            let info = app.url.appending(path: "Contents/PlugIns/Part.appex/Contents/Info.plist")
            try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": app.bundleIdentifier + ".part", "NSExtension": ["NSExtensionPointIdentifier": point]]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: info)
        }
        let blocker = try app(fx, "Blocker", "com.example.blocker"), vpn = try app(fx, "Tunnel", "com.example.tunnel")
        let widget = try app(fx, "Widget", "com.example.widget"), helper = try app(fx, "Helper", "com.example.helper"), plain = try app(fx, "Plain", "com.example.plain")
        try extend(blocker, "com.apple.Safari.content-blocker")
        try extend(vpn, "com.apple.networkextension.packet-tunnel")
        try extend(widget, "com.apple.widgetkit-extension")
        try fx.file("Contents/Library/LoginItems/Helper.app/x", size: 10, under: helper.url)
        #expect(AppFacts.background(of: blocker.url) == .safariExtension)
        #expect(AppFacts.background(of: vpn.url) == .other)
        #expect(AppFacts.background(of: helper.url) == .other)
        #expect(AppFacts.background(of: widget.url) == nil)
        #expect(AppFacts.background(of: plain.url) == nil)
    }
}

@Suite("Installers")
struct InstallersTests {
    private func scan(_ fx: Fixture, ignored: IgnoreList = IgnoreList()) async throws -> InstallersResult {
        try await InstallersScanner(environment: fx.environment(), policy: fx.policy(), ignored: ignored).scan()
    }

    @Test("Finds installers in three folders and one level down, and ticks none")
    func finds() async throws {
        let fx = try Fixture()
        let decoys = try fx.plantDecoys()
        let dmg = try fx.file("Downloads/Tool.dmg", size: 90_000)
        let pkg = try fx.file("Desktop/Driver.PKG", size: 50_000)
        let nested = try fx.file("Documents/Old/Xcode.xip", size: 70_000)
        let deep = try fx.file("Documents/Old/Older/Deep.dmg", size: 70_000)
        let photo = try fx.file("Downloads/photo.jpg", size: 70_000)
        let elsewhere = try fx.file("Movies/Other.dmg", size: 70_000)
        let packaged = try fx.file("Downloads/Thing.app/Contents/Inner.dmg", size: 70_000)
        let result = try await scan(fx)
        let found = Fixture.paths(result.items)
        #expect(found == Set([dmg, pkg, nested].map(\.path)))
        for url in decoys + [deep, photo, elsewhere, packaged] { #expect(!found.contains(url.path)) }
        #expect(result.items.allSatisfy { !$0.isSuggested && $0.isCleanable })
        #expect(result.items.map(\.bytes) == result.items.map(\.bytes).sorted(by: >))
        fx.expectOnlyAllowedOffered(result.items)
    }

    @Test("Links aren't followed and ignored files are left out")
    func linksAndIgnored() async throws {
        let fx = try Fixture()
        let outside = try fx.file("Real.dmg", size: 60_000, under: fx.outside)
        let downloads = try fx.directory("Downloads")
        try FileManager.default.createSymbolicLink(at: downloads.appending(path: "Link.dmg"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: downloads.appending(path: "Folder"), withDestinationURL: fx.outside)
        let kept = try fx.file("Downloads/Keep.dmg", size: 60_000)
        #expect(try await scan(fx, ignored: IgnoreList(paths: [kept.path])).items.isEmpty)
        #expect(try await scan(fx).items.map(\.url.path) == [kept.path])
    }
}
