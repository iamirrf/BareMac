import BareMacCore
import SwiftUI

/// One calm look at the whole Mac: a plain headline, how full the disk is, and the
/// few things worth doing, each with its reason and one button.
struct CheckupView: View {
    @Environment(AppModel.self) private var model
    @State private var includeCleanup = true
    @State private var includeSpeed = true

    var body: some View {
        let status = CheckupStatus.compute(model: model)
        let scanning = model.isScanning(.checkup)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let report = model.clean.report, model.clean.reportModule == .checkup {
                    ResultBanner(report: report)
                }
                if let notice = model.notice {
                    NoticeBanner(text: notice) { model.notice = nil }
                }
                HStack(alignment: .center, spacing: 32) {
                    StorageRing(disk: model.disk)
                        .frame(width: 168, height: 168)
                    VStack(alignment: .leading, spacing: 10) {
                        StatusBadge(level: status.level, scanning: scanning)
                        Text(scanning && status.items.isEmpty ? "Checking your Mac…" : status.headline)
                            .font(.system(size: 30, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let disk = model.disk {
                            Text("\(Format.bytes(disk.availableForImportantUsageBytes)) free of \(Format.bytes(disk.totalBytes))")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }

                SmartScanTiles(includeCleanup: $includeCleanup, includeSpeed: $includeSpeed)

                let others = status.items.filter { item in
                    item.action != .cleanSuggested && item.action != .open(.protection)
                }
                if !others.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Worth knowing").font(.headline).foregroundStyle(.secondary)
                        CheckupCard {
                            VStack(spacing: 0) {
                                ForEach(Array(others.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().padding(.leading, 46) }
                                    CheckupRow(item: item)
                                }
                            }
                        }
                    }
                }

                SafetyPromise()
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 30)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RunBar(includeCleanup: includeCleanup, includeSpeed: includeSpeed)
                .padding(.bottom, 10)
        }
        .navigationTitle("Check-up")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.scan(.checkup) } label: { Label("Smart Scan", systemImage: "arrow.clockwise") }
                    .disabled(scanning)
                    .help("Scan cleanup, protection and speed again (⌘R)")
            }
        }
        .onAppear { model.monitor.attach() }
        .onDisappear { model.monitor.detach() }
    }
}

private struct StatusBadge: View {
    let level: CheckupStatus.Level
    let scanning: Bool

    var body: some View {
        let (text, symbol, tint): (String, String, Color) = if scanning {
            ("Checking", "hourglass", .secondary)
        } else {
            switch level {
            case .fine: ("All good", "checkmark.circle.fill", .green)
            case .worth: ("Worth a look", "info.circle.fill", .orange)
            case .urgent: ("Needs attention", "exclamationmark.circle.fill", .red)
            }
        }
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(tint)
    }
}

/// A still ring: how much of the disk is used. No animation, no glow.
struct StorageRing: View {
    let disk: DiskSnapshot?

    var body: some View {
        let used = disk.map { $0.totalBytes > 0 ? 1 - Double($0.availableForImportantUsageBytes) / Double($0.totalBytes) : 0 } ?? 0
        let tint: Color = used > 0.9 ? .red : used > 0.8 ? .orange : .accentColor
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 14)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, used)))
                .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(disk == nil ? "—" : Format.percent(used))
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
                Text("used").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(7)
        .accessibilityElement()
        .accessibilityLabel(disk == nil ? "Disk usage unknown" : "Disk \(Format.percent(used)) used")
    }
}

private struct CheckupRow: View {
    @Environment(AppModel.self) private var model
    let item: CheckupStatus.Item

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.body.weight(.semibold))
                Text(item.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let button = item.button, let action = item.action {
                if action == .cleanSuggested {
                    Button(button) { perform(action) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canClean(.checkup))
                } else {
                    Button(button) { perform(action) }
                }
            }
        }
        .padding(.vertical, 12)
    }

    private var color: Color {
        switch item.level {
        case .urgent: .red
        case .worth: .orange
        case .fine: .accentColor
        }
    }

    private func perform(_ action: CheckupStatus.Action) {
        switch action {
        case .cleanSuggested: model.requestClean(.checkup)
        case .open(let module): model.selection = module
        }
    }
}

struct CheckupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator.opacity(0.6)))
    }
}

