import Testing
@testable import SJStatsCore

@Suite("内存口径计算")
struct MemoryCalculatorTests {
    private let page: UInt64 = 16_384

    @Test("App = internal - purgeable，已用 = App + 联动 + 已压缩")
    func computesBreakdown() {
        let raw = RawMemoryCounters(
            pageSize: page,
            internalPages: 1_000,
            purgeablePages: 200,
            wiredPages: 300,
            compressorPages: 100,
            totalBytes: 4_000 * page,
            pressureLevel: 1,
            freePercent: 81
        )
        let usage = MemoryCalculator.usage(from: raw)
        #expect(usage.app == 800 * page)
        #expect(usage.wired == 300 * page)
        #expect(usage.compressed == 100 * page)
        #expect(usage.used == 1_200 * page)
        #expect(usage.available == 2_800 * page)
        #expect(usage.usedRatio == 0.3)
        #expect(usage.pressureLevel == .normal)
        #expect(abs(usage.pressure - 0.19) < 0.0001)
    }

    @Test("purgeable 大于 internal 时 App 不会下溢")
    func noUnderflow() {
        let raw = RawMemoryCounters(
            pageSize: page, internalPages: 10, purgeablePages: 50, wiredPages: 0,
            compressorPages: 0, totalBytes: 100 * page, pressureLevel: 4, freePercent: 120
        )
        let usage = MemoryCalculator.usage(from: raw)
        #expect(usage.app == 0)
        #expect(usage.pressureLevel == .critical)
        #expect(usage.pressure == 0)
    }

    @Test("交换用量原样带出")
    func passesSwapThrough() {
        let raw = RawMemoryCounters(
            pageSize: page, internalPages: 0, purgeablePages: 0, wiredPages: 0,
            compressorPages: 0, totalBytes: 100 * page, pressureLevel: 1, freePercent: 80,
            swapUsed: 3_000, swapTotal: 4_000
        )
        let usage = MemoryCalculator.usage(from: raw)
        #expect(usage.swapUsed == 3_000)
        #expect(usage.swapTotal == 4_000)
    }

    @Test("已用超过总量时被截断")
    func clampsUsed() {
        let usage = MemoryUsage(
            total: 100, app: 80, wired: 30, compressed: 10, pressureLevel: .warning, pressure: 0.5
        )
        #expect(usage.used == 100)
        #expect(usage.available == 0)
    }
}
