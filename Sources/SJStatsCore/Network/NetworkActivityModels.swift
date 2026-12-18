import Foundation

/// 某一时刻的上下行速率（字节/秒）。
public struct TrafficPoint: Sendable, Equatable {
    public let download: Double
    public let upload: Double

    public init(download: Double, upload: Double) {
        self.download = download
        self.upload = upload
    }

    public static let zero = TrafficPoint(download: 0, upload: 0)
}

/// 应用（或独立进程）的身份信息，与进程页的归组一致。
public struct AppIdentity: Sendable, Equatable {
    public let id: String
    public let name: String
    public let bundlePath: String?
    public let iconPath: String?
    public let appPid: Int32?
    public let category: ProcessCategory

    public init(group: ProcessGroup) {
        id = group.id
        name = group.name
        bundlePath = group.bundlePath
        iconPath = group.iconPath
        appPid = group.appPid
        category = group.category
    }
}

/// 一个应用的网络活动。
public struct AppTraffic: Sendable, Equatable, Identifiable {
    public let identity: AppIdentity
    public let pids: [Int32]
    public let current: TrafficPoint
    /// 本次运行（自 SJStats 启动）累计，不含回环。
    public let session: ByteCounters
    public let connections: Int
    /// 最近若干次采样的速率，旧在前。
    public let history: [TrafficPoint]
    /// 本轮有经代理（TUN）或 VPN 的连接：这部分流量还会计入代理 / VPN 进程。
    public let usesTunnel: Bool
    /// 本身是代理或 VPN：它经物理网卡收发的流量包含了其他应用经它转发的部分。
    public let relaysTunnel: Bool

    public init(
        identity: AppIdentity,
        pids: [Int32],
        current: TrafficPoint,
        session: ByteCounters,
        connections: Int,
        history: [TrafficPoint],
        usesTunnel: Bool = false,
        relaysTunnel: Bool = false
    ) {
        self.identity = identity
        self.pids = pids
        self.current = current
        self.session = session
        self.connections = connections
        self.history = history
        self.usesTunnel = usesTunnel
        self.relaysTunnel = relaysTunnel
    }

    public var id: String { identity.id }
    public var isActive: Bool { current.download > 0 || current.upload > 0 }
}

/// 一个套接字及其归属应用与速率。
public struct ConnectionInfo: Sendable, Equatable, Identifiable {
    public let record: SocketRecord
    public let app: AppIdentity?
    public let rate: TrafficPoint
    /// 套接字所属进程（含启动时间与是否属于当前用户），用于安全地结束进程。
    public let process: ProcessEntry?
    public let route: SocketRoute

    public init(
        record: SocketRecord, app: AppIdentity?, rate: TrafficPoint,
        process: ProcessEntry? = nil, route: SocketRoute = .direct
    ) {
        self.record = record
        self.app = app
        self.rate = rate
        self.process = process
        self.route = route
    }

    public var id: UInt64 { record.id }
    /// 本机内部通信：回环，或代理在虚拟网卡上转发的一侧。不计入应用流量。
    public var isInternal: Bool { record.isLoopback || route == .relay }

    // 以下属性供表格排序使用。
    public var appName: String { app?.name ?? record.processName }
    public var remoteText: String { record.remote?.display ?? "—" }
    public var localText: String { record.local.display }
    public var stateText: String { record.state ?? "—" }
    public var downloadRate: Double { rate.download }
    public var uploadRate: Double { rate.upload }
    public var totalReceived: UInt64 { record.rxBytes }
    public var totalSent: UInt64 { record.txBytes }
    public var localPort: Int { Int(record.local.port ?? 0) }
}

public struct NetworkActivitySnapshot: Sendable, Equatable {
    public let timestamp: Date
    /// 按当前总速率降序，其次按本次累计。
    public let apps: [AppTraffic]
    /// 全部套接字（含监听）。
    public let connections: [ConnectionInfo]

    public init(timestamp: Date, apps: [AppTraffic], connections: [ConnectionInfo]) {
        self.timestamp = timestamp
        self.apps = apps
        self.connections = connections
    }

    public var listeners: [ConnectionInfo] { connections.filter(\.record.isListening) }
    public var activeConnections: [ConnectionInfo] { connections.filter(\.record.isConnection) }

    public static let empty = NetworkActivitySnapshot(timestamp: .distantPast, apps: [], connections: [])
}
