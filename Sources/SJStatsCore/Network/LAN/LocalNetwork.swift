import Darwin
import Foundation
import SystemConfiguration

/// IPv4 子网。
public struct IPv4Subnet: Sendable, Equatable, CustomStringConvertible {
    public let address: UInt32
    public let mask: UInt32

    public init?(address: String, netmask: String) {
        guard let address = Self.parse(address), let mask = Self.parse(netmask) else { return nil }
        self.address = address
        self.mask = mask
    }

    public var prefixLength: Int { mask.nonzeroBitCount }
    public var network: UInt32 { address & mask }
    public var broadcast: UInt32 { network | ~mask }

    public var description: String { "\(Self.format(network))/\(prefixLength)" }

    public func contains(_ ip: String) -> Bool {
        Self.parse(ip).map { $0 & mask == network } ?? false
    }

    public func isBroadcast(_ ip: String) -> Bool {
        Self.parse(ip) == broadcast
    }

    /// 可扫描的主机地址（不含网络号、广播地址与 excluding）；数量超过 limit 时返回 nil。
    public func scanTargets(excluding: String?, limit: Int) -> [String]? {
        let hostCount = Int(~mask)
        guard hostCount > 1, hostCount - 1 <= limit else { return nil }
        let excluded = excluding.flatMap(Self.parse)
        return (network + 1..<broadcast).filter { $0 != excluded }.map(Self.format)
    }

    static func parse(_ text: String) -> UInt32? {
        var address = in_addr()
        guard inet_pton(AF_INET, text, &address) == 1 else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }

    static func format(_ value: UInt32) -> String {
        [24, 16, 8, 0].map { String((value >> $0) & 0xFF) }.joined(separator: ".")
    }
}

/// 本机当前的主网络。
public struct LocalNetworkInfo: Sendable, Equatable {
    public let interfaceName: String
    public let address: String
    public let netmask: String
    public let router: String?

    public init(interfaceName: String, address: String, netmask: String, router: String?) {
        self.interfaceName = interfaceName
        self.address = address
        self.netmask = netmask
        self.router = router
    }

    public var subnet: IPv4Subnet? { IPv4Subnet(address: address, netmask: netmask) }
}

enum LocalNetworkReader {
    /// 主网卡与网关来自 SystemConfiguration，地址与掩码来自 getifaddrs。
    static func read() -> LocalNetworkInfo? {
        guard let store = SCDynamicStoreCreate(nil, "SJStats" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
              let interface = global["PrimaryInterface"] as? String,
              let (address, netmask) = ipv4Address(of: interface)
        else { return nil }
        return LocalNetworkInfo(
            interfaceName: interface, address: address, netmask: netmask, router: global["Router"] as? String
        )
    }

    private static func ipv4Address(of interface: String) -> (String, String)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let item = pointer.pointee
            guard String(cString: item.ifa_name) == interface,
                  let address = item.ifa_addr, Int32(address.pointee.sa_family) == AF_INET,
                  let mask = item.ifa_netmask
            else { continue }
            return (text(of: address), text(of: mask))
        }
        return nil
    }

    private static func text(of address: UnsafeMutablePointer<sockaddr>) -> String {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
            IPv4Subnet.format(UInt32(bigEndian: pointer.pointee.sin_addr.s_addr))
        }
    }
}

/// 局域网扫描：向网段内每个地址发送一个 UDP 探测包（discard 端口），
/// 促使系统完成地址解析，随后即可在 ARP 表中看到在线设备。
enum LANScanner {
    static func probe(_ targets: [String]) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        defer { close(fd) }
        var payload: UInt8 = 0
        for target in targets {
            guard let value = IPv4Subnet.parse(target) else { continue }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(9).bigEndian
            address.sin_addr = in_addr(s_addr: value.bigEndian)
            _ = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, &payload, 1, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }
}
