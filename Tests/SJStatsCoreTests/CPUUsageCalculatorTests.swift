import Testing
@testable import SJStatsCore

@Suite("CPU 使用率计算")
struct CPUUsageCalculatorTests {
    @Test("按两次 tick 差值计算总体与分项比例")
    func computesDelta() {
        let previous = [CoreTicks(user: 100, system: 50, idle: 850, nice: 0)]
        let current = [CoreTicks(user: 130, system: 70, idle: 900, nice: 0)]
        let usage = CPUUsageCalculator.usage(previous: previous, current: current, kinds: [.performance])
        // 差值：user 30、system 20、idle 50，共 100
        #expect(usage.user == 0.3)
        #expect(usage.system == 0.2)
        #expect(usage.total == 0.5)
        #expect(usage.cores == [CoreLoad(id: 0, kind: .performance, usage: 0.5)])
    }

    @Test("多核时总体取所有核心 tick 之和")
    func aggregatesCores() {
        let previous = [
            CoreTicks(user: 0, system: 0, idle: 0, nice: 0),
            CoreTicks(user: 0, system: 0, idle: 0, nice: 0),
        ]
        let current = [
            CoreTicks(user: 100, system: 0, idle: 0, nice: 0),
            CoreTicks(user: 0, system: 0, idle: 100, nice: 0),
        ]
        let usage = CPUUsageCalculator.usage(previous: previous, current: current, kinds: [.efficiency, .performance])
        #expect(usage.total == 0.5)
        #expect(usage.cores.map(\.usage) == [1, 0])
        #expect(usage.cores.map(\.kind) == [.efficiency, .performance])
    }

    @Test("nice 计入用户态")
    func niceCountsAsUser() {
        let usage = CPUUsageCalculator.usage(
            previous: [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)],
            current: [CoreTicks(user: 10, system: 0, idle: 80, nice: 10)],
            kinds: []
        )
        #expect(usage.user == 0.2)
        #expect(usage.cores.first?.kind == .unknown)
    }

    @Test("计数器回退或无变化时不出现负数或 NaN")
    func handlesResetAndIdle() {
        let usage = CPUUsageCalculator.usage(
            previous: [CoreTicks(user: 500, system: 500, idle: 500, nice: 0)],
            current: [CoreTicks(user: 10, system: 10, idle: 10, nice: 0)],
            kinds: [.performance]
        )
        #expect(usage.total == 0)
        #expect(usage.cores.first?.usage == 0)
    }

    @Test("核心数量变化时返回空结果")
    func mismatchedCoreCount() {
        let usage = CPUUsageCalculator.usage(
            previous: [],
            current: [CoreTicks(user: 1, system: 1, idle: 1, nice: 0)],
            kinds: [.performance]
        )
        #expect(usage == .zero)
    }

    @Test("核心类别按 perflevel 倒序排列：低档在前")
    func coreKindLayout() {
        let kinds = CoreLayout.kinds(perfLevels: [
            PerfLevel(name: "Super", count: 2),
            PerfLevel(name: "Performance", count: 3),
        ])
        #expect(kinds == [.performance, .performance, .performance, .superCore, .superCore])
    }
}
