import Foundation
import Testing
@testable import BareMacCore

/// Links.swift holds the only four web addresses in the app, and its whole job is
/// to never crash and never misdirect. These tests read the shipped source the
/// same way SafetyContractTests does, pull the four addresses out of it, and pin
/// what they must stay: valid https URLs on github.com, each pointing where its
/// name says, and no two alike. If a future edit breaks one of the strings, this
/// suite fails before the app can.
@Suite("Links: the only web addresses in the app")
struct LinksTests {
    /// The address strings shipped in Links.swift, in declaration order.
    static let addresses: [String] = {
        let testsFolder = URL(filePath: #filePath).deletingLastPathComponent()
        let root = testsFolder.deletingLastPathComponent().deletingLastPathComponent()
        let linksFile = root.appending(path: "Sources/BareMac/Support/Links.swift")
        let text = (try? String(contentsOf: linksFile, encoding: .utf8)) ?? ""
        return text.split(separator: "\"").map(String.init).filter { $0.hasPrefix("https://") }
    }()

    @Test func allFourAddressesArePresent() {
        #expect(Self.addresses.count == 4)
    }

    @Test func everyAddressIsAValidHttpsURLOnGitHub() {
        for address in Self.addresses {
            let url = URL(string: address)
            #expect(url != nil, "\(address)")
            #expect(url?.scheme == "https", "\(address)")
            #expect(url?.host == "github.com", "\(address)")
        }
    }

    @Test func eachAddressPointsWhereItsNameSays() {
        #expect(Self.addresses.map { URL(string: $0)?.path ?? "" } == [
            "/iamirrf/BareMac",
            "/iamirrf/BareMac/blob/main/docs/safety.md",
            "/iamirrf/BareMac/releases",
            "/iamirrf/BareMac/issues",
        ])
    }

    @Test func noTwoAddressesAreAlike() {
        #expect(Set(Self.addresses).count == Self.addresses.count)
    }
}
