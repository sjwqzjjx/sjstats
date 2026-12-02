import Foundation

/// SMC 数据类型解码（纯函数）。
public enum SMCDecoder {
    public static func decode(type: String, bytes: [UInt8]) -> Double? {
        func bigEndian(_ count: Int) -> UInt64? {
            guard bytes.count >= count else { return nil }
            return bytes.prefix(count).reduce(0) { $0 << 8 | UInt64($1) }
        }
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ": return bigEndian(1).map { Double($0) }
        case "ui16": return bigEndian(2).map { Double($0) }
        case "ui32": return bigEndian(4).map { Double($0) }
        case "fpe2": return bigEndian(2).map { Double($0) / 4 }
        case "sp78": return bigEndian(2).map { Double(Int16(bitPattern: UInt16($0))) / 256 }
        default: return nil
        }
    }

    public static func fourCC(_ key: String) -> UInt32 {
        key.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    public static func string(fromFourCC value: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// 从 HID 温度传感器读数估算 CPU 温度。
public enum TemperatureAggregator {
    /// 合理温度范围，超出的读数视为无效（未接入的传感器会给出 -9201 之类的值）。
    static let validRange = 1.0...130.0

    public static func cpuTemperature(from readings: [(String, Double)]) -> Double? {
        let valid = readings.filter { validRange.contains($0.1) }
        let dies = valid.filter { $0.0.hasPrefix("PMU tdie") }.map(\.1)
        let devices = valid.filter { $0.0.hasPrefix("PMU tdev") }.map(\.1)
        let chosen = dies.isEmpty ? devices : dies
        guard !chosen.isEmpty else { return nil }
        return chosen.reduce(0, +) / Double(chosen.count)
    }

    /// 有效读数的平均值；全部无效时为 nil。
    public static func average(_ values: [Double]) -> Double? {
        let valid = values.filter { validRange.contains($0) }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }

    /// 芯片核心（tdie）与器件（tdev）温度中的最高值；tcal 等校准值不计入。
    public static func hottest(from readings: [(String, Double)]) -> Double? {
        readings
            .filter { validRange.contains($0.1) && ($0.0.hasPrefix("PMU tdie") || $0.0.hasPrefix("PMU tdev")) }
            .map(\.1)
            .max()
    }
}

/// SMC 键分类。Apple Silicon 上 GPU 各区域温度键以小写 `Tg` 开头。
public enum SMCKeyFilter {
    public static func isGPUTemperature(_ key: String) -> Bool {
        key.count == 4 && key.hasPrefix("Tg")
    }
}

public enum GPUStatistics {
    /// 各 IOAccelerator 的 “Device Utilization %” 取最大值，换算为 0...1。
    public static func usage(from statistics: [[String: Any]]) -> Double? {
        let values = statistics.compactMap { ($0["Device Utilization %"] as? NSNumber)?.doubleValue }
        return values.max().map { min(max($0, 0), 100) / 100 }
    }
}

public enum BatteryParser {
    /// 只解析内置电池（Type == InternalBattery）。
    public static func parse(_ description: [String: Any]) -> BatteryReading? {
        guard description["Type"] as? String == "InternalBattery",
              let current = (description["Current Capacity"] as? NSNumber)?.doubleValue,
              let maximum = (description["Max Capacity"] as? NSNumber)?.doubleValue,
              maximum > 0
        else { return nil }
        let minutes = (description["Time to Empty"] as? NSNumber)?.intValue
        return BatteryReading(
            level: min(max(current / maximum, 0), 1),
            isCharging: description["Is Charging"] as? Bool ?? false,
            isOnAC: description["Power Source State"] as? String == "AC Power",
            minutesRemaining: (minutes ?? -1) > 0 ? minutes : nil
        )
    }
}
