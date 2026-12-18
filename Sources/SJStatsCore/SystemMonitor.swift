import Foundation
import os

/// 汇总所有采样器。采样器内部保存上一轮基线，因此用 actor 隔离。
public actor SystemMonitor {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "SystemMonitor")

    private var cpu = CPUSampler()
    private var network = NetworkSampler()
    private var disk = DiskSampler()
    private var hasLoggedFailure: Set<String> = []
    private let sensors = SensorSampler()
    private var lastSensors: SensorReadings?
    private var sensorsReadAt: Date?
    private var sensorsDemand: SensorDemand = []

    /// 传感器读数变化慢且读取较重（SMC、HID），按此间隔刷新。
    static let sensorInterval: TimeInterval = 2

    public init() {}

    /// - Parameter sensorDemand: 需要读取的传感器；未列出的项为 nil 或空。
    public func sample(sensorDemand: SensorDemand = .all) -> SystemSnapshot {
        let now = Date()
        let snapshot = SystemSnapshot(
            timestamp: now,
            cpu: cpu.sample(),
            loadAverage: CPUSampler.loadAverage(),
            memory: MemorySampler.sample(),
            disk: disk.sample(now: now),
            network: network.sample(now: now),
            thermal: ThermalLevel(ProcessInfo.processInfo.thermalState),
            sensors: sensorReadings(now: now, demand: sensorDemand)
        )
        logFailures(in: snapshot)
        return snapshot
    }

    /// 立即按新的需求读取传感器（如面板刚打开，需要的项变多），不必等下一轮采样。
    public func refreshSensors(demand: SensorDemand) -> SensorReadings {
        sensorReadings(now: Date(), demand: demand, force: true)
    }

    private func sensorReadings(now: Date, demand: SensorDemand, force: Bool = false) -> SensorReadings {
        if !force, let lastSensors, let sensorsReadAt, sensorsDemand.isSuperset(of: demand),
           now.timeIntervalSince(sensorsReadAt) < Self.sensorInterval {
            return lastSensors
        }
        let fresh = sensors.sample(demand: demand)
        lastSensors = fresh
        sensorsReadAt = now
        sensorsDemand = demand
        return fresh
    }

    /// 每类失败只记录一次，避免每秒刷日志。
    private func logFailures(in snapshot: SystemSnapshot) {
        let failures = [
            ("memory", snapshot.memory == nil),
            ("disk", snapshot.disk == nil),
            ("network", snapshot.network == nil),
        ]
        for (name, failed) in failures where failed && !hasLoggedFailure.contains(name) {
            hasLoggedFailure.insert(name)
            Self.logger.error("采样失败：\(name, privacy: .public)")
        }
    }
}
