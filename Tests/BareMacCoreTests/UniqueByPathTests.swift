import Foundation
import Testing
@testable import BareMacCore

@Suite("Counting each file once")
struct UniqueByPathTests {
    private func item(_ path: String, _ bytes: Int64) -> FoundItem {
        FoundItem(url: URL(filePath: path), category: .userCache, name: (path as NSString).lastPathComponent,
                  explanation: "", measurement: Measurement(allocatedBytes: bytes))
    }

    @Test func exactDuplicatesCountOnce() {
        let list = [item("/u/Library/Caches/Slack", 100), item("/u/Library/Caches/Slack", 100)]
        #expect(list.uniqueByPath().totalBytes == 100)
    }

    @Test func itemsInsideAListedFolderAreDropped() {
        let list = [item("/u/Library/Caches/com.app/Data", 30), item("/u/Library/Caches/com.app", 90), item("/u/Library/Logs/x", 5)]
        let unique = list.uniqueByPath()
        #expect(unique.map(\.url.path) == ["/u/Library/Caches/com.app", "/u/Library/Logs/x"])
        #expect(unique.totalBytes == 95)
    }

    @Test func similarNamesAreNotNested() {
        let list = [item("/u/a/b", 1), item("/u/a/b c", 2), item("/u/a/b c/d", 3)]
        #expect(list.uniqueByPath().map(\.url.path) == ["/u/a/b", "/u/a/b c"])
    }

    @Test func firstPlaceWins() {
        let list = [item("/u/z", 1), item("/u/a", 2), item("/u/z", 1)]
        #expect(list.uniqueByPath().map(\.url.path) == ["/u/z", "/u/a"])
    }
}

@Suite("Which duplicate to keep")
struct KeeperTests {
    @Test func copiesAreRecognised() {
        for name in ["Report copy.pdf", "Report copy 2.pdf", "Report (1).pdf", "Report(2).pdf"] {
            #expect(DuplicatesScanner.looksLikeACopy("/u/Documents/" + name), "\(name)")
        }
        for name in ["Report.pdf", "Report final.pdf", "Copywriting.pdf", "IMG_1234.jpg", "Chapter 2.pdf", "invoice-2024.pdf"] {
            #expect(!DuplicatesScanner.looksLikeACopy("/u/Documents/" + name), "\(name)")
        }
    }
}
