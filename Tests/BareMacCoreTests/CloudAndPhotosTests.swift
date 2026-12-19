import Foundation
import Testing
@testable import BareMacCore

@Suite("iCloud downloads and similar photos")
struct CloudAndPhotosTests {
    @Test("Without iCloud Drive the module says so instead of failing")
    func noICloud() async throws {
        let fx = try Fixture()
        let result = try await CloudScanner(environment: fx.environment()).scan()
        #expect(!result.isAvailable)
        #expect(result.files.isEmpty)
    }

    @Test("Plain files in an iCloud-shaped folder aren't treated as iCloud downloads")
    func plainFolder() async throws {
        let fx = try Fixture()
        try fx.file("Library/Mobile Documents/com~apple~CloudDocs/big.bin", size: 3_000_000)
        let result = try await CloudScanner(environment: fx.environment()).scan()
        #expect(result.isAvailable)
        #expect(result.files.isEmpty)
    }

    @Test("No photos means no groups")
    func noPhotos() async throws {
        let fx = try Fixture()
        try fx.file("Pictures/notes.txt", size: 50_000)
        let result = try await SimilarImagesScanner(environment: fx.environment(), policy: fx.policy()).scan()
        #expect(result.groups.isEmpty)
        #expect(result.imagesCompared == 0)
    }
}
