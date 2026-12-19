import BareMacCore
import Charts
import SwiftUI

/// Honest memory: how hard macOS is working, where memory goes, and which apps use it.
/// No "free up RAM" button: free memory isn't wasted, and macOS manages it better
/// than any app can. Quitting an app you don't need is what really helps.
struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var forceQuitTarget: SystemMonitor.AppRow?

    var body: some View {
        let monitor = model.monitor
        ModuleScaffold(
            module: .memory,
            state: monitor.memory == nil ? .scanning(ScanProgress(phase: "Reading memory")) : .content,
            headline: monitor.memory.map { memory in
                Headline(text: Self.pressureTitle(memory.pressure),
                         caption: "\(Format.bytes(memory.used)) of \(Format.bytes(memory.total)) in use · \(Format.bytes(memory.swapUsed)) swapped to disk")
            },
            copy: ModuleCopy(readyTitle: "Reading memory", readyMessage: "", emptyTitle: "", emptyMessage: "")
        ) {
            if let memory = monitor.memory {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .top, spacing: 18) {
                            PressureGauge(memory: memory)
                            BreakdownCard(memory: memory)
                        }
                        HistoryChart(points: monitor.history)
                        AppsCard(apps: Array(monitor.apps.prefix(12)), forceQuitTarget: $forceQuitTarget)
                        Text("Free memory isn't wasted memory: macOS fills it with files you may open again and gives it back the moment an app needs it. What slows a Mac down is high memory pressure and heavy swapping. If the gauge turns yellow or red, quitting an app you aren't using is what helps.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(28)
                }
            }
        }
        .onAppear { model.monitor.attach() }
        .onDisappear { model.monitor.detach() }
        .confirmationDialog(
            "Force quit \(forceQuitTarget?.name ?? "this app")?",
            isPresented: Binding(get: { forceQuitTarget != nil }, set: { if !$0 { forceQuitTarget = nil } }),
            presenting: forceQuitTarget
        ) { row in
            Button("Force Quit", role: .destructive) { model.monitor.forceQuit(row) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Any unsaved work in it will be lost. Try Quit first if the app still responds.")
        }
    }

    static func pressureTitle(_ pressure: MemoryStats.Pressure) -> String {
        switch pressure {
        case .normal: "Memory is fine"
        case .warning: "Memory is tight"
        case .critical: "Memory is very tight"
        }
    }

    static func pressureColor(_ pressure: MemoryStats.Pressure) -> Color {
        switch pressure {
        case .normal: .green
        case .warning: .yellow
        case .critical: .red
        }
    }
}

private struct PressureGauge: View {
    let memory: MemoryStats

    var body: some View {
        VStack(spacing: 12) {
            Gauge(value: memory.usedFraction) {
                Text("Used")
            } currentValueLabel: {
                Text(memory.usedFraction, format: .percent.precision(.fractionLength(0)))
                    .font(.system(.title2, design: .rounded).weight(.semibold))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(MemoryView.pressureColor(memory.pressure))
            .scaleEffect(1.6)
            .frame(width: 120, height: 110)
            Label(memory.pressure.rawValue.capitalized + " pressure", systemImage: "circle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(MemoryView.pressureColor(memory.pressure))
                .labelStyle(.titleAndIcon)
        }
        .padding(22)
        .frame(width: 220)
        .card(22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory \(memory.pressure.rawValue) pressure, \(Int(memory.usedFraction * 100)) percent used")
    }
}

private struct BreakdownCard: View {
    let memory: MemoryStats

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where memory goes").font(.headline)
            row("App memory", memory.app, "Used by open apps and their helpers.", .blue)
            row("Wired", memory.wired, "Kept by macOS itself; can't be moved.", .orange)
            row("Compressed", memory.compressed, "Squeezed to make room without using the disk.", .purple)
            row("Cached files", memory.cached, "Files kept ready; given back instantly when needed.", .teal)
            row("Free", memory.free, "Not used at all right now.", .gray)
            Divider()
            row("Swap on disk", memory.swapUsed, "Memory written to the SSD. Lots of it means the Mac needs more room.", .red)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(22)
    }

    private func row(_ title: String, _ bytes: Int64, _ help: String, _ tint: Color) -> some View {
        HStack {
            Circle().fill(tint.gradient).frame(width: 9, height: 9)
            Text(title)
            Spacer()
            Text(Format.bytes(bytes)).monospacedDigit().foregroundStyle(.secondary)
        }
        .help(help)
        .accessibilityElement(children: .combine)
    }
}

private struct HistoryChart: View {
    let points: [SystemMonitor.Point]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Last ten minutes").font(.headline)
            Chart {
                ForEach(points) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Memory", point.memoryUsed), series: .value("Series", "Memory"))
                        .foregroundStyle(.blue)
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", point.date), y: .value("Processor", point.cpu), series: .value("Series", "Processor"))
                        .foregroundStyle(.pink)
                        .interpolationMethod(.monotone)
                }
            }
            .chartYScale(domain: 0...1)
            .chartXScale(domain: (points.last?.date ?? .now).addingTimeInterval(-600)...(points.last?.date ?? .now))
            .chartYAxis { AxisMarks(format: .percent, values: [0, 0.5, 1]) }
            .chartForegroundStyleScale(["Memory": Color.blue, "Processor": Color.pink])
            .frame(height: 140)
        }
        .padding(22)
        .card(22)
    }
}

private struct AppsCard: View {
    @Environment(AppModel.self) private var model
    let apps: [SystemMonitor.AppRow]
    @Binding var forceQuitTarget: SystemMonitor.AppRow?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Using the most memory").font(.headline)
            ForEach(apps) { row in
                HStack(spacing: 10) {
                    if let url = row.bundleURL {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "terminal").frame(width: 22, height: 22).foregroundStyle(.secondary)
                    }
                    Text(row.name).lineLimit(1)
                    Spacer()
                    Text(row.cpu, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 54, alignment: .trailing)
                        .help("Processor use over the last few seconds (100% is one core).")
                    Text(Format.bytes(row.memory)).monospacedDigit().frame(width: 86, alignment: .trailing)
                    if model.monitor.runningApplication(for: row) != nil {
                        Menu {
                            Button("Quit") { model.monitor.quit(row) }
                            Button("Force Quit…") { forceQuitTarget = row }
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Quit \(row.name)")
                    } else {
                        Color.clear.frame(width: 18)
                    }
                }
                .padding(.vertical, 3)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(22)
        .card(22)
    }
}
