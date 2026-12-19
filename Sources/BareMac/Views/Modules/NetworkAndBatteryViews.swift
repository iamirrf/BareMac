import AppKit
import BareMacCore
import SwiftUI

/// Runs the network check and remembers its last answer.
@MainActor @Observable
final class NetworkStore {
    private(set) var diagnosis: NetworkDiagnosis?
    private(set) var isChecking = false

    func check() {
        guard !isChecking else { return }
        isChecking = true
        Task {
            diagnosis = await NetworkDoctor.diagnose()
            isChecking = false
        }
    }
}

// MARK: - Network

struct NetworkView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirm: MaintenanceTask?

    var body: some View {
        let monitor = model.monitor
        let store = model.network
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ScreenTitle(title: "Network", subtitle: Module.network.tagline)

                HStack(alignment: .top, spacing: 16) {
                    WiFiCard(wifi: monitor.wifi)
                    VStack(spacing: 16) {
                        StatTile(symbol: "arrow.down", title: "Download", value: rate(monitor.downloadPerSecond))
                        StatTile(symbol: "arrow.up", title: "Upload", value: rate(monitor.uploadPerSecond))
                    }
                    .frame(width: 220)
                }

                CheckupCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(store.diagnosis?.headline ?? "Check your connection")
                                    .font(.title3.weight(.semibold))
                                Text(store.diagnosis?.advice ?? "Tests your Wi-Fi, your router, website lookups and the internet, one after another. It pings your router and one public server (1.1.1.1), and takes about five seconds.")
                                    .font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 16)
                            Button {
                                store.check()
                            } label: {
                                if store.isChecking {
                                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking…") }
                                } else {
                                    Text(store.diagnosis == nil ? "Check Connection" : "Check Again")
                                }
                            }
                            .prominentButton()
                            .disabled(store.isChecking)
                        }
                        if let diagnosis = store.diagnosis {
                            Divider()
                            DiagnosisSteps(diagnosis: diagnosis)
                        }
                    }
                    .padding(.vertical, 10)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Fixes").font(.headline).foregroundStyle(.secondary)
                    CheckupCard {
                        VStack(spacing: 0) {
                            FixRow(task: task(.restartWiFi), highlight: store.diagnosis?.canBeFixedByRestartingWiFi ?? false,
                                   enabled: true, busy: model.maintenance.running == .restartWiFi) { confirm = task(.restartWiFi) }
                            Divider().padding(.leading, 46)
                            FixRow(task: task(.flushDNS), highlight: [.dnsFailing, .dnsSlow].contains(store.diagnosis?.verdict),
                                   enabled: advancedMode, busy: model.maintenance.running == .flushDNS) { confirm = task(.flushDNS) }
                        }
                    }
                    if !advancedMode {
                        Text("Clearing the DNS cache needs your password, so it waits for Advanced mode in Settings.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .modulePage()
        }
        .navigationTitle("Network")
        .onAppear { monitor.attach() }
        .onDisappear { monitor.detach() }
        .taskConfirmation($confirm)
    }

    private func task(_ id: MaintenanceTask.ID) -> MaintenanceTask {
        MaintenanceTask.all().first { $0.id == id }!
    }

    private func rate(_ value: Double?) -> String {
        value.map { Format.bytes(Int64($0)) + "/s" } ?? "—"
    }
}

private struct WiFiCard: View {
    let wifi: WiFiStatus?

    var body: some View {
        CheckupCard {
            HStack(spacing: 18) {
                SignalBars(signal: wifi?.signal ?? .none)
                    .frame(width: 54, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title3.weight(.semibold))
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                    if let wifi, wifi.isOn, wifi.rssi != nil {
                        HStack(spacing: 14) {
                            fact("Link", wifi.transmitRate.map { "\(Int($0)) Mbps" } ?? "—")
                            fact("Band", wifi.band ?? "—")
                            fact("Signal", wifi.rssi.map { "\($0) dBm" } ?? "—")
                        }
                        .padding(.top, 4)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
        }
    }

    private var title: String {
        guard let wifi else { return "No Wi-Fi" }
        guard wifi.isOn else { return "Wi-Fi is off" }
        guard wifi.rssi != nil else { return "Wi-Fi isn't connected" }
        return switch wifi.signal {
        case .excellent: "Excellent signal"
        case .good: "Good signal"
        case .fair: "Fair signal"
        case .weak: "Weak signal"
        case .none: "No signal"
        }
    }

    private var detail: String {
        guard let wifi, wifi.isOn, wifi.rssi != nil else { return "Connect from the Wi-Fi menu in the menu bar." }
        return wifi.networkName ?? "Connected. macOS shows the network's name only to apps with Location access."
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.medium)).monospacedDigit()
        }
    }
}

