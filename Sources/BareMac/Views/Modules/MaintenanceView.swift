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

    /// Runs tasks one after another, for Smart Scan. Only tasks that need no
    /// password are passed here.
    func performAll(_ tasks: [MaintenanceTask], log: MaintenanceLog) {
        guard running == nil, !tasks.isEmpty else { return }
        Task {
            for task in tasks {
                running = task.id
                let run = await CommandRunner.perform(task)
                try? log.append(run)
                lastRuns[task.id] = run
            }
            running = nil
        }
    }

    func perform(_ task: MaintenanceTask, log: MaintenanceLog) {
        guard running == nil else { return }
        running = task.id
        Task {
            let run = await CommandRunner.perform(task)
            try? log.append(run)
            lastRuns[task.id] = run
            running = nil
        }
    }
}

struct MaintenanceView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirmAdvanced = false

    var body: some View {
        let store = model.maintenance
        let tasks = MaintenanceTask.all()
        ModuleScaffold(
            module: .maintenance,
            state: .content,
            headline: Headline(text: advancedMode ? "\(tasks.count) tasks" : "\(tasks.filter { !$0.isAdvanced }.count) of \(tasks.count) tasks ready", caption: "Each one asks before it runs, and is recorded here with its result."),
            copy: ModuleCopy(readyTitle: "", readyMessage: "", emptyTitle: "", emptyMessage: "")
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !advancedMode {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("More tasks in Advanced mode").font(.headline)
                                Text("Flush DNS, rebuild Spotlight, thin Time Machine snapshots and more need your password or remove files for good, so they wait for Advanced mode.")
                                    .font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Turn On…") { confirmAdvanced = true }
                        }
                        .padding(18)
                        .card(18, tint: .orange)
                    }
                    ForEach(tasks) { task in
                        TaskCard(task: task, enabled: advancedMode || !task.isAdvanced, lastRun: store.lastRuns[task.id],
                                 isRunning: store.running == task.id, isBusy: store.running != nil) {
                            store.pending = task
                        }
                    }
                }
                .padding(28)
            }
        }
        .onAppear { store.reload(log: model.maintenanceLog) }
        .confirmationDialog("Turn on Advanced mode?", isPresented: $confirmAdvanced) {
            Button("Turn On Advanced Mode") { advancedMode = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(AdvancedMode.explanation + " You can turn it off again in Settings.")
        }
        .confirmationDialog(
            store.pending.map { "Run “\($0.title)”?" } ?? "",
            isPresented: Binding(get: { store.pending != nil }, set: { if !$0 { store.pending = nil } }),
            presenting: store.pending
        ) { task in
            Button(task.needsAdmin ? "Run as Administrator" : "Run") { store.perform(task, log: model.maintenanceLog) }
            Button("Cancel", role: .cancel) {}
        } message: { task in
            Text([task.caution, "BareMac will run:\n\(task.commandLine)", task.needsAdmin ? "macOS will ask for your password for this one run." : nil]
                .compactMap { $0 }.joined(separator: "\n\n"))
        }
    }
}

private struct TaskCard: View {
    let task: MaintenanceTask
    let enabled: Bool
    let lastRun: MaintenanceRun?
    let isRunning: Bool
    let isBusy: Bool
    let onRun: () -> Void
    @State private var showsOutput = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: task.symbol)
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .card(10, tint: .blue)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(task.title).font(.headline)
                        if task.needsAdmin { Tag(text: "Password", tint: .orange) }
                        if task.isAdvanced { Tag(text: "Advanced", tint: .purple) }
                    }
                    Text(task.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text("When it helps: \(task.whenToRun)").font(.caption).foregroundStyle(.secondary)
                    Text(task.commandLine).font(.caption.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
                        .lineLimit(1).truncationMode(.middle)
                        .help(task.commandLine)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 6) {
                    if isRunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Run…", action: onRun).disabled(!enabled || isBusy)
                    }
                    if let lastRun {
                        Button {
                            showsOutput.toggle()
                        } label: {
                            Label(Format.relative(lastRun.date), systemImage: lastRun.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(lastRun.succeeded ? .green : .orange)
                        }
                        .buttonStyle(.plain)
                        .help(lastRun.succeeded ? "Finished. Click to see what it printed." : "Didn't finish (code \(lastRun.exitCode)). Click for details.")
                    }
                }
            }
            if showsOutput, let lastRun {
                Text(lastRun.output.isEmpty ? "The command printed nothing." : lastRun.output)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(18)
        .card(18)
        .opacity(enabled ? 1 : 0.8)
    }
}
