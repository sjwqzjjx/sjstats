import Foundation
import Testing
@testable import SJStatsCore

@Suite("真实系统采样")
struct SystemMonitorIntegrationTests {
    @Test("第二次采样后各项数据都在合理范围")
    func sampleTwice() async throws {
        let monitor = SystemMonitor()
        let first = await monitor.sample()
        #expect(first.cpu == nil, "第一次只记录基线")
        try await Task.sleep(for: .milliseconds(300))
        let second = await monitor.sample()

        let cpu = try #require(second.cpu)
        #expect((0...1).contains(cpu.total))
        #expect(cpu.cores.count == ProcessInfo.processInfo.processorCount)
        #expect(!cpu.cores.contains { $0.kind == .unknown })

        let memory = try #require(second.memory)
        #expect(memory.total == ProcessInfo.processInfo.physicalMemory)
        #expect(memory.used > 0 && memory.used <= memory.total)
        #expect(memory.swapUsed <= memory.swapTotal)

        let disk = try #require(second.disk)
        #expect(disk.total > disk.available)

        let network = try #require(second.network)
        #expect(network.downloadPerSecond >= 0)
        #expect(second.loadAverage != nil)

        // Apple Silicon 上应能读到 CPU 温度；风扇与电池视机型而定。
        let temperature = try #require(second.sensors.cpuTemperature)
        #expect((1...130).contains(temperature))
        #expect(second.sensors.fans.allSatisfy { $0.rpm >= 0 })
    }

    @Test("机器信息")
    func systemInfo() throws {
        let info = SystemInfoReader.read()
        #expect(info.chipName.hasPrefix("Apple"))
        #expect(info.modelIdentifier.hasPrefix("Mac"))
        let boot = try #require(info.bootDate)
        #expect(boot < Date())
    }
}
