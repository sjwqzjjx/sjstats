import Foundation
import IOKit

/// 启动卷容量 + 所有块设备的读写速率。
struct DiskSampler {
    /// 读容量约需数毫秒且变化缓慢，按此间隔刷新。
    static let capacityRefreshInterval: TimeInterval = 30

    private var previous: ByteCounters?
    private var previousTime: Date?
    private var cachedCapacity: (total: UInt64, available: UInt64)?
    private var capacityReadAt: Date?

    mutating func sample(now: Date) -> DiskUsage? {
        guard let capacity = capacity(now: now) else { return nil }
        let current = Self.readIOCounters()
        defer {
            previous = current
            previousTime = now
        }

        var readRate = 0.0
        var writeRate = 0.0
        if let current, let previous, let previousTime {
            let delta = RateCalculator.delta(previous: ["disk": previous], current: ["disk": current])
            let interval = now.timeIntervalSince(previousTime)
            readRate = RateCalculator.perSecond(delta.received, interval: interval)
            writeRate = RateCalculator.perSecond(delta.sent, interval: interval)
        }
        return DiskUsage(
            total: capacity.total,
            available: capacity.available,
            readPerSecond: readRate,
            writePerSecond: writeRate
        )
    }

    private mutating func capacity(now: Date) -> (total: UInt64, available: UInt64)? {
        if let cachedCapacity, let capacityReadAt,
           now.timeIntervalSince(capacityReadAt) < Self.capacityRefreshInterval {
            return cachedCapacity
        }
        // 读取失败时沿用旧值，下一轮再试。
        guard let fresh = Self.readCapacity() else { return cachedCapacity }
        cachedCapacity = fresh
        capacityReadAt = now
        return fresh
    }

    /// “可用”采用 Finder 口径（含可清除空间）。
    static func readCapacity() -> (total: UInt64, available: UInt64)? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage,
              total > 0
        else { return nil }
        return (UInt64(total), UInt64(max(0, available)))
    }

    /// 累计读写字节，received 表示读、sent 表示写。
    static func readIOCounters() -> ByteCounters? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var read: UInt64 = 0
        var written: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            // 磁盘映像（dmg 等）的读写最终落在承载它的物理磁盘上，再算一次会重复。
            guard !isVirtualDevice(driver: service) else { continue }
            guard let property = IORegistryEntryCreateCFProperty(
                service, "Statistics" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any] else { continue }
            read += (property["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            written += (property["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        return ByteCounters(received: read, sent: written)
    }

    private static func isVirtualDevice(driver: io_object_t) -> Bool {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(driver, kIOServicePlane, &parent) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(parent) }
        let characteristics = IORegistryEntryCreateCFProperty(
            parent, "Protocol Characteristics" as CFString, kCFAllocatorDefault, 0
        )?.takeRetainedValue() as? [String: Any]
        return DiskDeviceFilter.isVirtual(protocolCharacteristics: characteristics)
    }
}

public enum DiskDeviceFilter {
    /// 块设备的“Protocol Characteristics”中物理接口为“Virtual Interface”的是磁盘映像等虚拟设备。
    public static func isVirtual(protocolCharacteristics: [String: Any]?) -> Bool {
        (protocolCharacteristics?["Physical Interconnect"] as? String) == "Virtual Interface"
    }
}
