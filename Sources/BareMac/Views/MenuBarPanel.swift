import AppKit
import BareMacCore
import SwiftUI

/// The menu bar panel, laid out like Control Center: one line on how the Mac is,
/// one clear action, four live tiles, the network, and a row of one-tap fixes.
/// It samples every two seconds only while it is open.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let monitor = model.monitor
        let status = CheckupStatus.compute(model: model)
        VStack(alignment: .leading, spacing: 12) {
            header(status)
            primaryCard
            GlassGroup(spacing: 10) {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        RingTile(title: "Storage", fraction: usedDisk, value: model.disk.map { Format.bytes($0.availableForImportantUsageBytes) } ?? "—",
                                 caption: "free", tint: usedDisk > 0.9 ? .red : .blue) { show(.overview) }
                        RingTile(title: "Memory", fraction: monitor.memory?.usedFraction ?? 0, value: monitor.memory.map { Format.percent($0.usedFraction) } ?? "—",
                                 caption: monitor.memory.map { pressureWord($0.pressure) } ?? "Reading…",
                                 tint: monitor.memory.map { MemoryView.pressureColor($0.pressure) } ?? .green) { show(.memory) }
                    }
                    HStack(spacing: 10) {
                        RingTile(title: "Processor", fraction: min(1, monitor.cpuLoad ?? 0), value: monitor.cpuLoad.map { Format.percent($0) } ?? "—",
                                 caption: thermalWord(monitor.thermalState), tint: .pink) { show(.memory) }
                        batteryTile(monitor)
                    }
                    networkTile(monitor)
                }
            }
            quickActions
            footer
        }
        .padding(14)
        .frame(width: 344)
        .onAppear {
            model.monitor.attach()
            model.refreshDisk()
        }
        .onDisappear { model.monitor.detach() }
    }

    // MARK: Parts

    private func header(_ status: CheckupStatus) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text("BareMac").font(.headline)
                Text(status.headline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Settings")
        }
    }

    @ViewBuilder
    private var primaryCard: some View {
        let bytes = model.suggestedBytes
        HStack(spacing: 12) {
            Image(systemName: bytes > 0 ? "sparkles" : "checkmark.seal.fill")
                .font(.title3)
                .foregroundStyle(bytes > 0 ? Color.teal : Color.green)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(bytes > 0 ? "\(Format.bytes(bytes)) can go safely" : "Nothing to clean")
                    .font(.callout.weight(.semibold))
                Text(bytes > 0 ? "Caches and logs apps rebuild. You review first." : "Checked \(model.isScanning(.checkup) ? "now" : "recently").")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if bytes > 0 {
                Button("Review") {
                    show(.checkup)
                    model.requestClean(.checkup)
                }
                .prominentButton()
                .controlSize(.small)
            }
        }
        .padding(12)
        .glass(.rounded(16))
    }

    private func batteryTile(_ monitor: SystemMonitor) -> some View {
        guard let battery = monitor.battery else {
            return RingTile(title: "Power", fraction: 1, value: "On", caption: "No battery", tint: .green) { show(.battery) }
        }
        let caption = battery.isCharging ? "Charging" : (battery.isPluggedIn ? "On power" : (monitor.lowPowerMode ? "Low Power" : "On battery"))
        return RingTile(title: "Battery", fraction: Double(battery.percent) / 100, value: "\(battery.percent)%", caption: caption,
                        tint: battery.percent <= 20 && !battery.isCharging ? .orange : .green) { show(.battery) }
    }

    private func networkTile(_ monitor: SystemMonitor) -> some View {
        Button { show(.network) } label: {
            HStack(spacing: 12) {
                SignalBars(signal: monitor.wifi?.signal ?? .none).frame(width: 26, height: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Network").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(wifiWord(monitor.wifi)).font(.callout.weight(.medium)).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Label(rate(monitor.downloadPerSecond), systemImage: "arrow.down")
                    Label(rate(monitor.uploadPerSecond), systemImage: "arrow.up")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .labelStyle(TrailingIconLabel())
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glass(.rounded(16), interactive: true)
        .accessibilityHint("Opens Network")
    }

    private var quickActions: some View {
        let store = model.network
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                QuickAction(symbol: "sparkles", title: "Clean") { show(.systemJunk) }
                QuickAction(symbol: "memorychip", title: "Free Memory") { show(.memory) }
                QuickAction(symbol: store.isChecking ? "ellipsis" : "wifi", title: store.isChecking ? "Checking" : "Check Wi-Fi") { store.check() }
                QuickAction(symbol: "battery.75percent", title: "Battery") { show(.battery) }
            }
            if let diagnosis = store.diagnosis, !store.isChecking {
                HStack(spacing: 10) {
                    Image(systemName: diagnosis.verdict == .good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(diagnosis.verdict == .good ? .green : .orange)
                    Text(diagnosis.headline).font(.caption).lineLimit(2)
                    Spacer(minLength: 4)
                    if diagnosis.canBeFixedByRestartingWiFi, let task = MaintenanceTask.all().first(where: { $0.id == .restartWiFi }) {
                        Button(model.maintenance.running == .restartWiFi ? "Restarting…" : "Restart Wi-Fi") {
                            model.maintenance.perform(task, log: model.maintenanceLog)
                        }
                        .controlSize(.small)
                        .disabled(model.maintenance.running != nil)
                        .help("Turns Wi-Fi off and on. You're offline for about five seconds.")
                    }
                }
                .padding(10)
                .glass(.rounded(12))
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Open BareMac") { show(nil) }
                .buttonStyle(.borderless)
            Spacer()
            Button("Quit BareMac") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 4)
    }

    // MARK: Helpers

    private func show(_ module: Module?) {
        if let module { model.selection = module }
        openWindow(id: "main")
        NSApplication.shared.activate()
    }

    private var usedDisk: Double {
        guard let disk = model.disk, disk.totalBytes > 0 else { return 0 }
        return 1 - Double(disk.availableForImportantUsageBytes) / Double(disk.totalBytes)
    }

    private func rate(_ value: Double?) -> String {
        value.map { Format.bytes(Int64($0)) + "/s" } ?? "—"
    }

    private func pressureWord(_ pressure: MemoryStats.Pressure) -> String {
        switch pressure {
        case .normal: "Plenty free"
        case .warning: "Getting tight"
        case .critical: "Under pressure"
        }
    }

    private func thermalWord(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "Running cool"
        case .fair: "A little warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        @unknown default: ""
        }
    }

    private func wifiWord(_ wifi: WiFiStatus?) -> String {
        guard let wifi else { return "Wired or offline" }
        guard wifi.isOn else { return "Wi-Fi off" }
        guard wifi.rssi != nil else { return "Not connected" }
        let strength = wifi.signal.rawValue.capitalized + " signal"
        return wifi.networkName.map { "\($0) · \(strength)" } ?? strength
    }
}

/// A Control Center style tile: a small ring, a big number and one word.
private struct RingTile: View {
    let title: String
    let fraction: Double
    let value: String
    let caption: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: max(0.001, min(1, fraction)))
                        .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(caption).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glass(.rounded(16), interactive: true)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(title) in BareMac")
    }
}

/// A round glass button with its name underneath, like Control Center's.
private struct QuickAction: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 40, height: 40)
                    .glass(.circle, interactive: true)
                Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}
