import BareMacCore
import SwiftUI

@MainActor @Observable
final class MaintenanceStore {
    private(set) var lastRuns: [MaintenanceTask.ID: MaintenanceRun] = [:]
    private(set) var running: MaintenanceTask.ID?
    var pending: MaintenanceTask?

    func reload(log: MaintenanceLog) {
        lastRuns = log.lastRuns()
    }

    func perform(_ task: MaintenanceTask, log: MaintenanceLog) {
        guard running == nil else { return }
        #if DEBUG
        // A demo home redirects files, not commands: these would act on the real Mac.
        if DebugModes.demoHome != nil { return }
        #endif
        running = task.id
        Task {
            let run = await CommandRunner.perform(task)
            try? log.append(run)
            lastRuns[task.id] = run
            running = nil
        }
    }

    /// Runs several quick fixes one after another and counts the ones that worked.
    func performAll(_ tasks: [MaintenanceTask], log: MaintenanceLog) async -> Int {
        #if DEBUG
        if DebugModes.demoHome != nil {
            try? await Task.sleep(for: .seconds(1.5))
            return tasks.count
        }
        #endif
        var done = 0
        for task in tasks where running == nil {
            running = task.id
            let run = await CommandRunner.perform(task)
            try? log.append(run)
            lastRuns[task.id] = run
            running = nil
            if run.succeeded { done += 1 }
        }
        return done
    }
}

struct MaintenanceView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirmAdvanced = false

    var body: some View {
        @Bindable var store = model.maintenance
        let tasks = MaintenanceTask.all().filter { advancedMode || !$0.isAdvanced }
        ModuleScaffold(
            module: .maintenance,
            state: .content,
            headline: Headline(text: "\(tasks.count)", caption: tasks.count == 1 ? "quick fix" : "quick fixes"),
            copy: ModuleCopy(readyTitle: "", readyMessage: "", emptyTitle: "", emptyMessage: "")
        ) {
            if !advancedMode {
                Button("More…") { confirmAdvanced = true }.clearButton().help("Tasks that need your password or remove files for good")
            }
        } content: {
            VStack(spacing: 0) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(tasks) { task in
                        TaskTile(task: task, lastRun: store.lastRuns[task.id], isRunning: store.running == task.id, isBusy: store.running != nil) { store.pending = task }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .onAppear { store.reload(log: model.maintenanceLog) }
        .confirmationDialog("Show tasks that need more care?", isPresented: $confirmAdvanced) {
            Button("Turn On Advanced Mode") { advancedMode = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(AdvancedMode.explanation + " You can turn it off again in Settings.")
        }
        .taskConfirmation($store.pending)
    }
}

private struct TaskTile: View {
    let task: MaintenanceTask
    let lastRun: MaintenanceRun?
    let isRunning: Bool
    let isBusy: Bool
    let onRun: () -> Void
    @State private var showsDetails = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: task.symbol).font(.system(size: 17, weight: .light)).foregroundStyle(Neutral.sand).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let lastRun {
                    Text(lastRun.succeeded ? Format.relative(lastRun.date) : "Didn't finish").font(.system(size: 11))
                        .foregroundStyle(lastRun.succeeded ? AnyShapeStyle(.secondary) : AnyShapeStyle(Neutral.ochre))
                }
            }
            Spacer(minLength: 6)
            Button { showsDetails = true } label: { Image(systemName: "info.circle") }
                .buttonStyle(QuietStyle()).foregroundStyle(.secondary)
                .accessibilityLabel("About \(task.title)")
                .popover(isPresented: $showsDetails) { details }
            if isRunning {
                ProgressView().controlSize(.small).frame(width: 52)
            } else {
                Button("Run", action: onRun).clearButton().disabled(isBusy).accessibilityLabel("Run \(task.title)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .card(14)
        .help(task.summary)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(task.summary)
            Text("Helps when: \(task.whenToRun)").foregroundStyle(.secondary)
            Text(task.commandLine).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if let lastRun, !lastRun.output.isEmpty {
                Divider()
                Text(lastRun.output).font(.caption.monospaced()).lineLimit(12).textSelection(.enabled)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 320, alignment: .leading)
    }
}
