import Foundation

/// Runs an Advanced maintenance task as administrator through macOS's own password
/// prompt (`osascript`, "do shell script … with administrator privileges").
///
/// - Only the fixed commands in `MaintenanceTask.all` can run here.
/// - macOS asks for the password every time; BareMac never sees or stores it.
/// - Nothing is installed: no helper tool, no daemon, nothing left running.
public enum AdminRunner {
    public enum Failure: Error, LocalizedError {
        case notAllowed
        case cancelled

        public var errorDescription: String? {
            switch self {
            case .notAllowed: "BareMac only runs its own built-in tasks as administrator."
            case .cancelled: "You cancelled the password prompt, so nothing ran."
            }
        }
    }

    @concurrent static func run(_ task: MaintenanceTask) async throws -> CommandRunner.Output {
        guard let known = MaintenanceTask.all().first(where: { $0.id == task.id }),
              known.executable == task.executable, known.arguments == task.arguments, known.needsAdmin
        else { throw Failure.notAllowed }
        let script = "do shell script \(appleScriptString(shellCommand(known))) with administrator privileges"
        let output = try await CommandRunner.run("/usr/bin/osascript", ["-e", script])
        // osascript reports a cancelled prompt as error -128.
        if output.exitCode != 0, output.text.contains("-128") { throw Failure.cancelled }
        return output
    }

    /// The task as one shell line, every argument single-quoted.
    static func shellCommand(_ task: MaintenanceTask) -> String {
        ([task.executable] + task.arguments).map(shellQuote).joined(separator: " ")
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
