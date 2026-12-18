import Foundation

/// GPU 加速器下一个用户客户端（IOUserClient）的累计 GPU 时间。
public struct GPUClientRecord: Sendable, Equatable {
    /// 注册表条目编号，客户端存续期间不变，用于逐轮比对。
    public let clientID: UInt64
    public let pid: Int32
    /// `AppUsage` 各条目 `accumulatedGPUTime` 之和（纳秒）。
    public let accumulatedNanoseconds: UInt64

    public init(clientID: UInt64, pid: Int32, accumulatedNanoseconds: UInt64) {
        self.clientID = clientID
        self.pid = pid
        self.accumulatedNanoseconds = accumulatedNanoseconds
    }
}

/// 纯函数：解析 IOUserClient 的属性。
public enum GPUClientParser {
    /// `"pid 174, WindowServer"` → 174；格式不符时为 nil。
    public static func pid(fromCreator creator: String) -> Int32? {
        guard creator.hasPrefix("pid ") else { return nil }
        let digits = creator.dropFirst(4).prefix { $0 != "," }
        guard let pid = Int32(digits.trimmingCharacters(in: .whitespaces)), pid >= 0 else { return nil }
        return pid
    }

    /// `AppUsage` 数组中各条目 `accumulatedGPUTime` 之和；属性缺失时为 nil。
    public static func accumulatedTime(appUsage: [Any]?) -> UInt64? {
        guard let appUsage else { return nil }
        return appUsage.reduce(UInt64(0)) { sum, item in
            guard let entry = item as? [String: Any],
                  let value = entry["accumulatedGPUTime"] as? NSNumber
            else { return sum }
            return sum &+ value.uint64Value
        }
    }
}

/// 纯函数：由两次采样的累计 GPU 时间计算各进程占用。
public enum GPUUsageCalculator {
    /// 返回 pid → 占用比例（1.0 表示 GPU 在整段时间内都被该进程占用）。
    /// 按客户端求差，避免客户端关闭时进程累计值倒退；新客户端的累计时间全部发生在本段内，整段计入。
    public static func usage(
        previous: [UInt64: UInt64]?,
        current: [GPUClientRecord],
        interval: TimeInterval
    ) -> [Int32: Double] {
        guard let previous, interval > 0 else { return [:] }
        let nanoseconds = interval * 1_000_000_000
        var busy: [Int32: UInt64] = [:]
        for record in current {
            let before = previous[record.clientID] ?? 0
            let delta = record.accumulatedNanoseconds >= before ? record.accumulatedNanoseconds - before : 0
            busy[record.pid, default: 0] &+= delta
        }
        return busy.mapValues { Double($0) / nanoseconds }
    }

    public static func baseline(_ records: [GPUClientRecord]) -> [UInt64: UInt64] {
        Dictionary(records.map { ($0.clientID, $0.accumulatedNanoseconds) }, uniquingKeysWith: { first, _ in first })
    }

    /// 把按 pid 的占用对齐到当前进程；没有 GPU 客户端的进程记为 0。
    public static func align(_ usage: [Int32: Double], to keys: [ProcessKey]) -> [ProcessKey: Double] {
        Dictionary(keys.map { ($0, usage[$0.pid] ?? 0) }, uniquingKeysWith: { first, _ in first })
    }
}
