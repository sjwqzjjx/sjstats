import CSMC
import Foundation
import IOKit
import IOKit.ps
import os

/// AppleSMC 只读客户端。连接在初始化时打开，释放时关闭。
final class SMCClient {
    private var connection: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == KERN_SUCCESS else {
            connection = 0
            return nil
        }
    }

    /// 初始化失败时 deinit 也会执行，只关闭有效连接。
    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func read(_ key: String) -> Double? {
        var input = sj_smc_param()
        input.key = SMCDecoder.fourCC(key)
        input.data8 = UInt8(SJ_SMC_CMD_READ_KEYINFO)
        guard let info = call(&input), info.result == 0 else { return nil }

        var request = sj_smc_param()
        request.key = input.key
        request.keyInfo.dataSize = info.keyInfo.dataSize
        request.data8 = UInt8(SJ_SMC_CMD_READ_BYTES)
        guard let output = call(&request), output.result == 0 else { return nil }

        let size = min(Int(info.keyInfo.dataSize), 32)
        let bytes = withUnsafeBytes(of: output.bytes) { Array($0.prefix(size)) }
        return SMCDecoder.decode(type: SMCDecoder.string(fromFourCC: info.keyInfo.dataType), bytes: bytes)
    }

    /// 枚举全部键名（启动时调用一次即可，约两千多个键）。
    func allKeys() -> [String] {
        guard let count = read("#KEY"), count > 0 else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            var input = sj_smc_param()
            input.data8 = UInt8(SJ_SMC_CMD_READ_INDEX)
            input.data32 = index
            guard let output = call(&input), output.result == 0 else { return nil }
            return SMCDecoder.string(fromFourCC: output.key)
        }
    }

    private func call(_ input: inout sj_smc_param) -> sj_smc_param? {
        var output = sj_smc_param()
        var size = MemoryLayout<sj_smc_param>.stride
        let result = IOConnectCallStructMethod(
            connection, UInt32(SJ_SMC_KERNEL_INDEX),
            &input, MemoryLayout<sj_smc_param>.stride, &output, &size
        )
        return result == KERN_SUCCESS ? output : nil
    }
}

/// 通过 HID 事件系统读取温度传感器（私有接口，运行时按符号查找，缺失时返回空）。
final class HIDTemperatureReader {
    private typealias CreateFunction = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias SetMatchingFunction = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias CopyServicesFunction = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFunction = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFunction = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias FloatValueFunction = @convention(c) (AnyObject, Int32) -> Double

    private static let temperatureEvent: Int64 = 15
    /// 服务列表变化很少，按此间隔重新获取。
    private static let serviceRefreshInterval: TimeInterval = 60

    private let client: AnyObject
    /// 缓存的温度服务（名称 → 服务），同名传感器只保留一个。
    private var services: [(name: String, service: AnyObject)] = []
    private var servicesLoadedAt: Date?
    private let copyServices: CopyServicesFunction
    private let copyProperty: CopyPropertyFunction
    private let copyEvent: CopyEventFunction
    private let floatValue: FloatValueFunction

    init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", CreateFunction.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", SetMatchingFunction.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", CopyServicesFunction.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", CopyPropertyFunction.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", CopyEventFunction.self),
              let floatValue = symbol("IOHIDEventGetFloatValue", FloatValueFunction.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue()
        else { return nil }
        // 温度传感器：Apple 厂商页 0xff00，用途 5。
        _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        self.client = client
        self.copyServices = copyServices
        self.copyProperty = copyProperty
        self.copyEvent = copyEvent
        self.floatValue = floatValue
    }

    /// 只读取 PMU 的芯片（tdie）与器件（tdev）温度；每次全量读取约 70 ms，缓存后显著减少。
    func readings() -> [(String, Double)] {
        refreshServicesIfNeeded()
        return services.compactMap { entry in
            guard let event = copyEvent(entry.service, Self.temperatureEvent, 0, 0)?.takeRetainedValue() else {
                return nil
            }
            return (entry.name, floatValue(event, Int32(Self.temperatureEvent << 16)))
        }
    }