/// Four rising bars, filled by signal strength.
struct SignalBars: View {
    let signal: WiFiStatus.Signal

    var body: some View {
        let filled = switch signal {
        case .excellent: 4
        case .good: 3
        case .fair: 2
        case .weak: 1
        case .none: 0
        }
        let tint: Color = signal == .weak ? .orange : .accentColor
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: proxy.size.width * 0.08) {
                ForEach(0..<4, id: \.self) { index in
                    RoundedRectangle(cornerRadius: proxy.size.width * 0.05, style: .continuous)
                        .fill(index < filled ? AnyShapeStyle(tint) : AnyShapeStyle(.quaternary))
                        .frame(maxWidth: .infinity)
                        .frame(height: CGFloat(index + 1) / 4 * proxy.size.height)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityElement()
        .accessibilityLabel("Signal: \(signal.rawValue)")
    }
}

private struct DiagnosisSteps: View {
    let diagnosis: NetworkDiagnosis

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            step("Wi-Fi", ok: (diagnosis.wifi?.signal ?? .good) != .weak && diagnosis.wifi?.isOn != false,
                 detail: diagnosis.wifi.map { $0.isOn ? ($0.rssi.map { "\($0) dBm" } ?? "Not connected") : "Off" } ?? "Not used")
            step("Router", ok: diagnosis.router.map { $0.loss < 0.25 } ?? false, detail: ping(diagnosis.router, missing: "No router found"))
            step("Website lookups", ok: (diagnosis.dnsMilliseconds ?? 9_999) < 400,
                 detail: diagnosis.dnsMilliseconds.map { "\(Int($0)) ms" } ?? "Failed")
            step("Internet", ok: diagnosis.internet.map { $0.loss < 0.25 } ?? false, detail: ping(diagnosis.internet, missing: "No answer"))
        }
    }

    private func ping(_ result: PingResult?, missing: String) -> String {
        guard let result else { return missing }
        if result.loss >= 1 { return "No answer" }
        let time = result.averageMilliseconds.map { "\(Int($0.rounded())) ms" } ?? ""
        return result.loss > 0 ? "\(time), \(Format.percent(result.loss)) lost" : time
    }

    private func step(_ title: String, ok: Bool, detail: String) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(title)
            Spacer()
            Text(detail).foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Battery

struct BatteryView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirm: MaintenanceTask?
    @State private var quitting: SystemMonitor.AppRow?

    var body: some View {
        let monitor = model.monitor
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ScreenTitle(title: "Battery", subtitle: Module.battery.tagline)

                if let battery = monitor.battery {
                    HStack(spacing: 16) {
                        StatTile(symbol: battery.isCharging ? "bolt.fill" : "battery.75percent", title: chargeTitle(battery), value: "\(battery.percent)%")
                        StatTile(symbol: "heart", title: "Health", value: battery.health.map { Format.percent($0) } ?? "—")
                        StatTile(symbol: "arrow.triangle.2.circlepath", title: "Cycles", value: battery.cycleCount.map(String.init) ?? "—")
                        StatTile(symbol: "thermometer.medium", title: "Temperature", value: battery.temperatureCelsius.map { "\(Int($0.rounded()))°C" } ?? "—")
                    }
                    if let health = battery.health, health < 0.8 {
                        Label("Your battery holds \(Format.percent(health)) of its original charge. Apple suggests a service below 80%.", systemImage: "info.circle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    CheckupCard {
                        Label("This Mac runs on power and has no battery.", systemImage: "powerplug")
                            .foregroundStyle(.secondary).padding(.vertical, 12)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Make it last").font(.headline).foregroundStyle(.secondary)
                    CheckupCard {
                        VStack(spacing: 0) {
                            let lowPowerTask = MaintenanceTask.all().first { $0.id == (monitor.lowPowerMode ? .lowPowerOff : .lowPowerOn) }!
                            FixRow(task: lowPowerTask, highlight: false, enabled: advancedMode,
                                   busy: model.maintenance.running == lowPowerTask.id,
                                   status: monitor.lowPowerMode ? "On" : "Off") { confirm = lowPowerTask }
                            Divider().padding(.leading, 46)
                            HStack(alignment: .top, spacing: 14) {
                                RowIcon(symbol: "bolt.batteryblock", color: .green)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Optimized charging and display settings").font(.body.weight(.semibold))
                                    Text("macOS can hold the charge at 80% to slow battery wear, and dim the display on battery. These live in System Settings.")
                                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 12)
                                Button("Open Settings") { Workspace.openBatterySettings() }
                            }
                            .padding(.vertical, 12)
                        }
                    }
                    if !advancedMode {
                        Text("Switching Low Power Mode from BareMac needs your password, so it waits for Advanced mode in Settings.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Using the most energy now").font(.headline).foregroundStyle(.secondary)
                    CheckupCard {
                        let hogs = monitor.energyHogs.prefix(6)
                        if hogs.isEmpty {
                            Label(monitor.lastSample == nil ? "Measuring…" : "Nothing is working hard right now.", systemImage: "leaf")
                                .foregroundStyle(.secondary).padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(hogs.enumerated()), id: \.element.id) { index, row in
                                    if index > 0 { Divider().padding(.leading, 46) }
                                    HStack(spacing: 14) {
                                        AppIcon(url: row.bundleURL)
                                        Text(row.name).lineLimit(1)
                                        Spacer()
                                        Text("\(Int((row.cpu * 100).rounded()))% CPU").monospacedDigit().foregroundStyle(.secondary)
                                        if monitor.runningApplication(for: row) != nil {
                                            Button("Quit") { quitting = row }
                                        }
                                    }
                                    .padding(.vertical, 9)
                                }
                            }
                        }
                    }
                }
            }
            .modulePage()
        }
        .navigationTitle("Battery")
        .onAppear { monitor.attach() }
        .onDisappear { monitor.detach() }
        .taskConfirmation($confirm)
        .confirmationDialog(quitting.map { "Quit \($0.name)?" } ?? "", isPresented: Binding(get: { quitting != nil }, set: { if !$0 { quitting = nil } }), presenting: quitting) { row in
            Button("Quit") { monitor.quit(row) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It's the same as choosing Quit in the app. If it has unsaved work, it asks you first.")
        }
    }

    private func chargeTitle(_ battery: BatteryStats) -> String {
        if battery.isCharging { return battery.minutesRemaining.map { "Full in \(Format.duration(TimeInterval($0 * 60)))" } ?? "Charging" }
        if battery.isPluggedIn { return "On power" }
        return battery.minutesRemaining.map { "\(Format.duration(TimeInterval($0 * 60))) left" } ?? "On battery"
    }
}

