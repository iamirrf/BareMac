import Foundation
import Testing
@testable import BareMacCore

@Suite("Network check")
struct NetworkHealthTests {
    @Test func readsPing() throws {
        let text = """
        PING 1.1.1.1 (1.1.1.1): 56 data bytes

        --- 1.1.1.1 ping statistics ---
        3 packets transmitted, 2 packets received, 33.3% packet loss
        round-trip min/avg/max/stddev = 10.512/12.250/14.001/1.400 ms
        """
        let result = try #require(NetworkDoctor.parsePing(text, host: "1.1.1.1"))
        #expect(abs(result.loss - 0.333) < 0.001)
        #expect(result.averageMilliseconds == 12.25)
    }

    @Test func readsTotalLoss() throws {
        let text = "3 packets transmitted, 0 packets received, 100.0% packet loss"
        let result = try #require(NetworkDoctor.parsePing(text, host: "x"))
        #expect(result.loss == 1)
        #expect(result.averageMilliseconds == nil)
    }

    @Test func readsGateway() {
        let text = "   route to: default\ndestination: default\n       mask: default\n    gateway: 192.168.1.1\n  interface: en0\n"
        #expect(NetworkDoctor.parseGateway(text) == "192.168.1.1")
        #expect(NetworkDoctor.parseGateway("route: writing to routing socket: not in table") == nil)
    }

    @Test func verdictsFollowTheTechniciansOrder() {
        let ok = PingResult(host: "r", loss: 0, averageMilliseconds: 3)
        let dead = PingResult(host: "r", loss: 1, averageMilliseconds: nil)
        let strong = WiFiStatus(interface: "en0", isOn: true, networkName: nil, rssi: -50, noise: -90, transmitRate: 866, band: "5 GHz")
        let weak = WiFiStatus(interface: "en0", isOn: true, networkName: nil, rssi: -82, noise: -90, transmitRate: 6, band: "2.4 GHz")
        let off = WiFiStatus(interface: "en0", isOn: false, networkName: nil, rssi: nil, noise: nil, transmitRate: nil, band: nil)

        #expect(NetworkDoctor.verdict(wifi: off, gateway: nil, router: nil, internet: nil, dnsMilliseconds: nil) == .wifiOff)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: nil, router: nil, internet: nil, dnsMilliseconds: nil) == .notConnected)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: "g", router: dead, internet: dead, dnsMilliseconds: nil) == .routerNotAnswering)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: "g", router: ok, internet: dead, dnsMilliseconds: 20) == .internetNotAnswering)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: "g", router: ok, internet: ok, dnsMilliseconds: nil) == .dnsFailing)
        #expect(NetworkDoctor.verdict(wifi: weak, gateway: "g", router: ok, internet: ok, dnsMilliseconds: 20) == .weakSignal)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: "g", router: ok, internet: ok, dnsMilliseconds: 900) == .dnsSlow)
        #expect(NetworkDoctor.verdict(wifi: strong, gateway: "g", router: ok, internet: ok, dnsMilliseconds: 20) == .good)
    }

    @Test func signalBands() {
        #expect(WiFiStatus.signal(rssi: -45) == .excellent)
        #expect(WiFiStatus.signal(rssi: -60) == .good)
        #expect(WiFiStatus.signal(rssi: -70) == .fair)
        #expect(WiFiStatus.signal(rssi: -85) == .weak)
    }
}
