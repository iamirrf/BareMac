import BareMacCore
import Foundation
import Observation

/// Runs one scan off the main thread and publishes its real progress.
///
/// Starting a new scan cancels the previous one. The last finished result stays
/// available while a rescan runs, so screens never flash empty.
@MainActor @Observable
final class ScanTask<Value: Sendable> {
    enum Status: Equatable {
        case idle, running, finished, failed
    }

    /// Where the scan stands. Screens read this to decide between a spinner,
    /// the result, and the error state.
    private(set) var status: Status = .idle
    /// The latest progress update from the running scan, cleared when it ends.
    private(set) var progress: ScanProgress?
    /// The last finished result. Kept across a rescan so screens stay populated.
    private(set) var value: Value?
    /// The failure text for the most recent scan, cleared when a new one starts.
    private(set) var errorMessage: String?
    /// When the last scan finished, so screens can show how fresh the result is.
    private(set) var finishedAt: Date?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// True while a scan is in flight.
    var isRunning: Bool { status == .running }
    /// True once any scan has produced a result worth showing.
    var hasValue: Bool { value != nil }

    /// Starts a scan, cancelling the one before it. Progress updates and the
    /// result only land while this run is still the latest generation, so a
    /// cancelled scan can never overwrite a newer one.
    func run(
        _ work: @escaping @Sendable (@escaping ProgressHandler) async throws -> Value,
        onFinish: (@MainActor (Value) -> Void)? = nil
    ) {
        task?.cancel()
        generation += 1
        let current = generation
        status = .running
        progress = ScanProgress(phase: "Starting")
        errorMessage = nil

        let handler: ProgressHandler = { [weak self] update in
            let owner = self
            Task { @MainActor in owner?.receive(update, generation: current) }
        }

        task = Task { [weak self] in
            do {
                let result = try await work(handler)
                guard let self, self.generation == current else { return }
                self.value = result
                self.finishedAt = Date()
                self.progress = nil
                self.status = .finished
                onFinish?(result)
            } catch {
                guard let self, self.generation == current else { return }
                self.progress = nil
                if error is CancellationError || (error as? ScanError) == .cancelled {
                    self.status = self.value == nil ? .idle : .finished
                } else {
                    self.errorMessage = error.localizedDescription
                    self.status = .failed
                }
            }
        }
    }

    /// Takes one progress update, ignoring updates from an older generation
    /// or arriving after the scan has already ended.
    private func receive(_ update: ScanProgress, generation expected: Int) {
        guard generation == expected, status == .running else { return }
        progress = update
    }

    /// Cancels the running scan. The status settles when the work notices.
    func cancel() {
        task?.cancel()
    }

    /// Forgets the result (for example after the scanned folder changes).
    func reset() {
        task?.cancel()
        generation += 1
        value = nil
        progress = nil
        finishedAt = nil
        errorMessage = nil
        status = .idle
    }
}

/// Everything a scan needs, captured on the main actor and handed to a background task.
struct ScanContext: Sendable {
    let environment: ScanEnvironment
    let policy: SafetyPolicy
    let inventory: AppInventory?
    let runningApps: Set<String>
    let hasFullDiskAccess: Bool
    let log: ActionLog
}
