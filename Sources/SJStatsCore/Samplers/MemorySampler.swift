import Darwin

/// 从内核读到的原始内存计数。
public struct RawMemoryCounters: Sendable, Equatable {
    public let pageSize: UInt64
    public let internalPages: UInt64
    public let purgeablePages: UInt64
    public let wiredPages: UInt64
    public let compressorPages: UInt64
    public let totalBytes: UInt64
    /// `kern.memorystatus_vm_pressure_level`：1 正常、2 警告、4 严重。
    public let pressureLevel: Int64
    /// `kern.memorystatus_level`：可用内存百分比。
    public let freePercent: Int64
    /// `vm.swapusage`（字节）。
    public let swapUsed: UInt64
    public let swapTotal: UInt64
    /// 文件页（文件缓存），内存紧张时系统会直接回收。
    public let externalPages: UInt64

    public init(
        pageSize: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        totalBytes: UInt64,
        pressureLevel: Int64,
        freePercent: Int64,
        swapUsed: UInt64 = 0,
        swapTotal: UInt64 = 0,
        externalPages: UInt64 = 0
    ) {
        self.pageSize = pageSize
        self.internalPages = internalPages
        self.purgeablePages = purgeablePages
        self.wiredPages = wiredPages
        self.compressorPages = compressorPages
        self.totalBytes = totalBytes
        self.pressureLevel = pressureLevel
        self.freePercent = freePercent
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.externalPages = externalPages
    }
}

/// 纯函数：按“活动监视器”口径换算内存构成。
public enum MemoryCalculator {
    public static func usage(from raw: RawMemoryCounters) -> MemoryUsage {
        let appPages = raw.internalPages > raw.purgeablePages ? raw.internalPages - raw.purgeablePages : 0
        let freePercent = Double(min(max(raw.freePercent, 0), 100))
        return MemoryUsage(
            total: raw.totalBytes,
            app: appPages * raw.pageSize,
            wired: raw.wiredPages * raw.pageSize,
            compressed: raw.compressorPages * raw.pageSize,
            pressureLevel: MemoryPressureLevel(rawLevel: raw.pressureLevel),
            pressure: (100 - freePercent) / 100,
            swapUsed: raw.swapUsed,
            swapTotal: raw.swapTotal,
            fileCache: raw.externalPages * raw.pageSize,
            purgeable: raw.purgeablePages * raw.pageSize
        )
    }
}

/// 通过 `host_statistics64` 采样内存。
enum MemorySampler {
    static func sample() -> MemoryUsage? {
        guard let raw = readCounters() else { return nil }
        return MemoryCalculator.usage(from: raw)
    }

    static func readCounters() -> RawMemoryCounters? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS,
              let pageSize = Sysctl.integer("hw.pagesize"),
              let total = Sysctl.integer("hw.memsize")
        else { return nil }

        let swap = readSwap()
        return RawMemoryCounters(
            pageSize: UInt64(pageSize),
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            wiredPages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            totalBytes: UInt64(total),
            pressureLevel: Sysctl.integer("kern.memorystatus_vm_pressure_level") ?? 1,
            freePercent: Sysctl.integer("kern.memorystatus_level") ?? 100,
            swapUsed: swap?.used ?? 0,
            swapTotal: swap?.total ?? 0,
            externalPages: UInt64(stats.external_page_count)
        )
    }

    /// 读取 `vm.swapusage`；失败时为 nil，按 0 显示。
    static func readSwap() -> (used: UInt64, total: UInt64)? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return (usage.xsu_used, usage.xsu_total)
    }
}
