import Darwin
import Foundation
import IOKit
import IOKit.ps

// Live numbers about memory, processor, battery and network, read straight from the
// kernel and IOKit. Every function here only reads; nothing changes and nothing
// leaves the Mac. Each read takes well under a millisecond, so the menu bar monitor
// can sample every few seconds without costing anything noticeable.

// MARK: - Memory

public struct MemoryStats: Sendable, Hashable {
    /// How hard macOS is working to find memory, in Apple's own three levels.
    public enum Pressure: String, Sendable, Hashable, Comparable {
        case normal, warning, critical

        public static func < (lhs: Pressure, rhs: Pressure) -> Bool {
            let order: [Pressure] = [.normal, .warning, .critical]
            return order.firstIndex(of: lhs)! < order.firstIndex(of: rhs)!
        }
    }

    public let total: Int64
    /// Memory apps are using, as Activity Monitor counts it.
    public let app: Int64
    public let wired: Int64
    public let compressed: Int64
    /// Recently used files macOS keeps in memory; given back instantly when apps need it.
    public let cached: Int64
    public let free: Int64
    public let swapUsed: Int64
    public let swapTotal: Int64
    public let pressure: Pressure

    /// App + wired + compressed, the number Activity Monitor calls "Memory Used".
    public var used: Int64 { app + wired + compressed }
    public var usedFraction: Double { total > 0 ? min(1, Double(used) / Double(total)) : 0 }

    public init(total: Int64, app: Int64, wired: Int64, compressed: Int64, cached: Int64, free: Int64,
                swapUsed: Int64, swapTotal: Int64, pressure: Pressure) {
        self.total = total
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.free = free
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.pressure = pressure
    }

    public static func current() -> MemoryStats? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Int64(getpagesize())
        let total = Sysctl.int64("hw.memsize") ?? 0
        let purgeable = Int64(stats.purgeable_count) * page
        let app = max(0, Int64(stats.internal_page_count) * page - purgeable)
        let swap = Sysctl.swapUsage()
        return MemoryStats(
            total: total,
            app: app,
            wired: Int64(stats.wire_count) * page,
            compressed: Int64(stats.compressor_page_count) * page,
            cached: Int64(stats.external_page_count) * page + purgeable,
            free: Int64(stats.free_count) * page,
            swapUsed: swap.used,
            swapTotal: swap.total,
            pressure: pressureLevel()
        )
    }

    public static func pressureLevel() -> Pressure {
        switch Sysctl.int64("kern.memorystatus_vm_pressure_level") ?? 1 {
        case 4: .critical
        case 2: .warning
        default: .normal
        }
    }
}

// MARK: - Processor

/// Total processor ticks so far. Two readings give the load in between.
public struct CPUTicks: Sendable, Hashable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public static func current() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return CPUTicks(user: UInt64(ticks.0), system: UInt64(ticks.1), idle: UInt64(ticks.2), nice: UInt64(ticks.3))
    }

    /// Share of time the processor was busy between `earlier` and `self`, 0...1.
    public func load(since earlier: CPUTicks) -> Double {
        let busy = Double((user &- earlier.user) &+ (system &- earlier.system) &+ (nice &- earlier.nice))
        let idleDelta = Double(idle &- earlier.idle)
        let total = busy + idleDelta
        return total > 0 ? busy / total : 0
    }
}

// MARK: - Processes

/// Memory and processor time of one running app, its helpers rolled in.
public struct AppUsage: Sendable, Hashable, Identifiable {
    public var id: String { key }
    /// The outermost app bundle path, or the process name for programs outside apps.
    public let key: String
    public let name: String
    public let bundleURL: URL?
    public let pids: [pid_t]
    /// Physical footprint, the number Activity Monitor shows in its Memory column.
    public let memory: Int64
    /// Total processor time used so far, in nanoseconds.
    public let cpuTime: UInt64
}

public enum ProcessUsage {
    /// Every process this user can read, grouped by app. Processes of other users
    /// (root, system daemons) are skipped: macOS doesn't let an app read them.
    public static func byApp() -> [AppUsage] {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let numer = UInt64(max(timebase.numer, 1)), denom = UInt64(max(timebase.denom, 1))

        struct Accumulator { var name: String; var url: URL?; var pids: [pid_t] = []; var memory: Int64 = 0; var cpu: UInt64 = 0 }
        var groups: [String: Accumulator] = [:]
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))

        for pid in allPIDs() where pid > 0 {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { continue }
            let length = pathBuffer.withUnsafeMutableBufferPointer { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
            guard length > 0 else { continue }
            let path = pathBuffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            let (key, name, url) = owner(of: path)
            var entry = groups[key] ?? Accumulator(name: name, url: url)
            entry.pids.append(pid)
            entry.memory += Int64(info.ri_phys_footprint)
            entry.cpu &+= (info.ri_user_time &+ info.ri_system_time) &* numer / denom
            groups[key] = entry
        }
        return groups.map { key, value in
            AppUsage(key: key, name: value.name, bundleURL: value.url, pids: value.pids, memory: value.memory, cpuTime: value.cpu)
        }
    }

    static func allPIDs() -> [pid_t] {
        let estimated = proc_listallpids(nil, 0)
        guard estimated > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimated) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        return Array(pids.prefix(Int(count)))
    }

    /// The outermost `.app` along an executable path names the app; helpers count for it.
    static func owner(of executablePath: String) -> (key: String, name: String, url: URL?) {
        if let range = executablePath.range(of: ".app/") {
            let bundlePath = String(executablePath[..<range.lowerBound]) + ".app"
            let url = URL(filePath: bundlePath, directoryHint: .isDirectory)
            // The folder name, without reading Info.plist: this runs for every process
            // on every sample, so it stays a string operation.
            return (bundlePath, url.deletingPathExtension().lastPathComponent, url)
        }
        let name = (executablePath as NSString).lastPathComponent
        return (executablePath, name, nil)
    }
}

