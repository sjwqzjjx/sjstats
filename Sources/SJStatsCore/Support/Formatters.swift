import Foundation

/// 界面上统一使用的数值格式。内存与网速用 1024 进制；磁盘容量用 1000 进制，与系统设置、访达一致。
public enum Format {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    private static let compactUnits = ["B", "K", "M", "G", "T", "P"]

    /// 例：`24.6 GB`、`152 MB`、`512 B`。
    public static func bytes(_ value: UInt64) -> String {
        let (scaled, index) = scale(Double(value))
        return "\(number(scaled, unitIndex: index)) \(units[index])"
    }

    /// 磁盘容量（1000 进制），例：`995 GB`、`1.5 TB`。
    public static func decimalBytes(_ value: UInt64) -> String {
        let (scaled, index) = scale(Double(value), base: 1_000)
        return "\(number(scaled, unitIndex: index)) \(units[index])"
    }

    /// 例：`10.0 KB/s`。
    public static func rate(_ bytesPerSecond: Double) -> String {
        let (scaled, index) = scale(max(0, bytesPerSecond))
        return "\(number(scaled, unitIndex: index)) \(units[index])/s"
    }

    /// 菜单栏用的紧凑速率，例：`5.5 K/s`、`0 B/s`。
    public static func compactRate(_ bytesPerSecond: Double) -> String {
        let (scaled, index) = scale(max(0, bytesPerSecond))
        return "\(number(scaled, unitIndex: index)) \(compactUnits[index])/s"
    }

    /// 0...1 → `22%`。
    public static func percent(_ ratio: Double) -> String {
        let clamped = min(max(ratio, 0), 1)
        return "\(Int((clamped * 100).rounded()))%"
    }

    /// 0...1 → `10.5%`，用于需要一位小数的场景。
    public static func precisePercent(_ ratio: Double) -> String {
        String(format: "%.1f%%", max(ratio, 0) * 100)
    }

    /// 例：`45.2°C`。
    public static func temperature(_ celsius: Double) -> String {
        String(format: "%.1f°C", celsius)
    }

    /// 例：`19.9 W`、`120 W`。
    public static func watts(_ value: Double) -> String {
        value >= 100 ? "\(Int(value.rounded())) W" : String(format: "%.1f W", value)
    }

    /// 运行时长，例：`3 天 18 小时`、`2 小时 5 分钟`、`42 分钟`。
    public static func uptime(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int(interval) / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return L("%@ 天 %@ 小时", String(days), String(hours)) }
        if hours > 0 { return L("%@ 小时 %@ 分钟", String(hours), String(minutes)) }
        return L("%@ 分钟", String(minutes))
    }

    /// 网卡链路速率（bit/s）：`1.00 Gb/s`、`612 Mb/s`。
    public static func linkSpeed(_ bitsPerSecond: UInt64) -> String {
        let value = Double(bitsPerSecond)
        if value >= 1_000_000_000 { return String(format: "%.2f Gb/s", value / 1_000_000_000) }
        return "\(Int((value / 1_000_000).rounded())) Mb/s"
    }

    /// 风扇转速，按实际整数显示：`999`、`3625`。
    public static func rpm(_ value: Double) -> String {
        String(Int(max(0, value).rounded()))
    }

    private static func scale(_ value: Double, base: Double = 1_024) -> (Double, Int) {
        var scaled = value
        var index = 0
        while scaled >= base, index < units.count - 1 {
            scaled /= base
            index += 1
        }
        return (scaled, index)
    }

    /// 字节不带小数；其余单位 <100 保留一位小数，否则取整。
    private static func number(_ value: Double, unitIndex: Int) -> String {
        if unitIndex == 0 || value >= 100 {
            return String(Int(value.rounded()))
        }
        return String(format: "%.1f", value)
    }
}
