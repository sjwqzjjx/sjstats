import Foundation
import IOKit

/// 内置电池的详细读数（来自 IOKit 的 AppleSmartBattery）。读不到的项为 nil。
public struct BatteryDetails: Sendable, Equatable {
    public enum Condition: Sendable, Equatable {
        case normal
        /// 最大容量低于设计容量的 80%（Apple 建议维修的界限）。
        case service
        case unknown
    }

    /// 0...1
    public let level: Double
    public let isCharging: Bool
    public let isOnAC: Bool
    public let isFullyCharged: Bool
    public let minutesToEmpty: Int?
    public let minutesToFull: Int?
    public let cycleCount: Int?
    public let designCycleCount: Int?
    /// mAh
    public let designCapacity: Int?
    public let maxCapacity: Int?
    public let currentCapacity: Int?
    /// 摄氏度
    public let temperature: Double?
    /// 伏
    public let voltage: Double?
    /// 安；充电为正，放电为负。
    public let amperage: Double?
    public let adapterWatts: Int?
    public let adapterName: String?

    public init(
        level: Double, isCharging: Bool, isOnAC: Bool, isFullyCharged: Bool,
        minutesToEmpty: Int?, minutesToFull: Int?, cycleCount: Int?, designCycleCount: Int?,
        designCapacity: Int?, maxCapacity: Int?, currentCapacity: Int?,
        temperature: Double?, voltage: Double?, amperage: Double?, adapterWatts: Int?, adapterName: String?
    ) {
        self.level = level
        self.isCharging = isCharging
        self.isOnAC = isOnAC
        self.isFullyCharged = isFullyCharged
        self.minutesToEmpty = minutesToEmpty
        self.minutesToFull = minutesToFull
        self.cycleCount = cycleCount
        self.designCycleCount = designCycleCount
        self.designCapacity = designCapacity
        self.maxCapacity = maxCapacity
        self.currentCapacity = currentCapacity
        self.temperature = temperature
        self.voltage = voltage
        self.amperage = amperage
        self.adapterWatts = adapterWatts
        self.adapterName = adapterName
    }

    /// 健康度：最大容量 / 设计容量。
    public var health: Double? {
        guard let maxCapacity, let designCapacity, designCapacity > 0 else { return nil }
        return Double(maxCapacity) / Double(designCapacity)
    }

    public var condition: Condition {
        guard let health else { return .unknown }
        return health < 0.8 ? .service : .normal
    }

    /// 电池端功率（瓦）；充电为正，放电为负。
    public var power: Double? {
        guard let voltage, let amperage else { return nil }
        return voltage * amperage
    }

    /// 演示用读数：没有电池的 Mac 在导出模式下用它展示界面。
    public static let sample = BatteryDetails(
        level: 0.8, isCharging: false, isOnAC: true, isFullyCharged: false,
        minutesToEmpty: nil, minutesToFull: nil, cycleCount: 312, designCycleCount: 1_000,
        designCapacity: 4_563, maxCapacity: 4_210, currentCapacity: 3_368,
        temperature: 31.2, voltage: 12.61, amperage: 0, adapterWatts: 96, adapterName: "96W USB-C Power Adapter"
    )
}

public enum BatteryDetailsParser {
    /// 系统用 65535 表示“仍在估算”。
    private static let unknownMinutes = 65_535

    public static func parse(_ dict: [String: Any]) -> BatteryDetails? {
        guard dict["BatteryInstalled"] as? Bool == true,
              let current = int(dict["CurrentCapacity"]), let max = int(dict["MaxCapacity"]), max > 0
        else { return nil }
        let adapter = dict["AdapterDetails"] as? [String: Any]
        let design = int(dict["DesignCapacity"]).flatMap { $0 > 0 ? $0 : nil }
        return BatteryDetails(
            level: min(1, Double(current) / Double(max)),
            isCharging: dict["IsCharging"] as? Bool ?? false,
            isOnAC: dict["ExternalConnected"] as? Bool ?? false,
            isFullyCharged: dict["FullyCharged"] as? Bool ?? false,
            minutesToEmpty: minutes(dict["AvgTimeToEmpty"]),
            minutesToFull: minutes(dict["AvgTimeToFull"]),
            cycleCount: int(dict["CycleCount"]),
            designCycleCount: int(dict["DesignCycleCount9C"]),
            designCapacity: design,
            maxCapacity: int(dict["AppleRawMaxCapacity"]) ?? int(dict["NominalChargeCapacity"]),
            currentCapacity: int(dict["AppleRawCurrentCapacity"]),
            temperature: int(dict["Temperature"]).map { Double($0) / 100 },
            voltage: int(dict["Voltage"]).map { Double($0) / 1_000 },
            amperage: int(dict["Amperage"]).map { Double($0) / 1_000 },
            adapterWatts: int(adapter?["Watts"]).flatMap { $0 > 0 ? $0 : nil },
            adapterName: (adapter?["Name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    private static func minutes(_ value: Any?) -> Int? {
        int(value).flatMap { $0 > 0 && $0 < unknownMinutes ? $0 : nil }
    }

    /// 负数（如放电电流）在注册表里常以无符号 64 位整数存储，按位还原。
    private static func int(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        if number.uint64Value > UInt64(Int64.max) { return Int(Int64(bitPattern: number.uint64Value)) }
        return number.intValue
    }
}

public enum BatteryDetailsReader {
    /// 读取 AppleSmartBattery 的属性。没有内置电池时返回 nil。阻塞调用（很快）。
    public static func read() -> BatteryDetails? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = properties?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return BatteryDetailsParser.parse(dict)
    }
}
