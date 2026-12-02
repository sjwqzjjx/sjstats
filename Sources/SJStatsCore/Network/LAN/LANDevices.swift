import Foundation

/// 局域网中的一台设备。
public struct LANDevice: Sendable, Equatable, Identifiable {
    public let ip: String
    public let mac: String?
    public let hostName: String?
    public let isGateway: Bool
    public let isThisMac: Bool
    public let isRandomMAC: Bool
    /// 本机与该设备之间的连接数与累计字节（来自套接字表）。
    public let connections: Int
    public let received: UInt64
    public let sent: UInt64

    public var id: String { ip }
}

public enum LANDeviceBuilder {
    /// 只保留当前子网内已解析的单播地址；网关、本机排在最前，其余按 IP 排序。
    public static func devices(
        arp: [ARPEntry],
        network: LocalNetworkInfo?,
        names: [String: String],
        connections: [ConnectionInfo]
    ) -> [LANDevice] {
        let subnet = network?.subnet
        var traffic: [String: (count: Int, rx: UInt64, tx: UInt64)] = [:]
        for item in connections where item.record.isConnection {
            guard let host = item.record.remote?.host else { continue }
            let old = traffic[host] ?? (0, 0, 0)
            traffic[host] = (old.count + 1, old.rx + item.record.rxBytes, old.tx + item.record.txBytes)
        }

        var entries = arp.filter { entry in
            guard entry.mac != nil, !isMulticast(entry.ip) else { return false }
            guard let subnet else { return true }
            return subnet.contains(entry.ip) && !subnet.isBroadcast(entry.ip)
        }
        if let network, !entries.contains(where: { $0.ip == network.address }) {
            entries.append(ARPEntry(ip: network.address, mac: nil, interfaceIndex: 0, isPermanent: true))
        }

        let devices = Dictionary(entries.map { ($0.ip, $0) }, uniquingKeysWith: { first, _ in first }).values.map { entry in
            let usage = traffic[entry.ip] ?? (0, 0, 0)
            return LANDevice(
                ip: entry.ip,
                mac: entry.mac,
                hostName: names[entry.ip],
                isGateway: entry.ip == network?.router,
                isThisMac: entry.ip == network?.address,
                isRandomMAC: entry.mac.map(MACAddress.isRandomized) ?? false,
                connections: usage.count,
                received: usage.rx,
                sent: usage.tx
            )
        }
        return devices.sorted(by: order)
    }

    private static func order(_ lhs: LANDevice, _ rhs: LANDevice) -> Bool {
        let leftRank = lhs.isGateway ? 0 : (lhs.isThisMac ? 1 : 2)
        let rightRank = rhs.isGateway ? 0 : (rhs.isThisMac ? 1 : 2)
        if leftRank != rightRank { return leftRank < rightRank }
        return (IPv4Subnet.parse(lhs.ip) ?? 0) < (IPv4Subnet.parse(rhs.ip) ?? 0)
    }

    private static func isMulticast(_ ip: String) -> Bool {
        guard let first = ip.split(separator: ".").first.flatMap({ Int($0) }) else { return false }
        return (224...239).contains(first) || first == 255
    }
}

/// 局域网页的一次结果。
public struct LANSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let network: LocalNetworkInfo?
    public let devices: [LANDevice]
    /// 已反查到的主机名（局域网设备与拓扑中的远端主机）。
    public let names: [String: String]

    public init(timestamp: Date, network: LocalNetworkInfo?, devices: [LANDevice], names: [String: String]) {
        self.timestamp = timestamp
        self.network = network
        self.devices = devices
        self.names = names
    }

    public static let empty = LANSnapshot(timestamp: .distantPast, network: nil, devices: [], names: [:])
}

extension LANDevice {
    /// 用于排序的 IPv4 数值。
    public var ipValue: UInt32 { IPv4Subnet.parse(ip) ?? 0 }
}
