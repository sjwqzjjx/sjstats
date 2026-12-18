import Testing
@testable import SJStatsCore

@Suite("进程列表筛选与排序")
struct ProcessListQueryTests {
    private func group(_ name: String, _ category: ProcessCategory, cpu: Double?, memory: UInt64?) -> ProcessGroup {
        ProcessGroup(
            id: name, name: name, bundlePath: nil, category: category,
            processes: [ProcessEntry(
                key: ProcessKey(pid: 1, startTime: 0), name: name, path: nil,
                cpu: cpu, memory: memory, isCurrentUser: true
            )],
            appPid: nil
        )
    }

    private var groups: [ProcessGroup] {
        [
            group("b", .app, cpu: 0.1, memory: 300),
            group("A", .app, cpu: 0.5, memory: nil),
            group("c", .system, cpu: nil, memory: 900),
            group("d", .commandLine, cpu: 0.5, memory: 100),
        ]
    }

    @Test("按 CPU 降序，相同时按名称，未知排最后")
    func cpuOrder() {
        let result = ProcessListQuery(category: nil, sort: .cpu).apply(to: groups)
        #expect(result.map(\.name) == ["A", "d", "b", "c"])
    }

    @Test("按内存降序")
    func memoryOrder() {
        let result = ProcessListQuery(category: nil, sort: .memory).apply(to: groups)
        #expect(result.map(\.name) == ["c", "b", "d", "A"])
    }

    @Test("按名称升序且不区分大小写")
    func nameOrder() {
        let result = ProcessListQuery(category: nil, sort: .name).apply(to: groups)
        #expect(result.map(\.name) == ["A", "b", "c", "d"])
    }

    @Test("按类别筛选")
    func filter() {
        let result = ProcessListQuery(category: .app, sort: .cpu).apply(to: groups)
        #expect(result.map(\.name) == ["A", "b"])
    }

    @Test("取前 N 名并跳过未知值")
    func top() {
        let topCPU = ProcessListQuery.top(groups, by: .cpu, limit: 2)
        #expect(topCPU.map(\.name) == ["A", "d"])
        let topMemory = ProcessListQuery.top(groups, by: .memory, limit: 5)
        #expect(topMemory.map(\.name) == ["c", "b", "d"])
    }

    @Test("按 GPU 降序，未知排最后")
    func gpuOrder() {
        func make(_ name: String, gpu: Double?) -> ProcessGroup {
            ProcessGroup(
                id: name, name: name, bundlePath: nil, category: .app,
                processes: [ProcessEntry(key: ProcessKey(pid: 1, startTime: 0), name: name, path: nil,
                                         cpu: nil, gpu: gpu, memory: nil, isCurrentUser: true)],
                appPid: nil
            )
        }
        let items = [make("a", gpu: nil), make("b", gpu: 0.02), make("c", gpu: 0.4), make("d", gpu: 0.02)]
        let result = ProcessListQuery(category: nil, sort: .gpu).apply(to: items)
        #expect(result.map(\.name) == ["c", "b", "d", "a"])
        #expect(ProcessListQuery.top(items, by: .gpu, limit: 5).map(\.name) == ["c", "b", "d"])
    }

    @Test("GPU 主要被其他类别占用时给出提示对象")
    func gpuLeaderOutside() {
        func make(_ name: String, _ category: ProcessCategory, gpu: Double?) -> ProcessGroup {
            ProcessGroup(
                id: name, name: name, bundlePath: nil, category: category,
                processes: [ProcessEntry(key: ProcessKey(pid: 1, startTime: 0), name: name, path: nil,
                                         cpu: nil, gpu: gpu, memory: nil, isCurrentUser: true)],
                appPid: nil
            )
        }
        let items = [make("app", .app, gpu: 0.02), make("cli", .commandLine, gpu: 0.3),
                     make("cli2", .commandLine, gpu: 0.2), make("sys", .system, gpu: 0.06)]
        #expect(ProcessListQuery.gpuLeaderOutside(.app, in: items)?.name == "cli")
        #expect(ProcessListQuery.gpuLeaderOutside(.commandLine, in: items) == nil, "本类别已是最高")
        #expect(ProcessListQuery.gpuLeaderOutside(nil, in: items) == nil, "“全部”不提示")
        let quiet = [make("app", .app, gpu: 0.01), make("sys", .system, gpu: 0.05)]
        #expect(ProcessListQuery.gpuLeaderOutside(.app, in: quiet) == nil, "低于阈值不提示")
    }
}

