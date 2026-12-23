import AppKit
import BareMacCore
import Foundation
import Observation

/// Live memory, processor, battery and network numbers for the Memory module and the
/// menu bar panel. It samples only while one of them is on screen, so BareMac uses no
/// processor time when nobody is looking.
@MainActor @Observable
final class SystemMonitor {
    struct Point: Identifiable, Hashable {
        var id: Date { date }
        let date: Date
        let memoryUsed: Double
        let cpu: Double
    }

    struct AppRow: Identifiable, Hashable {
        var id: String { key }
        let key: String
        let name: String
        let bundleURL: URL?
        let pids: [pid_t]
        let memory: Int64
        /// Share of one processor core, 0...cores.
        let cpu: Double
    }

    private(set) var memory: MemoryStats?
    private(set) var cpuLoad: Double?
    private(set) var downloadPerSecond: Double?
    private(set) var uploadPerSecond: Double?
    private(set) var battery: BatteryStats?
    private(set) var uptime: TimeInterval?
    private(set) var thermalState: ProcessInfo.ThermalState = .nominal
    private(set) var wifi: WiFiStatus?
    private(set) var lowPowerMode = PowerState.isLowPowerModeOn
    private(set) var apps: [AppRow] = []
    private(set) var history: [Point] = []
    private(set) var lastSample: Date?

    static let interval: Duration = .seconds(2)
    static let historyLength = 300

    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var previousTicks: CPUTicks?
    @ObservationIgnored private var previousNetwork: (NetworkCounters, Date)?
    @ObservationIgnored private var previousCPUTimes: [String: UInt64] = [:]
    @ObservationIgnored private var previousAppSample: Date?
    @ObservationIgnored private var tick = 0

    /// On while numbers are shown in the menu bar. Those samples skip the app list and
    /// Wi-Fi, the two slow readings, so leaving them on all day stays cheap.
    @ObservationIgnored var showsNumbers = false {
        didSet {
            guard showsNumbers != oldValue else { return }
            if showsNumbers { startLoop() } else { stopLoopIfUnused() }
        }
    }

    /// A screen that shows live numbers calls this when it appears…
    func attach() {
        viewers += 1
        if viewers == 1, loop != nil { Task { await sample() } }
        startLoop()
    }

    private func startLoop() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.beat()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    /// …and this when it disappears. The last one to leave stops the sampling.
    func detach() {
        viewers = max(0, viewers - 1)
        stopLoopIfUnused()
    }

    private func stopLoopIfUnused() {
        guard viewers == 0, !showsNumbers else { return }
        loop?.cancel()
        loop = nil
    }

    private struct Reading: Sendable {
        let memory: MemoryStats?
        let ticks: CPUTicks?
        let network: NetworkCounters?
        let battery: BatteryStats?
        let uptime: TimeInterval?
        let apps: [AppUsage]?
        let wifi: WiFiStatus?
        let isWatched: Bool
    }

    /// With no screen open, only the menu bar numbers need feeding.
    private func beat() async { await sample(isWatched: viewers > 0) }

    /// A full reading, unless only the menu bar is asking.
    func sample(isWatched: Bool = true) async {
        let includeApps = isWatched && tick % 2 == 0
        tick += 1
        let reading = await Task.detached(priority: .utility) {
            Reading(
                memory: MemoryStats.current(),
                ticks: CPUTicks.current(),
                network: NetworkCounters.current(),
                battery: BatteryStats.current(),
                uptime: MachineInfo.uptime(),
                apps: includeApps ? ProcessUsage.byApp() : nil,
                wifi: isWatched ? WiFiStatus.current() : nil,
                isWatched: isWatched
            )
        }.value
        apply(reading, at: Date())
    }

    private func apply(_ reading: Reading, at now: Date) {
        memory = reading.memory
        battery = reading.battery
        uptime = reading.uptime
        thermalState = MachineInfo.thermalState
        if reading.isWatched { wifi = reading.wifi }
        lowPowerMode = PowerState.isLowPowerModeOn

        if let ticks = reading.ticks {
            if let previousTicks { cpuLoad = ticks.load(since: previousTicks) }
            previousTicks = ticks
        }
        if let network = reading.network {
            if case let (previous, date)? = previousNetwork,
               network.received >= previous.received, network.sent >= previous.sent {
                let seconds = max(now.timeIntervalSince(date), 0.001)
                downloadPerSecond = Double(network.received - previous.received) / seconds
                uploadPerSecond = Double(network.sent - previous.sent) / seconds
            }
            previousNetwork = (network, now)
        }
        if let usage = reading.apps {
            let seconds = previousAppSample.map { max(now.timeIntervalSince($0), 0.001) }
            var times: [String: UInt64] = [:]
            apps = usage.map { app in
                times[app.key] = app.cpuTime
                var cpu = 0.0
                if let seconds, let before = previousCPUTimes[app.key], app.cpuTime >= before {
                    cpu = Double(app.cpuTime - before) / 1_000_000_000 / seconds
                }
                return AppRow(key: app.key, name: app.name, bundleURL: app.bundleURL, pids: app.pids, memory: app.memory, cpu: cpu)
            }
            .sorted { $0.memory > $1.memory }
            previousCPUTimes = times
            previousAppSample = now
        }
        if let memory {
            history.append(Point(date: now, memoryUsed: memory.usedFraction, cpu: cpuLoad ?? 0))
            if history.count > Self.historyLength { history.removeFirst(history.count - Self.historyLength) }
        }
        lastSample = now
    }

    // MARK: Actions

    /// The running app behind a row, if it is a regular app BareMac may ask to quit.
    func runningApplication(for row: AppRow) -> NSRunningApplication? {
        guard let url = row.bundleURL, let identifier = Bundle(url: url)?.bundleIdentifier else { return nil }
        if identifier == Bundle.main.bundleIdentifier { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first
    }

    /// Asks the app to quit, the same as choosing Quit in it. It may ask to save work.
    func quit(_ row: AppRow) {
        runningApplication(for: row)?.terminate()
    }

    /// The apps using the most processor right now: what drains the battery.
    var energyHogs: [AppRow] {
        apps.filter { $0.cpu >= 0.05 }.sorted { $0.cpu > $1.cpu }
    }

    /// Ends the app at once. Unsaved work in it is lost; the caller confirms first.
    func forceQuit(_ row: AppRow) {
        runningApplication(for: row)?.forceTerminate()
    }
}
