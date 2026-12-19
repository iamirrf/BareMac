import Foundation
#if canImport(CoreWLAN)
import CoreWLAN
#endif

/// The Wi-Fi link as macOS reports it. macOS hides the network's name unless the app
/// has Location access, so `networkName` is often nil; signal and speed are always there.
public struct WiFiStatus: Sendable, Hashable {
    public enum Signal: String, Sendable {
        case excellent, good, fair, weak, none
    }

    public let interface: String
    public let isOn: Bool
    public let networkName: String?
    /// Received signal strength in dBm (−30 is superb, −80 is barely usable).
    public let rssi: Int?
    public let noise: Int?
    /// The current link rate in megabits per second.
    public let transmitRate: Double?
    public let band: String?

    public init(interface: String, isOn: Bool, networkName: String?, rssi: Int?, noise: Int?, transmitRate: Double?, band: String?) {
        self.interface = interface
        self.isOn = isOn
        self.networkName = networkName
        self.rssi = rssi
        self.noise = noise
        self.transmitRate = transmitRate
        self.band = band
    }

    public var signal: Signal {
        guard isOn, let rssi, rssi < 0 else { return .none }
        return Self.signal(rssi: rssi)
    }

    public static func signal(rssi: Int) -> Signal {
        switch rssi {
        case (-55)...: .excellent
        case (-67)...: .good
        case (-75)...: .fair
        default: .weak
        }
    }

    public static func current() -> WiFiStatus? {
        #if canImport(CoreWLAN)
        guard let wifi = CWWiFiClient.shared().interface(), let name = wifi.interfaceName else { return nil }
        let on = wifi.powerOn()
        let rssi = wifi.rssiValue()
        let associated = on && rssi != 0
        let band: String? = switch wifi.wlanChannel()?.channelBand {
        case .band2GHz: "2.4 GHz"
        case .band5GHz: "5 GHz"
        case .band6GHz: "6 GHz"
        default: nil
        }
        return WiFiStatus(
            interface: name,
            isOn: on,
            networkName: wifi.ssid(),
            rssi: associated ? rssi : nil,
            noise: associated ? wifi.noiseMeasurement() : nil,
            transmitRate: associated ? wifi.transmitRate() : nil,
            band: associated ? band : nil
        )
        #else
        return nil
        #endif
    }
}

/// What a network check found, and the one thing to do about it.
public struct NetworkDiagnosis: Sendable, Hashable {
    public enum Verdict: String, Sendable {
        case good, wifiOff, notConnected, weakSignal, routerNotAnswering, dnsFailing, dnsSlow, internetNotAnswering, unstable
    }

    public let wifi: WiFiStatus?
    public let gateway: String?
    public let router: PingResult?
    public let internet: PingResult?
    /// How long one name lookup took, in milliseconds; nil if it failed.
    public let dnsMilliseconds: Double?
    public let verdict: Verdict
    public let date: Date

    public var headline: String {
        switch verdict {
        case .good: "Your connection looks healthy"
        case .wifiOff: "Wi-Fi is off"
        case .notConnected: "You're not connected to a network"
        case .weakSignal: "The Wi-Fi signal is weak"
        case .routerNotAnswering: "Your router isn't answering"
        case .dnsFailing: "Websites can't be found"
        case .dnsSlow: "Looking up websites is slow"
        case .internetNotAnswering: "The router works, but the internet doesn't"
        case .unstable: "The connection is dropping packets"
        }
    }

    public var advice: String {
        switch verdict {
        case .good: "Nothing to fix. If a site is slow, the problem is probably on its side."
        case .wifiOff: "Turn Wi-Fi on from the menu bar or Control Center."
        case .notConnected: "Pick a network from the Wi-Fi menu, or check the cable."
        case .weakSignal: "Move closer to the router, or away from walls and microwaves. Restarting Wi-Fi can also move you to a better band."
        case .routerNotAnswering: "Restart Wi-Fi first. If that doesn't help, unplug the router for ten seconds."
        case .dnsFailing: "Restart Wi-Fi to get fresh settings from the router. Clearing the DNS cache (Advanced mode) can also help."
        case .dnsSlow: "Clearing the DNS cache often helps. If it keeps happening, your provider's DNS is slow."
        case .internetNotAnswering: "Your Mac and router are fine. The line to your provider is down, so restarting the modem or waiting is the fix."
        case .unstable: "Restart Wi-Fi. If drops continue, move closer to the router."
        }
    }

    public var canBeFixedByRestartingWiFi: Bool {
        [.routerNotAnswering, .dnsFailing, .weakSignal, .unstable].contains(verdict)
    }
}

