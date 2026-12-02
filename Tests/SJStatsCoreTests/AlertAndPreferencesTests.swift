import Foundation
import Testing
@testable import SJStatsCore

@Suite("告警判定")
struct AlertEvaluatorTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func snapshot(cpu: Double = 0.1, pressure: MemoryPressureLevel = .normal,
                          temperature: Double? = 40, disk: Double = 0.5) -> SystemSnapshot {
        SystemSnapshot(
            timestamp: start,
            cpu: CPUUsage(total: cpu, user: cpu, system: 0, cores: []),
            loadAverage: nil,
            memory: MemoryUsage(total: 100, app: 10, wired: 0, compressed: 0, pressureLevel: pressure, pressure: 0.1),
            disk: DiskUsage(total: 100, available: UInt64((1 - disk) * 100), readPerSecond: 0, writePerSecond: 0),
            network: nil,
            thermal: .nominal,
            sensors: SensorReadings(cpuTemperature: temperature, hottestTemperature: nil, gpuUsage: nil,
                                    systemPower: nil, fans: [], battery: nil)
        )
    }

    private var settings: AlertSettings {
        AlertSettings(
            cpuEnabled: true, cpuThreshold: 0.9,
            memoryEnabled: true,
            temperatureEnabled: true, temperatureThreshold: 95,
            diskEnabled: true, diskThreshold: 0.9,
            sustain: 30, cooldown: 600
        )
    }

    @Test("CPU 超过阈值需持续指定时长才触发")
    func cpuSustained() {
        var evaluator = AlertEvaluator()
        #expect(evaluator.evaluate(snapshot(cpu: 0.95), settings: settings, now: start).isEmpty)
        #expect(evaluator.evaluate(snapshot(cpu: 0.95), settings: settings, now: start + 20).isEmpty)
        let events = evaluator.evaluate(snapshot(cpu: 0.95), settings: settings, now: start + 31)
        #expect(events.map(\.kind) == [.cpu])
    }

    @Test("中途回落会重新计时")
    func resetsWhenRecovered() {
        var evaluator = AlertEvaluator()
        _ = evaluator.evaluate(snapshot(cpu: 0.95), settings: settings, now: start)
        _ = evaluator.evaluate(snapshot(cpu: 0.2), settings: settings, now: start + 20)
        #expect(evaluator.evaluate(snapshot(cpu: 0.95), settings: settings, now: start + 35).isEmpty)
    }

    @Test("触发后在冷却期内不重复提醒")
    func cooldown() {
        var evaluator = AlertEvaluator()
        _ = evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start)
        #expect(evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 31).map(\.kind) == [.disk])
        #expect(evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 300).isEmpty)
        _ = evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 640)
        #expect(evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 642).isEmpty)
    }

    @Test("冷却期过后若条件仍成立再次提醒")
    func firesAgainAfterCooldown() {
        var evaluator = AlertEvaluator()
        _ = evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start)
        _ = evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 31)
        #expect(evaluator.evaluate(snapshot(disk: 0.95), settings: settings, now: start + 700).map(\.kind) == [.disk])
    }

    @Test("内存压力达到警告即触发；温度读不到时不判定；关闭的规则不触发")
    func otherRules() {
        var evaluator = AlertEvaluator()
        _ = evaluator.evaluate(snapshot(pressure: .warning, temperature: nil), settings: settings, now: start)
        let events = evaluator.evaluate(snapshot(pressure: .warning, temperature: nil), settings: settings, now: start + 31)
        #expect(events.map(\.kind) == [.memory])

        var disabled = settings
        disabled.memoryEnabled = false
        var other = AlertEvaluator()
        _ = other.evaluate(snapshot(pressure: .critical), settings: disabled, now: start)
        #expect(other.evaluate(snapshot(pressure: .critical), settings: disabled, now: start + 31).isEmpty)
    }

    @Test("温度过高，事件带标题与正文")
    func temperature() throws {
        var evaluator = AlertEvaluator()
        _ = evaluator.evaluate(snapshot(temperature: 99), settings: settings, now: start)
        let event = try #require(evaluator.evaluate(snapshot(temperature: 99), settings: settings, now: start + 31).first)
        #expect(event.kind == .temperature)
        #expect(event.title.contains("温度"))
        #expect(event.message.contains("99"))
    }
}

@Suite("偏好设置")
struct PreferencesTests {
    @Test("默认值")
    func defaults() {
        let preferences = Preferences.default
        #expect(preferences.menuBarItems == [.cpu, .memory, .disk, .network])
        #expect(preferences.sampleInterval == 1)
        #expect(preferences.alerts.cpuThreshold == 0.9)
    }

    @Test("编码往返；缺失字段时回落到默认值")
    func codable() throws {
        var preferences = Preferences.default
        preferences.menuBarItems = [.cpu, .cpuTemperature]
        preferences.sampleInterval = 2
        let data = try JSONEncoder().encode(preferences)
        #expect(try JSONDecoder().decode(Preferences.self, from: data) == preferences)

        let partial = Data(#"{"sampleInterval": 5}"#.utf8)
        let decoded = try JSONDecoder().decode(Preferences.self, from: partial)
        #expect(decoded.sampleInterval == 5)
        #expect(decoded.menuBarItems == Preferences.default.menuBarItems)
    }

    @Test("刷新间隔只允许 1、2、5 秒")
    func intervalClamped() throws {
        let decoded = try JSONDecoder().decode(Preferences.self, from: Data(#"{"sampleInterval": 0}"#.utf8))
        #expect(decoded.sampleInterval == 1)
    }

    @Test("直接修改刷新间隔为非法值时回落到 1 秒")
    func intervalSetterClamped() {
        var preferences = Preferences.default
        preferences.sampleInterval = 5
        #expect(preferences.sampleInterval == 5)
        preferences.sampleInterval = 0
        #expect(preferences.sampleInterval == 1)
    }

    @Test("菜单栏项目按固定顺序排列且至少保留一项")
    func menuBarOrdering() {
        #expect(Preferences.normalized([.network, .gpu, .cpu]) == [.cpu, .gpu, .network])
        #expect(Preferences.normalized([]) == [.cpu])
    }

    @Test("旧版设置中的 temperature 迁移为 CPU 温度，未知项忽略")
    func legacyMenuBarItem() throws {
        let data = Data(#"{"menuBarItems": ["cpu", "temperature", "bogus", "network"]}"#.utf8)
        let decoded = try JSONDecoder().decode(Preferences.self, from: data)
        #expect(decoded.menuBarItems == [.cpu, .cpuTemperature, .network])
    }
}
