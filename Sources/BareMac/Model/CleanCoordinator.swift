import BareMacCore
import Foundation
import Observation

/// The one path from "selected" to "in the Trash": measure the exact list, show it,
/// wait for the user to confirm, move, report. Shared by every module.
@MainActor @Observable
final class CleanCoordinator {
    /// Where the flow stands. The sheet is up in every stage except `idle`, and
    /// the stage checks in the methods below are what stop a late async result
    /// from acting on a flow the user has already left.
    enum Stage: Equatable {
        case idle
        case preparing(count: Int)
        case confirming
        case moving(done: Int, total: Int)
    }

    private(set) var stage: Stage = .idle
    private(set) var preview: CleanPreview?
    private(set) var origin: Module?
    /// The last finished clean, shown as a banner on its module until dismissed.
    private(set) var report: CleanReport?
    private(set) var reportModule: Module?
    var errorMessage: String?

    @ObservationIgnored private var onFinished: (@MainActor (CleanReport) -> Void)?

    /// True in every stage except `idle`, which is what presents the sheet.
    var isPresentingSheet: Bool { stage != .idle }

    /// Starts a clean for one module. Only one flow runs at a time, and an empty
    /// request starts nothing, so callers can hand over a selection as it stands.
    ///
    /// The engine measures the exact preview off this flow. The preview reaches
    /// `confirming` only if the flow is still preparing when it arrives. If the
    /// user cancelled in the meantime, it is discarded with the engine instead.
    func begin(_ request: CleanRequest, from module: Module, engine: FileEngine, onFinished: @escaping @MainActor (CleanReport) -> Void) {
        guard stage == .idle, !request.entries.isEmpty else { return }
        origin = module
        self.onFinished = onFinished
        stage = .preparing(count: request.entries.count)
        Task {
            let preview = await engine.preview(request)
            guard case .preparing = self.stage else {
                await engine.discard(preview.id)
                return
            }
            self.preview = preview
            self.stage = .confirming
        }
    }

    /// Moves exactly the confirmed preview. Nothing is remeasured here.
    ///
    /// Progress updates land only while this flow is still moving. On success
    /// the report stays for the module banner and `onFinished` fires once before
    /// it is cleared. On failure the error is surfaced instead, `onFinished`
    /// does not fire, and the flow still resets through `finish`.
    func confirm(engine: FileEngine) {
        guard stage == .confirming, let preview, !preview.lines.isEmpty else { return }
        stage = .moving(done: 0, total: preview.lines.count)
        let module = origin
        Task {
            do {
                let report = try await engine.execute(preview.id) { done, total in
                    Task { @MainActor in
                        if case .moving = self.stage { self.stage = .moving(done: done, total: total) }
                    }
                }
                self.report = report
                self.reportModule = module
                self.finish()
                self.onFinished?(report)
                self.onFinished = nil
            } catch {
                self.errorMessage = error.localizedDescription
                self.finish()
            }
        }
    }

    /// Backs out without moving anything. A measured preview is discarded with
    /// the engine so it cannot be executed later, and the callback is dropped.
    func cancel(engine: FileEngine) {
        if let preview {
            Task { await engine.discard(preview.id) }
        }
        onFinished = nil
        finish()
    }

    /// Clears the banner report. This lives apart from `finish`, which leaves
    /// the report in place so the module keeps showing it after the reset.
    func dismissReport() {
        report = nil
        reportModule = nil
    }

    /// Resets the flow to `idle` and drops the preview and the origin module.
    /// The report is deliberately untouched here, see `dismissReport`.
    private func finish() {
        preview = nil
        origin = nil
        stage = .idle
    }
}