public struct PingResult: Sendable, Hashable {
    public let host: String
    /// 0...1
    public let loss: Double
    public let averageMilliseconds: Double?
}

/// Checks the connection step by step, the way a technician would: the Wi-Fi link,
/// the router, name lookups, then the internet. It only runs when you ask, and it
/// contacts your router and one public server (1.1.1.1), nothing else.
public enum NetworkDoctor {
    public static let publicHost = "1.1.1.1"
    public static let lookupName = "www.apple.com"

    @concurrent public static func diagnose() async -> NetworkDiagnosis {
        let wifi = WiFiStatus.current()
        let gateway = await defaultGateway()
        async let router: PingResult? = pingIfPresent(gateway)
        async let internet: PingResult? = ping(publicHost)
        async let dns: Double? = lookupMilliseconds(lookupName)
        let (routerResult, internetResult, dnsResult) = await (router, internet, dns)
        let verdict = verdict(wifi: wifi, gateway: gateway, router: routerResult, internet: internetResult, dnsMilliseconds: dnsResult)
        return NetworkDiagnosis(wifi: wifi, gateway: gateway, router: routerResult, internet: internetResult,
                                dnsMilliseconds: dnsResult, verdict: verdict, date: Date())
    }

    /// The rules, in the order a technician checks them. Pure, so it is tested.
    public static func verdict(wifi: WiFiStatus?, gateway: String?, router: PingResult?, internet: PingResult?, dnsMilliseconds: Double?) -> NetworkDiagnosis.Verdict {
        if let wifi, !wifi.isOn, gateway == nil { return .wifiOff }
        guard gateway != nil else { return .notConnected }
        if let router, router.loss >= 1 { return .routerNotAnswering }
        if let internet, internet.loss >= 1 { return .internetNotAnswering }
        if dnsMilliseconds == nil { return .dnsFailing }
        if let wifi, wifi.signal == .weak { return .weakSignal }
        if (router?.loss ?? 0) >= 0.25 || (internet?.loss ?? 0) >= 0.25 { return .unstable }
        if let dnsMilliseconds, dnsMilliseconds > 400 { return .dnsSlow }
        return .good
    }

    static func defaultGateway() async -> String? {
        guard let output = try? await CommandRunner.run("/sbin/route", ["-n", "get", "default"], timeout: .seconds(5)) else { return nil }
        return parseGateway(output.text)
    }

    static func pingIfPresent(_ host: String?) async -> PingResult? {
        guard let host else { return nil }
        return await ping(host)
    }

    static func ping(_ host: String) async -> PingResult? {
        guard let output = try? await CommandRunner.run("/sbin/ping", ["-c", "3", "-t", "5", "-q", host], timeout: .seconds(8)) else { return nil }
        return parsePing(output.text, host: host)
    }

    /// `gateway: 192.168.1.1` in `route -n get default`.
    public static func parseGateway(_ text: String) -> String? {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == "gateway", !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }

    /// Reads `3 packets transmitted, 3 packets received, 0.0% packet loss` and
    /// `round-trip min/avg/max/stddev = 3.1/4.2/5.0/0.7 ms`.
    public static func parsePing(_ text: String, host: String) -> PingResult? {
        var loss: Double?
        var average: Double?
        for line in text.split(separator: "\n") {
            if let range = line.range(of: "% packet loss") {
                let before = line[..<range.lowerBound]
                let number = before.split(whereSeparator: { $0 == " " || $0 == "," }).last.map(String.init)
                loss = number.flatMap(Double.init).map { $0 / 100 }
            }
            if line.contains("min/avg/max"), let equals = line.firstIndex(of: "=") {
                let values = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces).split(separator: "/")
                if values.count >= 2 { average = Double(values[1]) }
            }
        }
        guard let loss else { return nil }
        return PingResult(host: host, loss: loss, averageMilliseconds: average)
    }

    /// One name lookup, timed. Runs on a detached thread because the call blocks.
    static func lookupMilliseconds(_ name: String) async -> Double? {
        await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                let start = ContinuousClock.now
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                hints.ai_socktype = SOCK_STREAM
                var result: UnsafeMutablePointer<addrinfo>?
                let status = getaddrinfo(name, nil, &hints, &result)
                let elapsed = ContinuousClock.now - start
                if let result { freeaddrinfo(result) }
                let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
                continuation.resume(returning: status == 0 ? ms : nil)
            }
        }
    }
}

/// Power facts beyond the battery itself.
public enum PowerState {
    public static var isLowPowerModeOn: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
}