// MARK: - Battery

public struct BatteryStats: Sendable, Hashable {
    public let percent: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    /// Minutes left on battery or until full, when macOS has an estimate.
    public let minutesRemaining: Int?
    public let cycleCount: Int?
    /// Full charge capacity today compared with when new, 0...1.
    public let health: Double?
    public let temperatureCelsius: Double?

    public static func current() -> BatteryStats? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }
            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(description[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let minutes = (charging ? description[kIOPSTimeToFullChargeKey] : description[kIOPSTimeToEmptyKey]) as? Int
            let registry = smartBattery()
            let health = health(in: registry)
            let temperature = registryValue("Temperature", in: registry).map { Double($0) / 100 }
            return BatteryStats(
                percent: Int((Double(current) / Double(maximum) * 100).rounded()),
                isCharging: charging, isPluggedIn: plugged,
                minutesRemaining: (minutes ?? -1) > 0 ? minutes : nil,
                cycleCount: registry["CycleCount"] as? Int,
                health: health, temperatureCelsius: temperature
            )
        }
        return nil
    }

    /// Full charge capacity today compared with when new, 0...1.
    static func health(in registry: [String: Any]) -> Double? {
        guard let design = registryValue("DesignCapacity", in: registry), design > 0 else { return nil }
        let full = registryValue("NominalChargeCapacity", in: registry) ?? registryValue("AppleRawMaxCapacity", in: registry)
        return full.map { min(1.0, Double($0) / Double(design)) }
    }

    /// Older systems keep battery readings at the top level; newer ones keep them
    /// one level down, inside `BatteryData`.
    private static func registryValue(_ key: String, in registry: [String: Any]) -> Int? {
        (registry[key] as? Int) ?? ((registry["BatteryData"] as? [String: Any])?[key] as? Int)
    }

    static func smartBattery() -> [String: Any] {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return [:] }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return [:] }
        return properties?.takeRetainedValue() as? [String: Any] ?? [:]
    }
}

// MARK: - Network

/// Bytes received and sent on every network interface except loopback, since startup.
/// Read from the interface counters; BareMac itself never opens a connection.
public struct NetworkCounters: Sendable, Hashable {
    public let received: UInt64
    public let sent: UInt64

    public static func current() -> NetworkCounters? {
        // CTL_NET, PF_ROUTE (17), NET_RT_IFLIST2 (6): interface list with 64-bit counters.
        var mib: [Int32] = [CTL_NET, 17, 0, 0, 6, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }
        var received: UInt64 = 0, sent: UInt64 = 0
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let size = Int(header.ifm_msglen)
                guard size > 0 else { break }
                if header.ifm_type == 0x12 /* RTM_IFINFO2 */, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    if message.ifm_flags & IFF_LOOPBACK == 0 {
                        received &+= message.ifm_data.ifi_ibytes
                        sent &+= message.ifm_data.ifi_obytes
                    }
                }
                offset += size
            }
        }
        return NetworkCounters(received: received, sent: sent)
    }
}

// MARK: - Uptime and heat

public enum MachineInfo {
    public static func uptime(now: Date = Date()) -> TimeInterval? {
        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 else { return nil }
        return now.timeIntervalSince1970 - Double(boot.tv_sec)
    }

    /// macOS's own summary of how hot the Mac is running.
    public static var thermalState: ProcessInfo.ThermalState { ProcessInfo.processInfo.thermalState }

    public static var processorCount: Int { ProcessInfo.processInfo.activeProcessorCount }
}

// MARK: - sysctl

enum Sysctl {
    static func int64(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            switch size {
            case 4: return Int64(Int32(truncatingIfNeeded: value))
            default: return value
            }
        }
        return nil
    }

    static func swapUsage() -> (used: Int64, total: Int64) {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return (0, 0) }
        return (Int64(usage.xsu_used), Int64(usage.xsu_total))
    }
}
