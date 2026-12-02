import Testing
@testable import SJStatsCore

@Suite("速率计算")
struct RateCalculatorTests {
    @Test("按接口差值求和并除以时间间隔")
    func sumsInterfaces() {
        let previous = ["en0": ByteCounters(received: 1_000, sent: 500), "en1": ByteCounters(received: 0, sent: 0)]
        let current = ["en0": ByteCounters(received: 3_000, sent: 1_500), "en1": ByteCounters(received: 2_000, sent: 0)]
        let delta = RateCalculator.delta(previous: previous, current: current)
        #expect(delta == ByteCounters(received: 4_000, sent: 1_000))
        #expect(RateCalculator.perSecond(4_000, interval: 2) == 2_000)
    }

    @Test("计数器回绕或网卡重置时该接口差值记为 0")
    func ignoresReset() {
        let previous = ["en0": ByteCounters(received: 9_000, sent: 100)]
        let current = ["en0": ByteCounters(received: 10, sent: 300)]
        #expect(RateCalculator.delta(previous: previous, current: current) == ByteCounters(received: 0, sent: 200))
    }

    @Test("新出现的接口第一轮不计入")
    func newInterfaceSkipped() {
        let current = ["en5": ByteCounters(received: 1_000_000, sent: 1_000_000)]
        #expect(RateCalculator.delta(previous: [:], current: current) == ByteCounters(received: 0, sent: 0))
    }

    @Test("时间间隔非正时速率为 0")
    func zeroInterval() {
        #expect(RateCalculator.perSecond(1_000, interval: 0) == 0)
    }

    @Test("仅统计物理接口，排除回环、隧道和网桥")
    func interfaceFilter() {
        #expect(NetworkInterfaceFilter.isPhysical("en0"))
        #expect(NetworkInterfaceFilter.isPhysical("en12"))
        #expect(NetworkInterfaceFilter.isPhysical("pdp_ip0"))
        #expect(!NetworkInterfaceFilter.isPhysical("lo0"))
        #expect(!NetworkInterfaceFilter.isPhysical("utun3"))
        #expect(!NetworkInterfaceFilter.isPhysical("bridge0"))
        #expect(!NetworkInterfaceFilter.isPhysical("awdl0"))
    }
}
