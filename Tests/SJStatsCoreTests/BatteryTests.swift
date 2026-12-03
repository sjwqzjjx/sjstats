import Foundation
import Testing
@testable import SJStatsCore

@Suite("电池详情解析")
struct BatteryDetailsParserTests {
    /// 取自 Apple Silicon MacBook 的 AppleSmartBattery 属性（已删去序列号等）。
    private static var charging: [String: Any] { [
        "BatteryInstalled": true,
        "CurrentCapacity": 85, "MaxCapacity": 100,
        "AppleRawCurrentCapacity": 3_890, "AppleRawMaxCapacity": 4_210, "DesignCapacity": 4_563,
        "CycleCount": 312, "DesignCycleCount9C": 1_000,
        "Temperature": 3_124, "Voltage": 12_612, "Amperage": 2_104,
        "IsCharging": true, "ExternalConnected": true, "FullyCharged": false,
        "AvgTimeToFull": 45, "AvgTimeToEmpty": 65_535,
        "AdapterDetails": ["Watts": 96, "Name": "96W USB-C Power Adapter"],
    ] }

    @Test("解析充电中的电池")
    func parsesCharging() throws {
        let battery = try #require(BatteryDetailsParser.parse(Self.charging))
        #expect(battery.level == 0.85)
        #expect(battery.isCharging && battery.isOnAC && !battery.isFullyCharged)
        #expect(battery.minutesToFull == 45)
        #expect(battery.minutesToEmpty == nil)
        #expect(battery.cycleCount == 312 && battery.designCycleCount == 1_000)
        #expect(battery.maxCapacity == 4_210 && battery.designCapacity == 4_563 && battery.currentCapacity == 3_890)
        #expect(battery.temperature == 31.24)
        #expect(battery.voltage == 12.612)
        #expect(battery.amperage == 2.104)
        #expect(battery.adapterWatts == 96)
        #expect(battery.adapterName == "96W USB-C Power Adapter")
        let health = try #require(battery.health)
        #expect(abs(health - 4_210.0 / 4_563.0) < 0.000_1)
        #expect(battery.condition == .normal)
        let power = try #require(battery.power)
        #expect(abs(power - 12.612 * 2.104) < 0.000_1)
    }

    @Test("放电电流以无符号 64 位整数存储时还原为负数")
    func parsesNegativeAmperage() throws {
        var dict = Self.charging
        dict["IsCharging"] = false
        dict["ExternalConnected"] = false
        dict["Amperage"] = NSNumber(value: UInt64(bitPattern: -1_500))
        dict["AvgTimeToEmpty"] = 200
        dict["AvgTimeToFull"] = 65_535
        dict["AdapterDetails"] = ["FamilyCode": 0]
        let battery = try #require(BatteryDetailsParser.parse(dict))
        #expect(battery.amperage == -1.5)
        #expect(battery.minutesToEmpty == 200 && battery.minutesToFull == nil)
        #expect(battery.adapterWatts == nil)
    }

    @Test("没有电池（台式机）返回 nil")
    func desktopHasNoBattery() {
        #expect(BatteryDetailsParser.parse(["BatteryInstalled": false, "ExternalConnected": true]) == nil)
        #expect(BatteryDetailsParser.parse([:]) == nil)
    }

    @Test("健康度低于 80% 建议维修；缺少设计容量时健康度未知")
    func condition() throws {
        var dict = Self.charging
        dict["AppleRawMaxCapacity"] = 3_500
        #expect(try #require(BatteryDetailsParser.parse(dict)).condition == .service)
        dict["DesignCapacity"] = 0
        let unknown = try #require(BatteryDetailsParser.parse(dict))
        #expect(unknown.health == nil && unknown.condition == .unknown)
    }
}
