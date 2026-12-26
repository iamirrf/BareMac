import AppKit
import BareMacCore
import SwiftUI

/// The menu bar panel, a small version of the window: one line on how the Mac is,
/// one clear action, four live gauges, the network, and a row of one-tap fixes.
/// It samples every two seconds only while it is open.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let monitor = model.monitor
        let status = CheckupStatus.compute(model: model)
        VStack(alignment: .leading, spacing: 10) {
            header(status).padding(.bottom, 4)
            primaryCard
            HStack(spacing: 10) {
                RingTile(title: "Storage", fraction: usedDisk, value: model.disk.map { Format.bytes($0.availableForImportantUsageBytes) } ?? "—",
                         caption: "free", warning: usedDisk > 0.9 ? Neutral.clay : nil) { show(.overview) }
                RingTile(title: "Memory", fraction: monitor.memory?.usedFraction ?? 0, value: monitor.memory.map { Format.percent($0.usedFraction) } ?? "—",
                         caption: monitor.memory.map { pressureWord($0.pressure) } ?? "Reading…",
                         warning: monitor.memory.flatMap { MemoryView.ringColor($0.pressure) }) { show(.memory) }
            }
            HStack(spacing: 10) {
                RingTile(title: "Processor", fraction: min(1, monitor.cpuLoad ?? 0), value: monitor.cpuLoad.map { Format.percent($0) } ?? "—",
                         caption: thermalWord(monitor.thermalState)) { show(.memory) }
                batteryTile(monitor)
            }
            networkTile(monitor)
            quickActions.padding(.top, 6)
            footer.padding(.top, 2)
        }
        .padding(16)
        .frame(width: 352)
        .foregroundStyle(Neutral.ivory)
        .tint(Neutral.gold)
        .background { SmallBackdrop() }
        .preferredColorScheme(.dark)
        .onAppear {
            model.monitor.attach()
            model.refreshDisk()
        }
        .onDisappear { model.monitor.detach() }
    }

    // MARK: Parts

    private func header(_ status: CheckupStatus) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("BareMac").font(.system(size: 15, weight: .semibold))
                Text(status.headline).font(.system(size: 12)).foregroundStyle(Neutral.ivory.opacity(0.6)).lineLimit(1)
            }
            Spacer()
            SettingsLink {
                Image(systemName: "gearshape").font(.system(size: 15, weight: .light)).frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(QuietStyle())
            .foregroundStyle(Neutral.ivory.opacity(0.72))
            .help("Settings")
            .accessibilityLabel("Settings")
        }
    }

    /// The one thing worth doing, with its object, like a tile in the window.
    private var primaryCard: some View {
        let bytes = model.suggestedBytes
        return HStack(spacing: 14) {
            TileArt(name: bytes > 0 ? "cleanup" : "protection")
                .frame(width: 54, height: 58)
                .shadow(color: .black.opacity(0.5), radius: 8, y: 6)
                .background {
                    Circle().fill(RadialGradient(colors: [Neutral.amber.opacity(0.26), Neutral.amber.opacity(0)], center: .center, startRadius: 0, endRadius: 62)).frame(width: 124, height: 124)
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(bytes > 0 ? Format.bytes(bytes) : "All clean").font(.system(size: 24, weight: .light)).monospacedDigit().contentTransition(.numericText())
                Text(bytes > 0 ? "can go" : model.isScanning(.checkup) ? "Checking now" : "Nothing to clean").font(.system(size: 12)).foregroundStyle(Neutral.ivory.opacity(0.6))
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            if bytes > 0 {
                Button("Review") {
                    show(.checkup)
                    model.requestClean(.checkup)
                }
                .goldButton()
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity)
        .card(18)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func batteryTile(_ monitor: SystemMonitor) -> some View {
        guard let battery = monitor.battery else {
            return RingTile(title: "Power", fraction: 1, value: "On", caption: "No battery") { show(.battery) }
        }
        let caption = battery.isCharging ? "Charging" : (battery.isPluggedIn ? "On power" : (monitor.lowPowerMode ? "Low Power" : "On battery"))
        return RingTile(title: "Battery", fraction: Double(battery.percent) / 100, value: "\(battery.percent)%", caption: caption,
                        warning: battery.percent <= 20 && !battery.isCharging ? Neutral.ochre : nil) { show(.battery) }
    }

    private func networkTile(_ monitor: SystemMonitor) -> some View {
        Button { show(.network) } label: {
            HStack(spacing: 12) {
                SignalBars(signal: monitor.wifi?.signal ?? .none).frame(width: 26, height: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Network").font(.system(size: 12, weight: .medium)).foregroundStyle(Neutral.ivory.opacity(0.6))
                    Text(wifiWord(monitor.wifi)).font(.system(size: 15)).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Label(rate(monitor.downloadPerSecond), systemImage: "arrow.down")
                    Label(rate(monitor.uploadPerSecond), systemImage: "arrow.up")
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(Neutral.ivory.opacity(0.6))
                .labelStyle(TrailingIconLabel())
            }
            .padding(14)
            .hoverCard(18)
        }
        .buttonStyle(QuietStyle())
        .accessibilityHint("Opens Network")
    }

    private var quickActions: some View {
        let store = model.network
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                QuickAction(symbol: "trash", title: "Clean") { show(.systemJunk) }
                QuickAction(symbol: "memorychip", title: "Free Memory") { show(.memory) }
                QuickAction(symbol: store.isChecking ? "ellipsis" : "wifi", title: store.isChecking ? "Checking" : "Check Wi-Fi") { store.check() }
                QuickAction(symbol: "battery.75percent", title: "Battery") { show(.battery) }
            }
            if let diagnosis = store.diagnosis, !store.isChecking {
                HStack(spacing: 10) {
                    Image(systemName: diagnosis.verdict == .good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(diagnosis.verdict == .good ? Neutral.gold : Neutral.ochre)
                    Text(diagnosis.headline).font(.caption).lineLimit(2)
                    Spacer(minLength: 4)
                    if diagnosis.canBeFixedByRestartingWiFi, let task = MaintenanceTask.all().first(where: { $0.id == .restartWiFi }) {
                        Button(model.maintenance.running == .restartWiFi ? "Restarting…" : "Restart Wi-Fi") {
                            model.maintenance.perform(task, log: model.maintenanceLog)
                        }
                        .clearButton()
                        .disabled(model.maintenance.running != nil)
                        .help("Turns Wi-Fi off and on. You're offline for about five seconds.")
                    }
                }
                .padding(12)
                .card(14)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button { show(nil) } label: { Text("Open BareMac").padding(4).contentShape(Rectangle()) }
                .foregroundStyle(Neutral.gold)
            Spacer()
            Button { NSApplication.shared.terminate(nil) } label: { Text("Quit").padding(4).contentShape(Rectangle()) }
                .foregroundStyle(Neutral.ivory.opacity(0.5))
                .help("Quit BareMac")
                .accessibilityLabel("Quit BareMac")
        }
        .buttonStyle(QuietStyle())
        .font(.system(size: 13, weight: .medium))
    }

    // MARK: Helpers

    private func show(_ module: Module?) {
        if let module { model.review(module) }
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

/// A small gold gauge, a light number and one word.
private struct RingTile: View {
    let title: String
    let fraction: Double
    let value: String
    let caption: String
    /// Only when something is wrong. Otherwise the ring is gold.
    var warning: Color?
    let action: () -> Void

    var body: some View {
        let turn = max(0.001, min(1, fraction))
        Button(action: action) {
            HStack(spacing: 11) {
                ZStack {
                    Circle().stroke(Neutral.ivory.opacity(0.10), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: turn)
                        .stroke(warning.map(AnyShapeStyle.init) ?? AnyShapeStyle(AngularGradient(colors: [Neutral.bronze, Neutral.gold, Neutral.champagne], center: .center, startAngle: .zero, endAngle: .degrees(360 * turn))),
                                style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: (warning ?? Neutral.amber).opacity(0.45), radius: 4)
                        .animation(.smooth(duration: 0.7), value: turn)
                }
                .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Neutral.ivory.opacity(0.6))
                    Text(value).font(.system(size: 20, weight: .light)).monospacedDigit().contentTransition(.numericText()).minimumScaleFactor(0.7)
                    Text(caption).font(.system(size: 11)).foregroundStyle(Neutral.ivory.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hoverCard(18)
        }
        .buttonStyle(QuietStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(title) in BareMac")
    }
}

/// A round button with its name underneath. It turns gold under the pointer.
private struct QuickAction: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(hovering ? Neutral.ink : Neutral.ivory)
                    .frame(width: 44, height: 44)
                    .background { if hovering { Color.clear.goldGlass(.circle, glow: 0.4) } }
                    .card(22, isLit: hovering)
                Text(title).font(.system(size: 11)).foregroundStyle(Neutral.ivory.opacity(hovering ? 1 : 0.6)).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietStyle())
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.25), value: hovering)
    }
}

/// A card that lights up under the pointer.
private struct HoverCard: ViewModifier {
    let radius: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .card(radius, isLit: hovering)
            .onHover { hovering = $0 }
            .animation(.smooth(duration: 0.25), value: hovering)
    }
}

private extension View {
    func hoverCard(_ radius: CGFloat) -> some View { modifier(HoverCard(radius: radius)) }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}
