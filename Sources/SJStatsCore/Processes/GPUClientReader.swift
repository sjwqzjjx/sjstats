import Foundation
import IOKit

/// 从 IOKit 读取 GPU 加速器各用户客户端的累计 GPU 时间。
///
/// Apple Silicon 上加速器为 `AGXAccelerator`（`IOAccelerator` 子类），其子节点 IOUserClient
/// 带 `IOUserClientCreator`（"pid N, 名称"）与 `AppUsage`（含 `accumulatedGPUTime`，纳秒）。
/// 这些字段并非公开接口，读不到时返回 nil，界面隐藏 GPU 列。
enum GPUClientReader {
    static func read() -> [GPUClientRecord]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
            == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var records: [GPUClientRecord] = []
        var sawUsageField = false
        while case let accelerator = IOIteratorNext(iterator), accelerator != 0 {
            defer { IOObjectRelease(accelerator) }
            for client in children(of: accelerator) {
                defer { IOObjectRelease(client) }
                guard let record = record(of: client) else { continue }
                sawUsageField = true
                records.append(record)
            }
        }
        return sawUsageField ? records : nil
    }

    private static func children(of entry: io_registry_entry_t) -> [io_object_t] {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [io_object_t] = []
        while case let child = IOIteratorNext(iterator), child != 0 {
            result.append(child)
        }
        return result
    }

    private static func record(of client: io_object_t) -> GPUClientRecord? {
        guard let creator = property(client, "IOUserClientCreator") as? String,
              let pid = GPUClientParser.pid(fromCreator: creator),
              let time = GPUClientParser.accumulatedTime(appUsage: property(client, "AppUsage") as? [Any])
        else { return nil }
        var entryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(client, &entryID) == KERN_SUCCESS else { return nil }
        return GPUClientRecord(clientID: entryID, pid: pid, accumulatedNanoseconds: time)
    }

    private static func property(_ entry: io_object_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