/// The three promises behind every clean, said once, where people decide.
struct SafetyPromise: View {
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            promise("eye", "You review first", "Nothing moves until you've seen the list.")
            promise("trash", "Trash, not delete", "Items go to the Trash, where they stay until you empty it.")
            promise("arrow.uturn.backward", "Put Back any time", "History returns anything to where it was.")
        }
        .padding(.top, 4)
    }

    private func promise(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Smart Scan

/// One scan across cleanup, protection, speed and apps, shown as four tiles.
/// Cleanup and Speed can run with one button; Protection and Apps always wait
/// for you, because turning things off or removing apps is your call.
private struct SmartScanTiles: View {
    @Environment(AppModel.self) private var model
    @Binding var includeCleanup: Bool
    @Binding var includeSpeed: Bool

    var body: some View {
        let scanning = model.isScanning(.checkup)
        let bytes = model.suggestedBytes
        let suspicious = model.protection.audit.value?.findings.filter { $0.level == .suspicious }.count
        let tasks = model.speedTasksDue
        let unused = model.unusedAppCount
        VStack(alignment: .leading, spacing: 10) {
            Text("Smart Scan").font(.headline).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                SmartTile(
                    symbol: "sparkles", tint: .teal, title: "Cleanup",
                    value: scanning && bytes == 0 ? "Scanning…" : (bytes > 0 ? Format.bytes(bytes) : "Clean"),
                    detail: bytes > 0 ? "Caches, logs and leftovers apps rebuild. Goes to the Trash." : "Nothing worth moving right now.",
                    isIncluded: bytes > 0 ? $includeCleanup : nil,
                    review: { model.selection = .systemJunk }
                )
                SmartTile(
                    symbol: "checkmark.shield", tint: (suspicious ?? 0) > 0 ? .orange : .green, title: "Protection",
                    value: suspicious.map { $0 == 0 ? "No threats" : "\(Format.count($0, "item")) to review" } ?? "Scanning…",
                    detail: "Background items checked for the signs malware and adware leave. You decide what to turn off.",
                    isIncluded: nil,
                    review: { model.selection = .protection }
                )
                SmartTile(
                    symbol: "gauge.with.needle", tint: .blue, title: "Speed",
                    value: tasks.isEmpty ? "Up to date" : Format.count(tasks.count, "quick task"),
                    detail: tasks.isEmpty ? "Upkeep ran in the last 30 days." : tasks.map(\.title).joined(separator: " and ") + ". No password, nothing removed.",
                    isIncluded: tasks.isEmpty ? nil : $includeSpeed,
                    review: { model.selection = .maintenance }
                )
                SmartTile(
                    symbol: "square.grid.2x2", tint: .orange, title: "Apps",
                    value: unused == 0 ? "All in use" : "\(unused) unused",
                    detail: unused == 0 ? "Every app was opened in the last six months." : "Not opened in six months. Remove them with their files in Apps.",
                    isIncluded: nil,
                    review: {
                        model.uninstaller.filter = .unused
                        model.selection = .uninstaller
                    }
                )
            }
        }
    }
}

private struct SmartTile: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    let detail: String
    /// nil: review only, nothing for Run to do here.
    let isIncluded: Binding<Bool>?
    let review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                RowIcon(symbol: symbol, color: tint)
                Text(title).font(.headline)
                Spacer()
                if let isIncluded {
                    Toggle("Include in Run", isOn: isIncluded)
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .help(isIncluded.wrappedValue ? "Run includes this" : "Run skips this")
                }
            }
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Review", action: review)
                .buttonStyle(.link)
                .font(.callout)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 178, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator.opacity(0.6)))
        .accessibilityElement(children: .contain)
    }
}

/// The one button: what Run will do, said plainly, then Run.
private struct RunBar: View {
    @Environment(AppModel.self) private var model
    let includeCleanup: Bool
    let includeSpeed: Bool

    var body: some View {
        let cleanup = includeCleanup && model.canClean(.checkup)
        let tasks = includeSpeed ? model.speedTasksDue : []
        let busy = model.isScanning(.checkup) || model.maintenance.running != nil
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary(cleanup: cleanup, tasks: tasks.count)).font(.callout.weight(.semibold))
                Text(cleanup ? "You'll see the exact list before anything moves." : "Protection and Apps wait for your review.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button {
                model.runSmartScan(cleanup: cleanup, speed: !tasks.isEmpty)
            } label: {
                Text("Run").frame(minWidth: 70)
            }
            .prominentButton()
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(busy || (!cleanup && tasks.isEmpty))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: 640)
        .glass(.capsule)
        .frame(maxWidth: .infinity)
    }

    private func summary(cleanup: Bool, tasks: Int) -> String {
        switch (cleanup, tasks) {
        case (true, 0): "Move \(Format.bytes(model.checked(for: .checkup).bytes)) to the Trash"
        case (true, _): "Move \(Format.bytes(model.checked(for: .checkup).bytes)) to the Trash and run \(Format.count(tasks, "quick task"))"
        case (false, 0): model.isScanning(.checkup) ? "Scanning your Mac…" : "Nothing to run right now"
        case (false, _): "Run \(Format.count(tasks, "quick task"))"
        }
    }
}
