import Foundation

public enum TransportProtocol: String, Sendable, Equatable {
    case tcp = "TCP"
    case udp = "UDP"
}

/// 套接字端点。host 为 `*` 表示任意地址；port 为 nil 表示任意端口。
public struct Endpoint: Sendable, Hashable {
    public let host: String
    public let port: UInt16?

    public init(host: String, port: UInt16?) {
        self.host = host
        self.port = port
    }

    public var scope: AddressScope { AddressScope(host: host) }

    /// 显示用：IPv6 地址加方括号，例如 `[fe80::1]:443`。
    public var display: String {
        let hostText = host.contains(":") ? "[\(host)]" : host
        return port.map { "\(hostText):\($0)" } ?? "\(hostText):*"
    }
}

/// netstat 中的一个套接字。
public struct SocketRecord: Sendable, Equatable, Identifiable {
    /// 套接字代号（so_gencnt，即 netstat 的 gencnt 列），系统内唯一，用于逐轮比对。
    public let id: UInt64
    public let transport: TransportProtocol
    public let isIPv6: Bool
    public let local: Endpoint
    public let remote: Endpoint?
    /// TCP 状态；UDP 为 nil。
    public let state: String?
    public let rxBytes: UInt64
    public let txBytes: UInt64
    /// netstat 给出的进程名（最长 16 字符）。
    public let processName: String
    public let pid: Int32

    public init(
        id: UInt64,
        transport: TransportProtocol,
        isIPv6: Bool,
        local: Endpoint,
        remote: Endpoint?,
        state: String?,
        rxBytes: UInt64,
        txBytes: UInt64,
        processName: String,
        pid: Int32
    ) {
        self.id = id
        self.transport = transport
        self.isIPv6 = isIPv6
        self.local = local
        self.remote = remote
        self.state = state
        self.rxBytes = rxBytes
        self.txBytes = txBytes
        self.processName = processName
        self.pid = pid
    }

    /// TCP 处于 LISTEN，或 UDP 绑定了本地端口且没有远端；未绑定端口的 UDP 套接字不算。
    public var isListening: Bool {
        switch transport {
        case .tcp: state == "LISTEN"
        case .udp: remote == nil && local.port != nil
        }
    }

    /// 真正的连接：TCP 非监听状态，或 UDP 有远端。
    public var isConnection: Bool {
        switch transport {
        case .tcp: state != "LISTEN"
        case .udp: remote != nil
        }
    }

    /// 本机内部通信：任一端为回环地址。
    public var isLoopback: Bool {
        local.scope == .loopback || remote?.scope == .loopback
    }

    public var counters: ByteCounters { ByteCounters(received: rxBytes, sent: txBytes) }

    /// 接收字节除以校准倍数（见 ReceiveCounterCalibration）。
    public func dividingReceived(by factor: UInt64) -> SocketRecord {
        guard factor > 1 else { return self }
        return SocketRecord(
            id: id, transport: transport, isIPv6: isIPv6, local: local, remote: remote, state: state,
            rxBytes: rxBytes / factor, txBytes: txBytes, processName: processName, pid: pid
        )
    }
}

/// 地址范围。
public enum AddressScope: Sendable, Equatable {
    case loopback
    case local
    case `public`
    case unspecified

    public init(host: String) {
        let lower = host.lowercased()
        if lower == "*" || lower.isEmpty || lower == "0.0.0.0" || lower == "::" {
            self = .unspecified
        } else if lower.hasPrefix("127.") || lower == "::1" || lower == "localhost" {
            self = .loopback
        } else if lower.contains(":") {
            self = Self.isLocalIPv6(lower) ? .local : .public
        } else {
            self = Self.isLocalIPv4(lower) ? .local : .public
        }
    }

    private static func isLocalIPv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (10, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        case (100, 64...127): return true // 运营商级 NAT
        default: return false
        }
    }

    /// 链路本地 fe80::/10 与唯一本地 fc00::/7。
    private static func isLocalIPv6(_ host: String) -> Bool {
        ["fe8", "fe9", "fea", "feb", "fc", "fd"].contains { host.hasPrefix($0) }
    }
}

/// 常见端口的服务名。
public enum PortService {
    private static let tcp: [UInt16: String] = [
        20: "ftp-data", 21: "ftp", 22: "ssh", 23: "telnet", 25: "smtp", 53: "dns", 80: "http",
        110: "pop3", 143: "imap", 443: "https", 465: "smtps", 587: "submission", 993: "imaps",
        995: "pop3s", 1080: "socks", 3306: "mysql", 3389: "rdp", 5223: "apns", 5432: "postgres",
        5900: "vnc", 6379: "redis", 7890: "proxy", 7897: "proxy", 8080: "http-alt", 8443: "https-alt",
        27017: "mongodb",
    ]
    private static let udp: [UInt16: String] = [
        53: "dns", 67: "dhcp", 68: "dhcp", 123: "ntp", 137: "netbios", 138: "netbios",
        443: "quic", 500: "ipsec", 1900: "ssdp", 3478: "stun", 4500: "ipsec-nat", 5353: "mdns",
    ]

    public static func name(port: UInt16, transport: TransportProtocol) -> String? {
        transport == .tcp ? tcp[port] : udp[port]
    }
}
