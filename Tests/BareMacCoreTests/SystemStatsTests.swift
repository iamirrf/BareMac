import Foundation
import Testing
@testable import BareMacCore

@Suite("Live system numbers")
struct SystemStatsTests {
    @Test("Memory numbers add up and match the installed memory")
    func memory() throws {
        let memory = try #require(MemoryStats.current())
        #expect(memory.total == ProcessInfo.processInfo.physicalMemory.asInt64)
        #expect(memory.used > 0 && memory.used <= memory.total)
        #expect(memory.free >= 0 && memory.swapUsed >= 0)
        #expect((0...1).contains(memory.usedFraction))
    }

    @Test("Processor load between two readings is a fraction")
    func cpu() async throws {
        let first = try #require(CPUTicks.current())
        try await Task.sleep(for: .milliseconds(200))
        let second = try #require(CPUTicks.current())
        #expect((0...1).contains(second.load(since: first)))
    }

    @Test("Network counters only grow")
    func network() throws {
        let first = try #require(NetworkCounters.current())
        let second = try #require(NetworkCounters.current())
        #expect(second.received >= first.received && second.sent >= first.sent)
    }

    @Test("This test process shows up with its memory")
    func processes() {
        let usage = ProcessUsage.byApp()
        let me = usage.first { $0.pids.contains(getpid()) }
        #expect(me != nil)
        #expect((me?.memory ?? 0) > 0)
    }

    @Test("Helpers inside an app count for the app")
    func owner() {
        let helper = "/Applications/Slack.app/Contents/Frameworks/Slack Helper.app/Contents/MacOS/Slack Helper"
        let result = ProcessUsage.owner(of: helper)
        #expect(result.key == "/Applications/Slack.app")
        #expect(result.name == "Slack")
        #expect(ProcessUsage.owner(of: "/usr/bin/swift").name == "swift")
    }

    @Test("Uptime is positive")
    func uptime() {
        #expect((MachineInfo.uptime() ?? 0) > 0)
    }
}

private extension UInt64 {
    var asInt64: Int64 { Int64(clamping: self) }
}
