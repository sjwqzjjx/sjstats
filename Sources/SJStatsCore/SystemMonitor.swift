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

    /// 传感器读数变化慢且读取较重（SMC、HID），按此间隔刷新。
    static let sensorInterval: TimeInterval = 2

    public init() {}

    public func sample() -> SystemSnapshot {
        let now = Date()
        let snapshot = SystemSnapshot(
            timestamp: now,
            cpu: cpu.sample(),
            loadAverage: CPUSampler.loadAverage(),
            memory: MemorySampler.sample(),
            disk: disk.sample(now: now),
            network: network.sample(now: now),
            thermal: ThermalLevel(ProcessInfo.processInfo.thermalState),
            sensors: sensorReadings(now: now)
        )
        logFailures(in: snapshot)
        return snapshot
    }

    private func sensorReadings(now: Date) -> SensorReadings {
        if let lastSensors, let sensorsReadAt, now.timeIntervalSince(sensorsReadAt) < Self.sensorInterval {
            return lastSensors
        }
        let fresh = sensors.sample()
        lastSensors = fresh
        sensorsReadAt = now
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
