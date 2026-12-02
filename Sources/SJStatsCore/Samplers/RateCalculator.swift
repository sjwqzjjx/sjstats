/// 一组收发字节计数。
public struct ByteCounters: Sendable, Equatable {
    public let received: UInt64
    public let sent: UInt64

    public init(received: UInt64, sent: UInt64) {
        self.received = received
        self.sent = sent
    }

    public static let zero = ByteCounters(received: 0, sent: 0)
}

/// 单个网卡的累计计数与链路速率（bit/s，0 表示未知或未连接）。
public struct InterfaceCounters: Sendable, Equatable {
    public let bytes: ByteCounters
    public let linkSpeed: UInt64

    public init(bytes: ByteCounters, linkSpeed: UInt64) {
        self.bytes = bytes
        self.linkSpeed = linkSpeed
    }
}

/// 单个网卡的实时速率。
public struct InterfaceRate: Sendable, Equatable, Identifiable {
    public let name: String
    public let downloadPerSecond: Double
    public let uploadPerSecond: Double
    /// bit/s；没有链路时为 nil。
    public let linkSpeed: UInt64?

    public init(name: String, downloadPerSecond: Double, uploadPerSecond: Double, linkSpeed: UInt64?) {
        self.name = name
        self.downloadPerSecond = downloadPerSecond
        self.uploadPerSecond = uploadPerSecond
        self.linkSpeed = linkSpeed
    }

    public var id: String { name }
}

/// 纯函数：由两次累计计数求增量与速率。
public enum RateCalculator {
    /// 只计算两次都存在的键；计数回退（重置/回绕）时该项记为 0。
    public static func delta(previous: [String: ByteCounters], current: [String: ByteCounters]) -> ByteCounters {
        current.reduce(ByteCounters.zero) { sum, entry in
            guard let old = previous[entry.key] else { return sum }
            return ByteCounters(
                received: sum.received + nonNegative(old.received, entry.value.received),
                sent: sum.sent + nonNegative(old.sent, entry.value.sent)
            )
        }
    }

    /// 按网卡分别计算速率，按名称排序；新出现的网卡本轮速率为 0。
    public static func perInterface(
        previous: [String: InterfaceCounters],
        current: [String: InterfaceCounters],
        interval: Double
    ) -> [InterfaceRate] {
        current.keys.sorted().compactMap { name in
            guard let now = current[name] else { return nil }
            let delta = previous[name].map {
                ByteCounters(
                    received: nonNegative($0.bytes.received, now.bytes.received),
                    sent: nonNegative($0.bytes.sent, now.bytes.sent)
                )
            } ?? .zero
            return InterfaceRate(
                name: name,
                downloadPerSecond: perSecond(delta.received, interval: interval),
                uploadPerSecond: perSecond(delta.sent, interval: interval),
                linkSpeed: now.linkSpeed > 0 ? now.linkSpeed : nil
            )
        }
    }

    public static func perSecond(_ bytes: UInt64, interval: Double) -> Double {
        interval > 0 ? Double(bytes) / interval : 0
    }

    private static func nonNegative(_ old: UInt64, _ new: UInt64) -> UInt64 {
        new >= old ? new - old : 0
    }
}
