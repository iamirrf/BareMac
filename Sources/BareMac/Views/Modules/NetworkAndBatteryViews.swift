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

/// Signal, speed, and one check that says where the trouble is.
struct NetworkView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirm: MaintenanceTask?

    var body: some View {
        let monitor = model.monitor
        let store = model.network
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            HStack(spacing: 22) {
                SignalBars(signal: monitor.wifi?.signal ?? .none).frame(width: 74, height: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(monitor.wifi)).font(.system(size: 32, weight: .light))
                    Text(detail(monitor.wifi)).font(.system(size: 14)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 14) {
                NumberTile(title: "Download", value: rate(monitor.downloadPerSecond), symbol: "arrow.down")
                NumberTile(title: "Upload", value: rate(monitor.uploadPerSecond), symbol: "arrow.up")
            }
            CheckSteps(diagnosis: store.diagnosis, isChecking: store.isChecking)
            Text(store.isChecking ? "Checking…" : store.diagnosis?.headline ?? " ")
                .font(.system(size: 16))
                .help(store.diagnosis?.advice ?? "")
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button("Check Connection") { store.check() }
                    .goldButton()
                    .disabled(store.isChecking)
                    .help("Pings your router and one public server (1.1.1.1). Takes about five seconds.")
                fix(.restartWiFi, isEnabled: true)
                if advancedMode { fix(.flushDNS, isEnabled: true) }
            }
        }
        .padding(26)
        .frame(maxWidth: 680, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .onAppear { monitor.attach() }
        .onDisappear { monitor.detach() }
        .taskConfirmation($confirm)
    }

    @ViewBuilder
    private func fix(_ id: MaintenanceTask.ID, isEnabled: Bool) -> some View {
        if let task = MaintenanceTask.all().first(where: { $0.id == id }) {
            Button(model.maintenance.running == id ? "Working…" : task.title) { confirm = task }
                .clearButton()
                .disabled(model.maintenance.running != nil || !isEnabled)
                .help(task.summary)
        }
    }

    private func title(_ wifi: WiFiStatus?) -> String {
        guard let wifi else { return "No Wi-Fi" }
        guard wifi.isOn else { return "Wi-Fi is off" }
        guard wifi.rssi != nil else { return "Not connected" }
        return switch wifi.signal {
        case .excellent: "Excellent signal"
        case .good: "Good signal"
        case .fair: "Fair signal"
        case .weak: "Weak signal"
        case .none: "No signal"
        }
    }

    private func detail(_ wifi: WiFiStatus?) -> String {
        guard let wifi, wifi.isOn, wifi.rssi != nil else { return "Connect from the Wi-Fi menu." }
        return [wifi.networkName, wifi.band, wifi.transmitRate.map { "\(Int($0)) Mbps link" }].compactMap { $0 }.joined(separator: " · ")
    }

    private func rate(_ value: Double?) -> String { value.map { Format.bytes(Int64($0)) + "/s" } ?? "—" }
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
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: proxy.size.width * 0.08) {
                ForEach(0..<4, id: \.self) { index in
                    RoundedRectangle(cornerRadius: proxy.size.width * 0.05, style: .continuous)
                        .fill(index < filled ? signal == .weak ? AnyShapeStyle(Neutral.watch) : AnyShapeStyle(LinearGradient(colors: [Neutral.champagne, Neutral.gold], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(.quaternary))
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

/// The path from this Mac to the internet, one dot per stop.
private struct CheckSteps: View {
    let diagnosis: NetworkDiagnosis?
    let isChecking: Bool

    var body: some View {
        HStack(spacing: 14) {
            step("Wi-Fi", "wifi", ok: diagnosis.map { ($0.wifi?.signal ?? .good) != .weak && $0.wifi?.isOn != false },
                 detail: diagnosis.map { $0.wifi.map { $0.isOn ? ($0.rssi.map { "\($0) dBm" } ?? "Not connected") : "Off" } ?? "Not used" })
            step("Router", "wifi.router", ok: diagnosis.map { $0.router.map { $0.loss < 0.25 } ?? false }, detail: diagnosis.map { ping($0.router) })
            step("Lookups", "text.magnifyingglass", ok: diagnosis.map { ($0.dnsMilliseconds ?? 9_999) < 400 }, detail: diagnosis.map { $0.dnsMilliseconds.map { "\(Int($0)) ms" } ?? "Failed" })
            step("Internet", "globe", ok: diagnosis.map { $0.internet.map { $0.loss < 0.25 } ?? false }, detail: diagnosis.map { ping($0.internet) })
        }
        .opacity(isChecking ? 0.5 : 1)
    }

    private func ping(_ result: PingResult?) -> String {
        guard let result, result.loss < 1 else { return "No answer" }
        let time = result.averageMilliseconds.map { "\(Int($0.rounded())) ms" } ?? ""
        return result.loss > 0 ? "\(time), \(Format.percent(result.loss)) lost" : time
    }

    private func step(_ title: String, _ symbol: String, ok: Bool?, detail: String?) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 18, weight: .light)).frame(height: 24)
                .foregroundStyle(ok == false ? Neutral.ochre : ok == nil ? Neutral.stone : Neutral.ivory)
            Text(title).font(.system(size: 13, weight: .medium))
            Text(detail ?? "—").font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .card(16)
        .accessibilityElement(children: .combine)
        .accessibilityValue(ok.map { $0 ? "Good" : "Needs a look" } ?? "Not checked")
    }
}

// MARK: - Battery

/// Charge, health, and what's using it right now.
struct BatteryView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(AdvancedMode.key) private var advancedMode = false
    @State private var confirm: MaintenanceTask?
    @State private var forceQuitTarget: SystemMonitor.AppRow?

    var body: some View {
        let monitor = model.monitor
        VStack(spacing: 22) {
            Spacer(minLength: 0)
            if let battery = monitor.battery {
                HStack(spacing: 26) {
                    DialRing(fraction: Double(battery.percent) / 100, value: "\(battery.percent)%", caption: chargeTitle(battery),
                             color: battery.percent <= 20 && !battery.isCharging ? Neutral.ochre : nil)
                        .frame(width: 200, height: 200)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                        // Only what this Mac really reports.
                        if let health = battery.health {
                            NumberTile(title: "Health", value: Format.percent(health), symbol: "heart")
                                .help(health < 0.8 ? "Apple suggests a battery service below 80%." : "Full charge today compared with new, worked out from the battery's own numbers. System Settings may round it a little differently.")
                        }
                        if let cycles = battery.cycleCount { NumberTile(title: "Cycles", value: "\(cycles)", symbol: "arrow.triangle.2.circlepath") }
                        if let minutes = battery.minutesRemaining, minutes > 0 {
                            NumberTile(title: battery.isCharging ? "Until full" : "Left", value: "\(minutes / 60):\(String(format: "%02d", minutes % 60))", symbol: "clock")
                        }
                        if let temperature = battery.temperatureCelsius { NumberTile(title: "Temperature", value: "\(Int(temperature.rounded()))°C", symbol: "thermometer.medium") }
                    }
                }
            } else {
                Text("This Mac has no battery.").font(.system(size: 22, weight: .light)).frame(maxHeight: .infinity)
            }
            VStack(spacing: 2) {
                let hogs = monitor.energyHogs.prefix(4)
                if hogs.isEmpty {
                    Text(monitor.lastSample == nil ? "Measuring…" : "Nothing is working hard right now.").foregroundStyle(.secondary).frame(height: 60)
                }
                ForEach(Array(hogs)) { row in
                    AppUsageRow(row: row, detail: "\(Int((row.cpu * 100).rounded()))% CPU", forceQuitTarget: $forceQuitTarget)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if advancedMode, let task = MaintenanceTask.all().first(where: { $0.id == (monitor.lowPowerMode ? .lowPowerOff : .lowPowerOn) }) {
                    Button(task.title) { confirm = task }.goldButton().disabled(model.maintenance.running != nil).help(task.summary)
                }
                Button("Battery Settings") { Workspace.openBatterySettings() }.clearButton()
            }
        }
        .padding(26)
        .frame(maxWidth: 720, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .onAppear { monitor.attach() }
        .onDisappear { monitor.detach() }
        .taskConfirmation($confirm)
        .confirmationDialog("Force quit \(forceQuitTarget?.name ?? "this app")?", isPresented: Binding(get: { forceQuitTarget != nil }, set: { if !$0 { forceQuitTarget = nil } }), presenting: forceQuitTarget) { row in
            Button("Force Quit", role: .destructive) { model.monitor.forceQuit(row) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Any unsaved work in it will be lost. Try Quit first if the app still responds.")
        }
    }

    private func chargeTitle(_ battery: BatteryStats) -> String {
        battery.isCharging ? "Charging" : (battery.isPluggedIn ? "On power" : "On battery")
    }
}

// MARK: - Shared pieces

/// One number with its name.
struct NumberTile: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(Neutral.sand)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.system(size: 13))
            Text(value).font(.system(size: 26, weight: .light)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(16)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Asks before running a maintenance task, then runs it.
    func taskConfirmation(_ task: Binding<MaintenanceTask?>) -> some View { modifier(TaskConfirmation(task: task)) }
}

private struct TaskConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model
    @AppStorage(PathDisplay.key) private var showsCommands = false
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
            // Anything that asks for a password, or can't be undone, always shows its command.
            Text([task.caution ?? task.summary, task.needsAdmin || task.isAdvanced || showsCommands ? "BareMac will run:\n\(task.commandLine)" : nil,
                  task.needsAdmin ? "macOS asks for your password for this one run." : nil]
                .compactMap { $0 }.joined(separator: "\n\n"))
        }
    }
}
