import Foundation
import Testing
@testable import SJStatsCore

@Suite("进程 GPU 占用")
struct GPUUsageTests {
    @Test("从 IOUserClientCreator 解析 pid")
    func parseCreator() {
        #expect(GPUClientParser.pid(fromCreator: "pid 174, WindowServer") == 174)
        #expect(GPUClientParser.pid(fromCreator: "pid 9, a, b") == 9)
        #expect(GPUClientParser.pid(fromCreator: "pid 0, kernel_task") == 0)
        #expect(GPUClientParser.pid(fromCreator: "WindowServer") == nil)
        #expect(GPUClientParser.pid(fromCreator: "pid abc, x") == nil)
        #expect(GPUClientParser.pid(fromCreator: "pid -3, x") == nil)
        #expect(GPUClientParser.pid(fromCreator: "") == nil)
    }

    @Test("AppUsage 多个条目求和，缺字段或类型不符的条目忽略")
    func accumulatedTime() {
        let usage: [Any] = [
            ["API": "Metal", "accumulatedGPUTime": NSNumber(value: 1_000)],
            ["API": "Metal", "accumulatedGPUTime": NSNumber(value: 250)],
            ["API": "Metal"],
            "garbage",
        ]
        #expect(GPUClientParser.accumulatedTime(appUsage: usage) == 1_250)
        #expect(GPUClientParser.accumulatedTime(appUsage: []) == 0)
        #expect(GPUClientParser.accumulatedTime(appUsage: nil) == nil)
    }

    @Test("按客户端差值除以墙钟时间，同一 pid 的多个客户端相加")
    func usageByClient() {
        let previous: [UInt64: UInt64] = [1: 1_000_000_000, 2: 500_000_000, 3: 0]
        let current = [
            GPUClientRecord(clientID: 1, pid: 10, accumulatedNanoseconds: 1_200_000_000),
            GPUClientRecord(clientID: 2, pid: 10, accumulatedNanoseconds: 600_000_000),
            GPUClientRecord(clientID: 3, pid: 20, accumulatedNanoseconds: 0),
        ]
        let result = GPUUsageCalculator.usage(previous: previous, current: current, interval: 1)
        #expect(abs((result[10] ?? 0) - 0.3) < 1e-9)
        #expect(result[20] == 0)
    }

    @Test("新出现的客户端整段计入，计数倒退按 0 处理")
    func newAndResetClients() {
        let previous: [UInt64: UInt64] = [1: 900]
        let current = [
            GPUClientRecord(clientID: 1, pid: 10, accumulatedNanoseconds: 100),
            GPUClientRecord(clientID: 2, pid: 11, accumulatedNanoseconds: 500_000_000),
        ]
        let result = GPUUsageCalculator.usage(previous: previous, current: current, interval: 2)
        #expect(result[10] == 0)
        #expect(abs((result[11] ?? 0) - 0.25) < 1e-9)
    }

    @Test("没有基线或间隔无效时不给数值")
    func noBaseline() {
        let current = [GPUClientRecord(clientID: 1, pid: 10, accumulatedNanoseconds: 100)]
        #expect(GPUUsageCalculator.usage(previous: nil, current: current, interval: 1).isEmpty)
        #expect(GPUUsageCalculator.usage(previous: [:], current: current, interval: 0).isEmpty)
    }

    @Test("基线只保留当前仍存在的客户端")
    func baseline() {
        let current = [
            GPUClientRecord(clientID: 1, pid: 10, accumulatedNanoseconds: 5),
            GPUClientRecord(clientID: 2, pid: 10, accumulatedNanoseconds: 7),
        ]
        #expect(GPUUsageCalculator.baseline(current) == [1: 5, 2: 7])
    }

    @Test("按 pid 对齐到 ProcessKey，进程已不存在的丢弃")
    func alignToKeys() {
        let keys = [ProcessKey(pid: 10, startTime: 1), ProcessKey(pid: 30, startTime: 2)]
        let aligned = GPUUsageCalculator.align([10: 0.2, 20: 0.5], to: keys)
        #expect(aligned == [ProcessKey(pid: 10, startTime: 1): 0.2, ProcessKey(pid: 30, startTime: 2): 0])
    }

    @Test("应用组的 GPU 为成员之和，全部未知时为 nil")
    func groupSum() {
        func entry(_ pid: Int32, _ gpu: Double?) -> ProcessEntry {
            ProcessEntry(key: ProcessKey(pid: pid, startTime: 0), name: "p", path: nil,
                         cpu: nil, gpu: gpu, memory: nil, isCurrentUser: true)
        }
        let group = ProcessGroup(id: "g", name: "g", bundlePath: nil, category: .app,
                                 processes: [entry(1, 0.1), entry(2, nil), entry(3, 0.2)], appPid: nil)
        #expect(abs((group.gpu ?? 0) - 0.3) < 1e-9)
        let unknown = ProcessGroup(id: "u", name: "u", bundlePath: nil, category: .app,
                                   processes: [entry(1, nil)], appPid: nil)
        #expect(unknown.gpu == nil)
    }
}
