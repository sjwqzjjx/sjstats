import Foundation

public enum AlertKind: String, Sendable, Equatable, CaseIterable, Codable {
    case cpu
    case memory
    case temperature
    case disk
}

/// 告警阈值与开关。
public struct AlertSettings: Sendable, Equatable, Codable {
    public var cpuEnabled: Bool
    /// 0...1
    public var cpuThreshold: Double
    public var memoryEnabled: Bool
    public var temperatureEnabled: Bool
    /// 摄氏度
    public var temperatureThreshold: Double
    public var diskEnabled: Bool
    /// 0...1
    public var diskThreshold: Double
    /// 条件需持续的秒数
    public var sustain: TimeInterval
    /// 同类告警的最短间隔（秒）
    public var cooldown: TimeInterval

    public init(
        cpuEnabled: Bool, cpuThreshold: Double,
        memoryEnabled: Bool,
        temperatureEnabled: Bool, temperatureThreshold: Double,
        diskEnabled: Bool, diskThreshold: Double,
        sustain: TimeInterval, cooldown: TimeInterval
    ) {
        self.cpuEnabled = cpuEnabled
        self.cpuThreshold = cpuThreshold
        self.memoryEnabled = memoryEnabled
        self.temperatureEnabled = temperatureEnabled
        self.temperatureThreshold = temperatureThreshold
        self.diskEnabled = diskEnabled
        self.diskThreshold = diskThreshold
        self.sustain = sustain
        self.cooldown = cooldown
    }

    public static let `default` = AlertSettings(
        cpuEnabled: false, cpuThreshold: 0.9,
        memoryEnabled: false,
        temperatureEnabled: false, temperatureThreshold: 95,
        diskEnabled: false, diskThreshold: 0.9,
        sustain: 30, cooldown: 600
    )

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        cpuEnabled = try container.decodeIfPresent(Bool.self, forKey: .cpuEnabled) ?? fallback.cpuEnabled
        cpuThreshold = try container.decodeIfPresent(Double.self, forKey: .cpuThreshold) ?? fallback.cpuThreshold
        memoryEnabled = try container.decodeIfPresent(Bool.self, forKey: .memoryEnabled) ?? fallback.memoryEnabled
        temperatureEnabled = try container.decodeIfPresent(Bool.self, forKey: .temperatureEnabled)
            ?? fallback.temperatureEnabled
        temperatureThreshold = try container.decodeIfPresent(Double.self, forKey: .temperatureThreshold)
            ?? fallback.temperatureThreshold
        diskEnabled = try container.decodeIfPresent(Bool.self, forKey: .diskEnabled) ?? fallback.diskEnabled
        diskThreshold = try container.decodeIfPresent(Double.self, forKey: .diskThreshold) ?? fallback.diskThreshold
        sustain = try container.decodeIfPresent(Double.self, forKey: .sustain) ?? fallback.sustain
        cooldown = try container.decodeIfPresent(Double.self, forKey: .cooldown) ?? fallback.cooldown
    }
}

public struct AlertEvent: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public let kind: AlertKind
    public let title: String
    public let message: String
    public let date: Date

    public static func == (lhs: AlertEvent, rhs: AlertEvent) -> Bool { lhs.id == rhs.id }
}

/// 告警判定：条件持续 `sustain` 秒才触发，同类告警间隔不少于 `cooldown` 秒。
public struct AlertEvaluator: Sendable {
    private var conditionSince: [AlertKind: Date] = [:]
    private var lastFired: [AlertKind: Date] = [:]

    public init() {}

    public mutating func evaluate(_ snapshot: SystemSnapshot, settings: AlertSettings, now: Date) -> [AlertEvent] {
        AlertKind.allCases.compactMap { kind in
            guard let message = Self.violation(kind, snapshot: snapshot, settings: settings) else {
                conditionSince[kind] = nil
                return nil
            }
            let since = conditionSince[kind] ?? now
            conditionSince[kind] = since
            guard now.timeIntervalSince(since) >= settings.sustain else { return nil }
            if let fired = lastFired[kind], now.timeIntervalSince(fired) < settings.cooldown { return nil }
            lastFired[kind] = now
            return AlertEvent(kind: kind, title: Self.title(kind), message: message, date: now)
        }
    }

    /// 条件成立时返回说明文字，否则为 nil。
    static func violation(_ kind: AlertKind, snapshot: SystemSnapshot, settings: AlertSettings) -> String? {
        switch kind {
        case .cpu:
            guard settings.cpuEnabled, let cpu = snapshot.cpu, cpu.total >= settings.cpuThreshold else { return nil }
            return L("CPU 使用率 %@，已超过 %@", Format.percent(cpu.total), Format.percent(settings.cpuThreshold))
        case .memory:
            guard settings.memoryEnabled, let memory = snapshot.memory, memory.pressureLevel != .normal else { return nil }
            let level = memory.pressureLevel == .critical ? L("严重") : L("警告")
            return L("内存压力处于“%@”，已使用 %@", level, Format.bytes(memory.used))
        case .temperature:
            guard settings.temperatureEnabled, let temperature = snapshot.sensors.cpuTemperature,
                  temperature >= settings.temperatureThreshold else { return nil }
            return L("CPU 温度 %@，已超过 %@", Format.temperature(temperature), Format.temperature(settings.temperatureThreshold))
        case .disk:
            guard settings.diskEnabled, let disk = snapshot.disk, disk.usedRatio >= settings.diskThreshold else { return nil }
            return L("启动磁盘已用 %@，剩余 %@", Format.percent(disk.usedRatio), Format.decimalBytes(disk.available))
        }
    }

    static func title(_ kind: AlertKind) -> String {
        switch kind {
        case .cpu: L("CPU 占用过高")
        case .memory: L("内存压力升高")
        case .temperature: L("CPU 温度过高")
        case .disk: L("磁盘空间不足")
        }
    }
}
