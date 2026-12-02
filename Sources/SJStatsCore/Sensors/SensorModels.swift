import Foundation

public struct FanReading: Sendable, Equatable, Identifiable {
    public let id: Int
    public let rpm: Double
    public let minimum: Double?
    public let maximum: Double?

    public init(id: Int, rpm: Double, minimum: Double?, maximum: Double?) {
        self.id = id
        self.rpm = rpm
        self.minimum = minimum
        self.maximum = maximum
    }

    /// 在最低与最高转速之间的位置（0...1）；缺少范围时为 nil。
    public var ratio: Double? {
        guard let minimum, let maximum, maximum > minimum else { return nil }
        return min(max((rpm - minimum) / (maximum - minimum), 0), 1)
    }
}

public struct BatteryReading: Sendable, Equatable {
    /// 0...1
    public let level: Double
    public let isCharging: Bool
    public let isOnAC: Bool
    /// 预计剩余分钟；系统仍在估算或接电时为 nil。
    public let minutesRemaining: Int?

    public init(level: Double, isCharging: Bool, isOnAC: Bool, minutesRemaining: Int?) {
        self.level = level
        self.isCharging = isCharging
        self.isOnAC = isOnAC
        self.minutesRemaining = minutesRemaining
    }
}

/// 一次传感器读数。任一项读不到时为 nil（或空数组）。
public struct SensorReadings: Sendable, Equatable {
    /// 摄氏度
    public let cpuTemperature: Double?
    public let hottestTemperature: Double?
    /// 0...1
    public let gpuUsage: Double?
    /// 摄氏度
    public let gpuTemperature: Double?
    /// 系统总功耗（瓦）
    public let systemPower: Double?
    public let fans: [FanReading]
    public let battery: BatteryReading?

    public init(
        cpuTemperature: Double?,
        hottestTemperature: Double?,
        gpuUsage: Double?,
        gpuTemperature: Double? = nil,
        systemPower: Double?,
        fans: [FanReading],
        battery: BatteryReading?
    ) {
        self.cpuTemperature = cpuTemperature
        self.hottestTemperature = hottestTemperature
        self.gpuUsage = gpuUsage
        self.gpuTemperature = gpuTemperature
        self.systemPower = systemPower
        self.fans = fans
        self.battery = battery
    }

    public static let empty = SensorReadings(
        cpuTemperature: nil, hottestTemperature: nil, gpuUsage: nil, systemPower: nil, fans: [], battery: nil
    )
}
