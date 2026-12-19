import Foundation
import Security

/// Who signed a program, read with Apple's Security framework. Local only: BareMac
/// checks the signature on disk and never contacts Apple.
public struct CodeSignature: Sendable, Hashable {
    public enum Signer: String, Sendable, Hashable {
        /// Part of macOS or an Apple app.
        case apple
        /// From the Mac App Store.
        case appStore
        /// A developer registered with Apple (Developer ID).
        case developerID
        /// Signed by its maker without an Apple certificate ("ad hoc").
        case adHoc
        /// Signed with a certificate Apple doesn't vouch for.
        case other
        /// Not signed at all.
        case unsigned
        /// Signed, but the files changed since, so the signature no longer matches.
        case broken
    }

    public let signer: Signer
    public let teamIdentifier: String?
    /// Apple checked it for malware before it was published (notarization).
    public let isNotarized: Bool

    public var plainDescription: String {
        switch signer {
        case .apple: "Signed by Apple"
        case .appStore: "From the Mac App Store"
        case .developerID: isNotarized ? "Signed by a registered developer and checked by Apple" : "Signed by a registered developer, but not checked by Apple"
        case .adHoc: "Signed only by its maker, not by a registered developer"
        case .other: "Signed with a certificate Apple doesn't vouch for"
        case .unsigned: "Not signed"
        case .broken: "Its signature no longer matches its files"
        }
    }

    /// `true` when nothing about the signature is unusual.
    public var isTrusted: Bool {
        switch signer {
        case .apple, .appStore: true
        case .developerID: isNotarized
        default: false
        }
    }

    public static func inspect(_ url: URL) -> CodeSignature {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else {
            return CodeSignature(signer: .unsigned, teamIdentifier: nil, isNotarized: false)
        }
        var information: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        let info = information as? [String: Any] ?? [:]
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0

        guard info[kSecCodeInfoIdentifier as String] != nil else {
            return CodeSignature(signer: .unsigned, teamIdentifier: nil, isNotarized: false)
        }
        let validity = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), nil)
        if validity != errSecSuccess {
            if validity == errSecCSUnsigned { return CodeSignature(signer: .unsigned, teamIdentifier: nil, isNotarized: false) }
            return CodeSignature(signer: .broken, teamIdentifier: team, isNotarized: false)
        }
        if flags & SecCodeSignatureFlags.adhoc.rawValue != 0 {
            return CodeSignature(signer: .adHoc, teamIdentifier: nil, isNotarized: false)
        }
        let notarized = satisfies(code, "notarized")
        if satisfies(code, "anchor apple") {
            return CodeSignature(signer: .apple, teamIdentifier: team, isNotarized: true)
        }
        if satisfies(code, "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.9]") {
            return CodeSignature(signer: .appStore, teamIdentifier: team, isNotarized: true)
        }
        if satisfies(code, "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]") {
            return CodeSignature(signer: .developerID, teamIdentifier: team, isNotarized: notarized)
        }
        return CodeSignature(signer: .other, teamIdentifier: team, isNotarized: notarized)
    }

    private static func satisfies(_ code: SecStaticCode, _ requirementText: String) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(requirementText as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), requirement) == errSecSuccess
    }
}