// MARK: - Shared pieces

/// The large title at the top of a page; it scrolls away under the glass toolbar.
struct ScreenTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 30, weight: .semibold))
            Text(subtitle).font(.title3).foregroundStyle(.secondary)
        }
    }
}

struct StatTile: View {
    let symbol: String
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator.opacity(0.6)))
        .accessibilityElement(children: .combine)
    }
}

struct RowIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(color)
            .frame(width: 32, height: 32)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

private struct AppIcon: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "gearshape").resizable().scaledToFit().padding(5).foregroundStyle(.secondary)
            }
        }
        .frame(width: 28, height: 28)
    }
}

/// One fix: what it does, and a button that asks before it runs.
struct FixRow: View {
    let task: MaintenanceTask
    let highlight: Bool
    let enabled: Bool
    let busy: Bool
    var status: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            RowIcon(symbol: task.symbol, color: highlight ? .orange : .accentColor)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(task.title).font(.body.weight(.semibold))
                    if let status { Text(status).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
                    if highlight { Text("Suggested").font(.caption.weight(.semibold)).foregroundStyle(.orange) }
                }
                Text(task.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if busy {
                ProgressView().controlSize(.small)
            } else if highlight {
                Button(task.needsAdmin ? "Run…" : "Run", action: action).buttonStyle(.borderedProminent).disabled(!enabled)
            } else {
                Button(task.needsAdmin ? "Run…" : "Run", action: action).disabled(!enabled)
            }
        }
        .padding(.vertical, 12)
        .opacity(enabled ? 1 : 0.7)
    }
}

extension View {
    /// The same margins and reading width on every page.
    func modulePage() -> some View {
        padding(.horizontal, 36)
            .padding(.vertical, 30)
            .frame(maxWidth: 880, alignment: .leading)
            .frame(maxWidth: .infinity)
    }

    /// Asks before running a maintenance task, shows the exact command, and runs it.
    func taskConfirmation(_ task: Binding<MaintenanceTask?>) -> some View {
        modifier(TaskConfirmation(task: task))
    }
}

private struct TaskConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var task: MaintenanceTask?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            task.map { "\($0.title)?" } ?? "",
            isPresented: Binding(get: { task != nil }, set: { if !$0 { task = nil } }),
            presenting: task
        ) { task in
            Button(task.needsAdmin ? "Run as Administrator" : "Run") { model.maintenance.perform(task, log: model.maintenanceLog) }
            Button("Cancel", role: .cancel) {}
        } message: { task in
            Text([task.caution, task.needsAdmin ? "macOS asks for your password for this one run." : nil]
                .compactMap { $0 }.joined(separator: "\n\n"))
        }
    }
}
