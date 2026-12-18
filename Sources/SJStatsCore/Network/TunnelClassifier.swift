import Darwin
import Foundation

/// 虚拟网卡（utun、ipsec、ppp 等，不含回环）上的一个地址。
public struct VirtualInterfaceAddress: Sendable, Equatable {
    public let name: String
    public let address: String
    public let netmask: String

    public init(name: String, address: String, netmask: String) {
        self.name = name
        self.address = address
        self.netmask = netmask
    }
}

/// 套接字走的路径。
public enum SocketRoute: Sendable, Equatable {
    /// 直接经物理网卡（或无法判断）。
    case direct
    /// 经虚拟网卡（代理的 TUN 模式、VPN）：同一份流量还会由代理或 VPN 进程经物理网卡再收发一次。
    case tunnel
    /// 代理在虚拟网卡上接收被转发连接的一侧，与发起连接的应用是同一份流量，属于本机内部转发。
    case relay
}

/// 判断套接字是否经过虚拟网卡。
///
/// 以 Clash 等代理的 TUN 模式为例（虚拟网卡 198.18.0.1/30）：
/// - 应用的连接本地地址是 198.18.0.1，远端是虚拟地址 → `.tunnel`；
/// - 代理在 198.18.0.1 上监听，接受的连接远端是同网段的 198.18.0.2 → `.relay`；
/// - 代理再经以太网连接真实服务器 → `.direct`。
/// 只有“本地端口是同一进程的监听端口、且远端在虚拟网卡网段内”才算转发，
/// 以免把经 VPN 进来的真实连接（远端是对端地址）误判为内部转发。
public struct TunnelClassifier: Sendable {
    private struct Network: Sendable {
        let address: [UInt8]
        let mask: [UInt8]

        func contains(_ host: [UInt8]) -> Bool {
            guard host.count == address.count, mask.count == address.count else { return false }
            return zip(zip(host, address), mask).allSatisfy { pair, mask in pair.0 & mask == pair.1 & mask }
        }
    }

    private let addresses: [String: Network]
    /// 监听套接字：pid + 本地地址 + 端口。
    private let listeners: Set<String>

    public init(interfaces: [VirtualInterfaceAddress], records: [SocketRecord]) {
        var addresses: [String: Network] = [:]
        for item in interfaces {
            guard let address = Self.bytes(item.address), let mask = Self.bytes(item.netmask) else { continue }
            addresses[Self.normalized(item.address)] = Network(address: address, mask: mask)
        }
        self.addresses = addresses
        listeners = addresses.isEmpty ? [] : Set(records.filter(\.isListening).flatMap { record in
            // 监听在通配地址上的端口同样接受虚拟网卡上的连接。
            [Self.listenerKey(pid: record.pid, host: Self.normalized(record.local.host), port: record.local.port),
             Self.listenerKey(pid: record.pid, host: "*", port: record.local.port)]
        })
    }

    public var hasVirtualInterfaces: Bool { !addresses.isEmpty }

    public func route(of record: SocketRecord) -> SocketRoute {
        let localHost = Self.normalized(record.local.host)
        guard let network = addresses[localHost] else { return .direct }
        if let remote = record.remote, let remoteBytes = Self.bytes(Self.normalized(remote.host)),
           network.contains(remoteBytes), isAccepted(record, localHost: localHost) {
            return .relay
        }
        return .tunnel
    }

    private func isAccepted(_ record: SocketRecord, localHost: String) -> Bool {
        guard record.transport == .tcp, !record.isListening else { return false }
        let exact = Self.listenerKey(pid: record.pid, host: localHost, port: record.local.port)
        let wildcard = Self.listenerKey(pid: record.pid, host: "*", port: record.local.port)
        return listeners.contains(exact) || listeners.contains(wildcard)
    }

    private static func listenerKey(pid: Int32, host: String, port: UInt16?) -> String {
        "\(pid)|\(host)|\(port.map(String.init) ?? "*")"
    }

    /// IPv4 映射的 IPv6 地址（::ffff:a.b.c.d）按 IPv4 处理；去掉 IPv6 作用域后缀。
    static func normalized(_ host: String) -> String {
        var host = host.lowercased()
        if let percent = host.firstIndex(of: "%") { host = String(host[..<percent]) }
        if host.hasPrefix("::ffff:"), host.contains(".") { host = String(host.dropFirst(7)) }
        return host
    }

    static func bytes(_ host: String) -> [UInt8]? {
        if host.contains(":") {
            var address = in6_addr()
            guard inet_pton(AF_INET6, host, &address) == 1 else { return nil }
            return withUnsafeBytes(of: address) { Array($0) }
        }
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1 else { return nil }
        return withUnsafeBytes(of: address) { Array($0) }
    }
}

public enum VirtualInterfaceReader {
    /// 读取已启用的虚拟网卡地址（非物理、非回环）。
    public static func read() -> [VirtualInterfaceAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var result: [VirtualInterfaceAddress] = []
        for pointer in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0,
                  let address = entry.ifa_addr, let netmask = entry.ifa_netmask else { continue }
            let name = String(cString: entry.ifa_name)
            guard !NetworkInterfaceFilter.isPhysical(name),
                  let host = format(address), let mask = format(netmask, family: address.pointee.sa_family)
            else { continue }
            result.append(VirtualInterfaceAddress(name: name, address: host, netmask: mask))
        }
        return result
    }

    private static func format(_ pointer: UnsafeMutablePointer<sockaddr>, family: sa_family_t? = nil) -> String? {
        let family = Int32(family ?? pointer.pointee.sa_family)
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let ok: Bool
        switch family {
        case AF_INET:
            ok = pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { addr in
                var value = addr.pointee.sin_addr
                return inet_ntop(AF_INET, &value, &buffer, socklen_t(buffer.count)) != nil
            }
        case AF_INET6:
            ok = pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { addr in
                var value = addr.pointee.sin6_addr
                return inet_ntop(AF_INET6, &value, &buffer, socklen_t(buffer.count)) != nil
            }
        default:
            ok = false
        }
        guard ok else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
