import AppKit
import BareMacCore
import SwiftUI

/// The menu bar panel: live tiles for storage, memory, processor, battery and network.
/// It samples every two seconds only while it is open.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let monitor = model.monitor
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("BareMac").font(.headline)
                Spacer()
                if let uptime = monitor.uptime {
                    Text("Up \(Format.duration(uptime))").font(.caption).foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                storageTile
                memoryTile(monitor)
                Tile(symbol: "cpu", title: "Processor", tint: .pink,
                     value: monitor.cpuLoad.map { Format.percent($0) } ?? "—",
                     detail: thermalText(monitor.thermalState))
                batteryTile(monitor)
                Tile(symbol: "arrow.down.circle", title: "Download", tint: .teal,
                     value: monitor.downloadPerSecond.map { Format.bytes(Int64($0)) + "/s" } ?? "—", detail: "All networks")
                Tile(symbol: "arrow.up.circle", title: "Upload", tint: .indigo,
                     value: monitor.uploadPerSecond.map { Format.bytes(Int64($0)) + "/s" } ?? "—", detail: "All networks")
            }
            if !monitor.apps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Using the most memory").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(monitor.apps.prefix(3)) { row in
                        HStack {
                            Text(row.name).lineLimit(1)
                            Spacer()
                            Text(Format.bytes(row.memory)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
                .padding(12)
                .glass(.rounded(14))
            }
            HStack {
                Button("Open BareMac") {
                    openWindow(id: "main")
                    NSApplication.shared.activate()
                }
                .prominentButton()
                Spacer()
                Button("Memory") {
                    model.selection = .memory
                    openWindow(id: "main")
                    NSApplication.shared.activate()
                }
                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("Quit BareMac")
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            model.monitor.attach()
            model.refreshDisk()
        }
        .onDisappear { model.monitor.detach() }
    }

    private var storageTile: some View {
        let disk = model.disk
        return Tile(
            symbol: "internaldrive", title: "Storage", tint: .blue,
            value: disk.map { Format.bytes($0.availableBytes) } ?? "—",
            detail: disk.map { "free of \(Format.bytes($0.totalBytes))" } ?? "Measuring…"
        )
    }

    private func memoryTile(_ monitor: SystemMonitor) -> some View {
        let memory = monitor.memory
        return Tile(
            symbol: "memorychip", title: "Memory", tint: memory.map { MemoryView.pressureColor($0.pressure) } ?? .green,
            value: memory.map { Format.percent($0.usedFraction) } ?? "—",
            detail: memory.map { "\($0.pressure.rawValue.capitalized) pressure" } ?? "Reading…"
        )
    }

    private func batteryTile(_ monitor: SystemMonitor) -> some View {
        guard let battery = monitor.battery else {
            return Tile(symbol: "powerplug", title: "Power", tint: .green, value: "Plugged in", detail: "No battery")
        }
        var detail = battery.isCharging ? "Charging" : (battery.isPluggedIn ? "On power" : "On battery")
        if let health = battery.health { detail += " · health \(Format.percent(health))" }
        return Tile(
            symbol: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent", title: "Battery", tint: .green,
            value: "\(battery.percent)%", detail: detail
        )
    }

    private func thermalText(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "Running cool"
        case .fair: "A little warm"
        case .serious: "Hot, slowing down"
        case .critical: "Very hot"
        @unknown default: "—"
        }
    }
}

private struct Tile: View {
    let symbol: String
    let title: String
    let tint: Color
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .glass(.rounded(14), tint: tint)
        .accessibilityElement(children: .combine)
    }
}
