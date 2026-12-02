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

@Suite("内存优化建议")
struct MemoryAdvisorTests {
    private func memory(_ level: MemoryPressureLevel, swap: UInt64 = 0) -> MemoryUsage {
        MemoryUsage(total: 1_000, app: 500, wired: 100, compressed: 50, pressureLevel: level, pressure: 0.3,
                    swapUsed: swap, swapTotal: swap)
    }

    @Test("文件缓存与可清除内存原样带出")
    func cacheFigures() {
        let raw = RawMemoryCounters(
            pageSize: 10, internalPages: 100, purgeablePages: 7, wiredPages: 0, compressorPages: 0,
            totalBytes: 10_000, pressureLevel: 1, freePercent: 80, externalPages: 30
        )
        let usage = MemoryCalculator.usage(from: raw)
        #expect(usage.fileCache == 300)
        #expect(usage.purgeable == 70)
    }

    @Test("按内存压力与交换给出结论", arguments: [
        (MemoryPressureLevel.normal, UInt64(0), MemoryVerdict.relaxed),
        (.normal, 50, .relaxed),
        (.normal, 200, .swapping),
        (.warning, 0, .warning),
        (.critical, 0, .critical),
    ])
    func verdict(level: MemoryPressureLevel, swap: UInt64, expected: MemoryVerdict) {
        #expect(MemoryAdvisor.assess(memory(level, swap: swap)).verdict == expected)
    }

    @Test("结论文字随语言切换")
    func localized() {
        Localizer.$override.withValue(.english) {
            #expect(MemoryAdvisor.assess(memory(.critical)).title == "Memory is critically low")
        }
    }

    private func group(
        _ name: String, memory: UInt64?, category: ProcessCategory = .app, appPid: Int32? = 100,
        bundle: String? = "/Applications/X.app", currentUser: Bool = true
    ) -> ProcessGroup {
        let entry = ProcessEntry(
            key: ProcessKey(pid: appPid ?? 9, startTime: 1), name: name, path: nil, cpu: nil, memory: memory,
            isCurrentUser: currentUser
        )
        return ProcessGroup(id: name, name: name, bundlePath: bundle, category: category, processes: [entry], appPid: appPid)
    }

    @Test("可退出的应用：本用户的前台应用，按内存降序，排除自身、系统核心服务与命令行")
    func candidates() {
        let groups = [
            group("Small", memory: 100, appPid: 10),
            group("Big", memory: 900, appPid: 11),
            group("Self", memory: 5_000, appPid: 42),
            group("Finder", memory: 800, appPid: 12, bundle: "/System/Library/CoreServices/Finder.app"),
            group("CLI", memory: 700, category: .commandLine, appPid: nil, bundle: nil),
            group("Other user", memory: 600, appPid: 13, currentUser: false),
            group("Unknown", memory: nil, appPid: 14),
            group("Mid", memory: 500, appPid: 15),
        ]
        let names = MemoryAdvisor.candidates(from: groups, excludingPid: 42, limit: 2).map(\.name)
        #expect(names == ["Big", "Mid"])
    }
}
