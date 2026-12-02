import Foundation
import Testing
@testable import SJStatsCore

/// 内核只对以独立应用身份运行的进程返回完整套接字表；从终端启动的测试进程拿到的是空表，此时跳过。
private let socketTableReadable = !SocketTableReader.read(.tcp).isEmpty

@Suite("真实网络活动采样", .enabled(if: socketTableReadable, "当前进程读不到内核套接字表（从终端启动时的已知限制）"))
struct NetworkActivityIntegrationTests {
    @Test("能读到全系统的套接字，并按应用归组")
    func sample() async throws {
        let monitor = NetworkActivityMonitor()
        let first = await monitor.sample(runningApps: [])
        #expect(!first.connections.isEmpty)
        #expect(first.apps.allSatisfy { !$0.isActive }, "首轮没有基线，速率为 0")
        try await Task.sleep(for: .milliseconds(500))
        let second = await monitor.sample(runningApps: [])
        #expect(second.apps.allSatisfy { $0.history.count <= NetworkActivityMonitor.historyLength })
    }
}
