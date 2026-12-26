import BareMacCore
import Charts
import SwiftUI

/// Honest memory: how hard macOS is working, and which apps use it. No "free up RAM"
/// button: free memory isn't wasted, and quitting an app you don't need is what helps.
struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var forceQuitTarget: SystemMonitor.AppRow?

    var body: some View {
        let monitor = model.monitor
        ModuleScaffold(
            module: .memory,
            state: monitor.memory == nil ? .scanning(ScanProgress(phase: "Reading memory")) : .content,
            headline: monitor.memory.map { Headline(text: Self.pressureTitle($0.pressure), caption: "") },
            copy: ModuleCopy(readyTitle: "", readyMessage: "", emptyTitle: "", emptyMessage: "")
        ) {
            if let memory = monitor.memory {
                HStack(spacing: 22) {
                    VStack(spacing: 20) {
                        DialRing(fraction: memory.usedFraction, value: Format.percent(memory.usedFraction), caption: "of \(Format.bytes(memory.total))",
                                 color: Self.ringColor(memory.pressure))
                            .frame(width: 190, height: 190)
                        MemoryParts(memory: memory)
                        HistoryLine(points: monitor.history)
                    }
                    .frame(width: 250)
                    VStack(spacing: 2) {
                        ForEach(monitor.apps.prefix(9)) { row in AppUsageRow(row: row, detail: Format.bytes(row.memory), forceQuitTarget: $forceQuitTarget) }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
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

    static func ringColor(_ pressure: MemoryStats.Pressure) -> Color? {
        switch pressure {
        case .normal: nil
        case .warning: Neutral.ochre
        case .critical: Neutral.clay
        }
    }
}

/// A thin ring with a big number in it.
struct DialRing: View {
    let fraction: Double
    let value: String
    let caption: String
    /// Only for warnings. Otherwise the ring is gold.
    var color: Color?

    var body: some View {
        ZStack {
            Circle().stroke(Neutral.ivory.opacity(0.10), lineWidth: 10)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(AngularGradient(colors: [Neutral.bronze, Neutral.gold, Neutral.champagne], center: .center, startAngle: .zero, endAngle: .degrees(max(1, 360 * fraction)))),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: (color ?? Neutral.amber).opacity(0.35), radius: 9)
                .animation(.smooth, value: fraction)
            VStack(spacing: 2) {
                Text(value).font(.system(size: 40, weight: .light)).monospacedDigit().contentTransition(.numericText())
                Text(caption).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
        .padding(5)
        .accessibilityElement(children: .combine)
    }
}

/// Where memory goes, as one bar. Hover a part for its name and size.
private struct MemoryParts: View {
    let memory: MemoryStats

    var body: some View {
        let parts: [(String, Int64, Color)] = [
            ("Apps", memory.app, Neutral.ivory), ("macOS", memory.wired, Neutral.sand), ("Compressed", memory.compressed, Neutral.stone), ("Cached files", memory.cached, Neutral.taupe),
        ]
        let total = max(Double(memory.total), 1)
        VStack(spacing: 10) {
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.0) { part in
                        Rectangle().fill(part.2).frame(width: geometry.size.width * Double(part.1) / total).help("\(part.0): \(Format.bytes(part.1))")
                    }
                    Rectangle().fill(Neutral.ivory.opacity(0.08))
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
                ForEach(parts, id: \.0) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.2).frame(width: 7, height: 7)
                        Text(part.0).lineLimit(1)
                    }
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .help(Format.bytes(part.1))
                    .accessibilityLabel("\(part.0), \(Format.spokenBytes(part.1))")
                }
            }
        }
    }
}

private struct HistoryLine: View {
    let points: [SystemMonitor.Point]

    var body: some View {
        Chart(points) { point in
            LineMark(x: .value("Time", point.date), y: .value("Memory", point.memoryUsed), series: .value("Series", "Memory")).foregroundStyle(Neutral.ivory)
            LineMark(x: .value("Time", point.date), y: .value("Processor", point.cpu), series: .value("Series", "Processor")).foregroundStyle(Neutral.stone)
        }
        .chartYScale(domain: 0...1)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(minHeight: 40, maxHeight: 80)
        .help("Memory (light) and processor (dark) since you opened this")
        .accessibilityLabel("Recent memory and processor use")
    }
}

/// An app, one number, and Quit when you point at it.
struct AppUsageRow: View {
    @Environment(AppModel.self) private var model
    let row: SystemMonitor.AppRow
    let detail: String
    @Binding var forceQuitTarget: SystemMonitor.AppRow?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            if let url = row.bundleURL {
                ItemIcon(url: url, size: 26)
            } else {
                Image(systemName: "gearshape").font(.system(size: 15, weight: .light)).frame(width: 26, height: 26).foregroundStyle(.secondary)
            }
            // Background processes are often named by ID; show the readable part.
            Text(row.bundleURL == nil && row.name.contains(".") ? BundleID.displayName(for: row.name) : row.name).lineLimit(1).help(row.name)
            Spacer(minLength: 8)
            if hovering, model.monitor.runningApplication(for: row) != nil {
                Menu("Quit") {
                    Button("Quit \(row.name)") { model.monitor.quit(row) }
                    Button("Force Quit…") { forceQuitTarget = row }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Text(detail).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Neutral.ivory.opacity(hovering ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Quit") { model.monitor.quit(row) }
    }
}
