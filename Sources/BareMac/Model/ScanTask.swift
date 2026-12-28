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

    /// Where the scan stands right now, from idle through running to a finished or failed end.
    private(set) var status: Status = .idle
    /// The latest progress update from the running scan, cleared when the scan ends.
    private(set) var progress: ScanProgress?
    /// The last finished result. It survives a rescan on purpose, so screens keep showing the previous result until the new one lands.
    private(set) var value: Value?
    /// A plain words description of the last failure, cleared when a new scan starts.
    private(set) var errorMessage: String?
    /// When the last scan finished, cleared by a reset.
    private(set) var finishedAt: Date?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// True while a scan is running.
    var isRunning: Bool { status == .running }
    /// True once any scan has produced a result worth showing.
    var hasValue: Bool { value != nil }

    /// Starts a scan, cancelling the previous one. Updates and the final result only land while this run is still the latest generation, so a slow older scan can never overwrite a newer one.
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

    /// Accepts a progress update only from the latest generation and only while that scan is still running.
    private func receive(_ update: ScanProgress, generation expected: Int) {
        guard generation == expected, status == .running else { return }
        progress = update
    }

    /// Cancels the running scan, if any. The published state settles when the cancelled work unwinds.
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
    let ignored: IgnoreList
}
