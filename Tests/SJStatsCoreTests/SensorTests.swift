import Testing
@testable import SJStatsCore

@Suite("SMC 数值解码")
struct SMCDecodingTests {
    @Test("flt 为小端 Float32")
    func float() throws {
        let bytes: [UInt8] = withUnsafeBytes(of: Float(19.86).bitPattern.littleEndian) { Array($0) }
        let value = try #require(SMCDecoder.decode(type: "flt ", bytes: bytes))
        #expect(abs(value - 19.86) < 0.001)
    }

    @Test("整数类型为大端")
    func integers() {
        #expect(SMCDecoder.decode(type: "ui8 ", bytes: [2]) == 2)
        #expect(SMCDecoder.decode(type: "ui16", bytes: [0x01, 0x02]) == 258)
        #expect(SMCDecoder.decode(type: "ui32", bytes: [0, 0, 0x01, 0x00]) == 256)
    }

    @Test("旧式定点数 fpe2 与 sp78")
    func fixedPoint() {
        #expect(SMCDecoder.decode(type: "fpe2", bytes: [0x0F, 0xA0]) == 1000)
        #expect(SMCDecoder.decode(type: "sp78", bytes: [0x2A, 0x80]) == 42.5)
    }

    @Test("未知类型或字节不足返回 nil")
    func unknown() {
        #expect(SMCDecoder.decode(type: "ch8*", bytes: [1, 2]) == nil)
        #expect(SMCDecoder.decode(type: "flt ", bytes: [1, 2]) == nil)
    }

    @Test("键名与四字符码互转")
    func fourCC() {
        #expect(SMCDecoder.fourCC("PSTR") == 0x5053_5452)
        #expect(SMCDecoder.string(fromFourCC: 0x666C_7420) == "flt ")
    }
}

@Suite("传感器汇总")
struct SensorAggregationTests {
    @Test("CPU 温度取 PMU tdie 有效读数的平均值，过滤异常值")
    func cpuTemperature() {
        let readings: [(String, Double)] = [
            ("PMU tdie1", 34), ("PMU tdie2", 36), ("PMU tdev8", -9201), ("NAND CH0 temp", 32),
            ("PMU tdie3", 400), ("PMU tdie4", 35),
        ]
        #expect(TemperatureAggregator.cpuTemperature(from: readings) == 35)
        #expect(TemperatureAggregator.hottest(from: readings) == 36)
        #expect(TemperatureAggregator.hottest(from: [("PMU tcal", 51.8), ("PMU tdev1", 31)]) == 31, "tcal 是校准值，不计入")
    }

    @Test("没有 tdie 时退回 PMU tdev，全无有效值时为 nil")
    func fallback() {
        #expect(TemperatureAggregator.cpuTemperature(from: [("PMU tdev1", 40), ("PMU tdev2", 42)]) == 41)
        #expect(TemperatureAggregator.cpuTemperature(from: [("PMU tdev8", -9201)]) == nil)
        #expect(TemperatureAggregator.cpuTemperature(from: []) == nil)
    }

    @Test("GPU 温度取 SMC Tg 键有效读数的平均值")
    func gpuTemperature() {
        #expect(TemperatureAggregator.average([36, 38, -1, 400]) == 37)
        #expect(TemperatureAggregator.average([]) == nil)
        #expect(SMCKeyFilter.isGPUTemperature("Tg0C"))
        #expect(!SMCKeyFilter.isGPUTemperature("Tp01"))
        #expect(!SMCKeyFilter.isGPUTemperature("TG0C"))
    }

    @Test("GPU 使用率取 Device Utilization %，多个加速器取最大值")
    func gpuUsage() {
        let stats: [[String: Any]] = [["Device Utilization %": 12], ["Device Utilization %": 37], ["Other": 1]]
        #expect(GPUStatistics.usage(from: stats) == 0.37)
        #expect(GPUStatistics.usage(from: [["Other": 1]]) == nil)
    }

    @Test("电池信息解析")
    func battery() throws {
        let description: [String: Any] = [
            "Current Capacity": 80, "Max Capacity": 100, "Is Charging": true,
            "Power Source State": "AC Power", "Time to Empty": -1, "Type": "InternalBattery",
        ]
        let battery = try #require(BatteryParser.parse(description))
        #expect(battery.level == 0.8)
        #expect(battery.isCharging)
        #expect(battery.isOnAC)
        #expect(BatteryParser.parse(["Type": "UPS"]) == nil)
    }
}
