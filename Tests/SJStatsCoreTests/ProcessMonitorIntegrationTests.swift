import Darwin
import Foundation
import Testing
@testable import SJStatsCore

@Suite("真实进程采样")
struct ProcessMonitorIntegrationTests {
    @Test("两轮采样后能看到当前进程，且系统进程通过 ps 拿到数据")
    func sampleTwice() async throws {
        let monitor = ProcessMonitor()
        let first = await monitor.sample(runningApps: [])
        #expect(first.groups.allSatisfy { $0.cpu == nil }, "第一轮没有 CPU 基线")
        try await Task.sleep(for: .milliseconds(300))
        let second = await monitor.sample(runningApps: [])

        let entries = second.groups.flatMap(\.processes)
        #expect(entries.count > 50)
        let me = try #require(entries.first { $0.pid == getpid() })
        #expect(me.isCurrentUser)
        #expect((me.memory ?? 0) > 0)
        #expect(me.cpu != nil)

        let launchd = try #require(entries.first { $0.pid == 1 })
        #expect(!launchd.isCurrentUser)
        #expect(launchd.memory != nil, "root 进程应由 ps 补齐")
        #expect(launchd.cpu == nil, "ps 节流期内还没有第二次 ps 数据")
        #expect(second.count(of: .system) > 0)
    }

    @Test("ps 间隔过后，系统进程也有 CPU 数值")
    func psCPUAfterInterval() async throws {
        let monitor = ProcessMonitor()
        _ = await monitor.sample(runningApps: [])
        try await Task.sleep(for: .seconds(ProcessMonitor.psInterval + 0.2))
        let snapshot = await monitor.sample(runningApps: [])
        let launchd = try #require(snapshot.groups.flatMap(\.processes).first { $0.pid == 1 })
        #expect(launchd.cpu != nil)
    }

    @Test("能读到 GPU 客户端，第二轮各进程有 GPU 数值且在合理范围")
    func gpuUsage() async throws {
        let records = try #require(GPUClientReader.read(), "Apple Silicon 上应能读到 AppUsage")
        #expect(!records.isEmpty)
        let monitor = ProcessMonitor()
        let first = await monitor.sample(runningApps: [])
        #expect(first.gpuAvailable)
        #expect(first.groups.allSatisfy { $0.gpu == nil }, "第一轮没有 GPU 基线")
        try await Task.sleep(for: .milliseconds(500))
        let second = await monitor.sample(runningApps: [])
        let entries = second.groups.flatMap(\.processes)
        #expect(entries.allSatisfy { $0.gpu != nil })
        #expect(entries.allSatisfy { ($0.gpu ?? 0) >= 0 && ($0.gpu ?? 0) < 4 })
    }
}

