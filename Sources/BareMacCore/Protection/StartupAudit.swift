import Foundation

/// A program that starts on its own, checked for the signs malware and adware leave.
/// This is a second look at what runs in the background: macOS's own XProtect keeps
/// scanning for known malware, and BareMac doesn't replace it.
public struct StartupFinding: Sendable, Hashable, Identifiable {
    public enum Level: Int, Sendable, Comparable, Hashable {
        case fine = 0, note = 1, worth = 2, suspicious = 3
        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum Origin: String, Sendable, Hashable {
        case yourAgent, systemAgent, systemDaemon

        public var plainName: String {
            switch self {
            case .yourAgent: "Starts when you log in (yours)"
            case .systemAgent: "Starts when anyone logs in"
            case .systemDaemon: "Runs in the background for the whole Mac"
            }
        }
    }

    public var id: String { plistURL.path }
    public let label: String
    public let plistURL: URL
    public let origin: Origin
    public let programPath: String?
    public let signature: CodeSignature?
    /// Every reason this item stands out, in plain words. Empty means nothing unusual.
    public let reasons: [String]
    public let level: Level
}

public struct StartupAuditResult: Sendable {
    public let findings: [StartupFinding]
    public var flagged: [StartupFinding] { findings.filter { $0.level >= .worth } }
}

public struct StartupAuditor: Sendable {
    public let environment: ScanEnvironment

    public init(environment: ScanEnvironment) {
        self.environment = environment
    }

    @concurrent public func audit(progress: ProgressHandler? = nil) async throws -> StartupAuditResult {
        let folders: [(URL, StartupFinding.Origin)] = [
            (environment.paths.launchAgents, .yourAgent),
            (environment.systemLaunchAgentsDirectory, .systemAgent),
            (environment.systemLaunchDaemonsDirectory, .systemDaemon),
        ]
        var findings: [StartupFinding] = []
        var visited = 0
        for (folder, origin) in folders {
            for plist in DirectoryListing.of(folder).urls where plist.pathExtension.lowercased() == "plist" {
                try checkCancellation()
                visited += 1
                progress?(ScanProgress(phase: "Checking background items", currentPath: plist.lastPathComponent, itemsVisited: visited))
                findings.append(Self.inspect(plist, origin: origin, home: environment.home))
            }
        }
        findings.sort { ($0.level, $1.label) > ($1.level, $0.label) }
        return StartupAuditResult(findings: findings)
    }

    static let interpreters: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "tcsh", "python", "python3", "perl", "ruby", "osascript", "node", "php"]
    static let downloaders: Set<String> = ["curl", "wget", "nc", "ncat"]

    static func inspect(_ plistURL: URL, origin: StartupFinding.Origin, home: URL) -> StartupFinding {
        let plist = NSDictionary(contentsOf: plistURL) as? [String: Any] ?? [:]
        let label = plist["Label"] as? String ?? plistURL.deletingPathExtension().lastPathComponent
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = (plist["Program"] as? String) ?? arguments.first
        var reasons: [String] = []
        var level = StartupFinding.Level.fine
        func raise(_ to: StartupFinding.Level, _ reason: String) {
            reasons.append(reason)
            level = max(level, to)
        }

        if plist.isEmpty { raise(.worth, "Its settings file can't be read.") }

        var signature: CodeSignature?
        if let program {
            let executable = (program as NSString).lastPathComponent
            let lowered = program.lowercased()
            if fileStatus(program) == nil {
                raise(.note, "The program it starts is gone, so it does nothing.")
            } else {
                let url = URL(filePath: program)
                let bundle = Self.enclosingBundle(of: program).map { URL(filePath: $0) } ?? url
                let signed = CodeSignature.inspect(bundle)
                signature = signed
                switch signed.signer {
                case .unsigned: raise(.suspicious, "The program isn't signed by anyone.")
                case .broken: raise(.suspicious, "The program's signature no longer matches its files.")
                case .adHoc: raise(.worth, "The program is signed only by its maker, not by a developer registered with Apple.")
                case .other: raise(.worth, "The program is signed with a certificate Apple doesn't vouch for.")
                case .developerID where !signed.isNotarized: raise(.note, "Apple didn't check this program for malware (not notarized).")
                default: break
                }
            }
            if lowered.hasPrefix("/tmp/") || lowered.hasPrefix("/private/tmp/") || lowered.hasPrefix("/private/var/tmp/") || lowered.hasPrefix("/users/shared/") {
                raise(.suspicious, "It runs from a shared or temporary folder, where real apps don't keep programs.")
            }
            if program.split(separator: "/").dropLast().contains(where: { $0.hasPrefix(".") }) {
                raise(.suspicious, "It runs from a hidden folder.")
            }
            if PathTools.isInsideOrEqual(program, home.appending(path: "Downloads").path) {
                raise(.suspicious, "It runs from your Downloads folder.")
            }
            if interpreters.contains(executable.lowercased()), arguments.count > 1 {
                raise(.worth, "It runs a script through \(executable) rather than an app.")
            }
            if arguments.contains(where: { downloaders.contains(($0 as NSString).lastPathComponent.lowercased()) }) || arguments.joined(separator: " ").contains("curl ") {
                raise(.suspicious, "It downloads something every time it runs.")
            }
        } else {
            raise(.worth, "It doesn't say which program it starts.")
        }
        if let environment = plist["EnvironmentVariables"] as? [String: Any], environment.keys.contains(where: { $0.hasPrefix("DYLD_") }) {
            raise(.suspicious, "It injects code into other programs (DYLD environment variables).")
        }
        if label.lowercased().hasPrefix("com.apple."), let program, !program.hasPrefix("/System/"), !program.hasPrefix("/usr/"), !program.hasPrefix("/Library/Apple/") {
            raise(.suspicious, "It's named like a part of macOS but runs a program from somewhere else.")
        }
        return StartupFinding(label: label, plistURL: plistURL, origin: origin, programPath: program, signature: signature, reasons: reasons, level: level)
    }

    /// `/Applications/X.app/Contents/MacOS/x` → `/Applications/X.app`
    static func enclosingBundle(of path: String) -> String? {
        guard let range = path.range(of: ".app/Contents/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }
}
