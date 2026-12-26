import Foundation

/// Runs one maintenance task's fixed command. This file and `AdminRunner.swift` are
/// the only places besides the launchctl wrapper allowed to start other programs, and
/// a source test keeps it that way.
public enum CommandRunner {
    public struct Output: Sendable {
        public let exitCode: Int32
        public let text: String
    }

    /// Runs `executable` with `arguments`, waits up to `timeout`, and returns what it printed.
    @concurrent public static func run(_ executable: String, _ arguments: [String], timeout: Duration = .seconds(600)) async throws -> Output {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()

        let deadline = ContinuousClock.now + timeout
        while process.isRunning {
            if Task.isCancelled || ContinuousClock.now > deadline {
                process.terminate()
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        process.waitUntilExit()
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        let text = String(decoding: data, as: UTF8.self)
        return Output(exitCode: process.terminationStatus, text: Self.tail(text))
    }

    /// The last 20 lines, so a chatty command doesn't fill the log.
    static func tail(_ text: String, lines: Int = 20) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs a task, as administrator when it needs it.
    @concurrent public static func perform(_ task: MaintenanceTask) async -> MaintenanceRun {
        do {
            let output: Output
            if task.needsAdmin {
                output = try await AdminRunner.run(task)
            } else {
                output = try await run(task.executable, task.arguments)
            }
            return MaintenanceRun(task: task.id, date: Date(), succeeded: output.exitCode == 0, exitCode: output.exitCode, output: output.text)
        } catch {
            return MaintenanceRun(task: task.id, date: Date(), succeeded: false, exitCode: -1, output: error.localizedDescription)
        }
    }
}
