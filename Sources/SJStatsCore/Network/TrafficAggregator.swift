import Foundation

public enum SocketDeltaCalculator {
    /// 一轮采样后留作下一轮比对的基线。
    public struct Baseline: Sendable, Equatable {
        /// 编号唯一的套接字的累计计数。
        public let counters: [UInt64: ByteCounters]
        /// 本轮出现过的全部编号（含重复编号）。
        public let seen: Set<UInt64>
    }

    /// 重复编号无法确定对应关系，不写入基数，只记为“已出现”。
    public static func baseline(for records: [SocketRecord]) -> Baseline {
        let counts = Dictionary(records.map { ($0.id, 1) }, uniquingKeysWith: +)
        var counters: [UInt64: ByteCounters] = [:]
        for record in records where counts[record.id] == 1 {
            counters[record.id] = record.counters
        }
        return Baseline(counters: counters, seen: Set(counts.keys))
    }

    /// 本轮各套接字的增量。previous 为 nil（首轮）时返回空。
    /// 上一轮没出现过的套接字是两轮之间新建的，其累计值全部算作本轮增量；
    /// 上一轮出现过却没有可靠基数的（编号重复）不计，避免把累计值当成增量。
    public static func deltas(
        previous: [UInt64: ByteCounters]?,
        seen: Set<UInt64> = [],
        current: [SocketRecord]
    ) -> [UInt64: ByteCounters] {
        guard let previous else { return [:] }
        let counts = Dictionary(current.map { ($0.id, 1) }, uniquingKeysWith: +)
        var result: [UInt64: ByteCounters] = [:]
        for record in current where counts[record.id] == 1 {
            let old: ByteCounters
            if let known = previous[record.id] {
                old = known
            } else if seen.contains(record.id) {
                continue
            } else {
                old = .zero
            }
            result[record.id] = ByteCounters(
                received: record.rxBytes >= old.received ? record.rxBytes - old.received : 0,
                sent: record.txBytes >= old.sent ? record.txBytes - old.sent : 0
            )
        }
        return result
    }
}

/// 网络记录的保留策略。
public enum NetworkRetention {
    /// 独立进程（命令行、一次性进程）每次运行都是新编号，不在场超过保留时长即淘汰；
    /// 应用组数量有限，保留“本次”累计。
    public static func expired(lastSeen: [String: Date], now: Date, ttl: TimeInterval) -> Set<String> {
        Set(lastSeen.filter { id, seen in id.hasPrefix("pid:") && now.timeIntervalSince(seen) > ttl }.keys)
    }
}

/// 单个进程本轮的流量与连接数。
public struct PidTraffic: Sendable, Equatable {
    /// 不含回环。
    public let delta: ByteCounters
    /// 连接数量（不含监听与未绑定的套接字）。
    public let connections: Int

    public init(delta: ByteCounters, connections: Int) {
        self.delta = delta
        self.connections = connections
    }
}

public enum TrafficAggregator {
    public static func perPid(records: [SocketRecord], deltas: [UInt64: ByteCounters]) -> [Int32: PidTraffic] {
        var result: [Int32: PidTraffic] = [:]
        for record in records {
            let existing = result[record.pid] ?? PidTraffic(delta: .zero, connections: 0)
            let delta = record.isLoopback ? .zero : (deltas[record.id] ?? .zero)
            result[record.pid] = PidTraffic(
                delta: ByteCounters(
                    received: existing.delta.received + delta.received,
                    sent: existing.delta.sent + delta.sent
                ),
                connections: existing.connections + (record.isConnection ? 1 : 0)
            )
        }
        return result
    }
}