    private func refreshServicesIfNeeded() {
        let now = Date()
        if let servicesLoadedAt, now.timeIntervalSince(servicesLoadedAt) < Self.serviceRefreshInterval { return }
        let all = (copyServices(client)?.takeRetainedValue() as? [AnyObject]) ?? []
        var seen: Set<String> = []
        services = all.compactMap { service in
            guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  name.hasPrefix("PMU tdie") || name.hasPrefix("PMU tdev"),
                  seen.insert(name).inserted
            else { return nil }
            return (name, service)
        }
        servicesLoadedAt = now
    }
}

enum GPUReader {
    static func statistics() -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
            == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [[String: Any]] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(
                service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any] {
                result.append(stats)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return result
    }
}

enum BatteryReader {
    static func read() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        return sources.lazy.compactMap { source in
            (IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any])
                .flatMap(BatteryParser.parse)
        }.first
    }
}

/// 汇总全部传感器。各读取器初始化失败时对应读数为 nil。
final class SensorSampler {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "Sensors")
    private static let maxFans = 4

    private static let maxGPUKeys = 32

    private let smc = SMCClient()
    private let hid = HIDTemperatureReader()
    /// GPU 温度键，首次读取时从 SMC 枚举并缓存。
    private lazy var gpuTemperatureKeys: [String] = {
        let keys = smc?.allKeys().filter(SMCKeyFilter.isGPUTemperature) ?? []
        if keys.isEmpty { Self.logger.info("未找到 GPU 温度键") }
        return Array(keys.prefix(Self.maxGPUKeys))
    }()

    init() {
        if smc == nil { Self.logger.error("无法打开 AppleSMC，功耗与风扇不可用") }
        if hid == nil { Self.logger.error("HID 温度接口不可用") }
    }

    /// HID 温度读取每次约 25 ms，温度变化又慢，单独按更长间隔刷新。
    private static let temperatureInterval: TimeInterval = 5
    private var temperatures: [(String, Double)] = []
    private var temperaturesReadAt: Date?

    func sample(demand: SensorDemand = .all) -> SensorReadings {
        let now = Date()
        let wantsTemperatures = demand.contains(.temperatures)
        if wantsTemperatures, temperaturesReadAt.map({ now.timeIntervalSince($0) >= Self.temperatureInterval }) ?? true {
            temperatures = hid?.readings() ?? []
            temperaturesReadAt = now
        }
        return SensorReadings(
            cpuTemperature: wantsTemperatures ? TemperatureAggregator.cpuTemperature(from: temperatures) : nil,
            hottestTemperature: wantsTemperatures ? TemperatureAggregator.hottest(from: temperatures) : nil,
            gpuUsage: demand.contains(.gpuUsage) ? GPUStatistics.usage(from: GPUReader.statistics()) : nil,
            gpuTemperature: demand.contains(.gpuTemperature)
                ? TemperatureAggregator.average(gpuTemperatureKeys.compactMap { smc?.read($0) }) : nil,
            systemPower: demand.contains(.power) ? smc?.read("PSTR").flatMap { $0 > 0 ? $0 : nil } : nil,
            fans: demand.contains(.fans) ? readFans() : [],
            battery: demand.contains(.battery) ? BatteryReader.read() : nil
        )
    }

    private func readFans() -> [FanReading] {
        guard let smc, let count = smc.read("FNum") else { return [] }
        return (0..<min(Int(count), Self.maxFans)).compactMap { index in
            guard let rpm = smc.read("F\(index)Ac") else { return nil }
            return FanReading(id: index, rpm: rpm, minimum: smc.read("F\(index)Mn"), maximum: smc.read("F\(index)Mx"))
        }
    }
}
