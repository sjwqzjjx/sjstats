import CoreWLAN
import Darwin
import Foundation
import SystemConfiguration

public enum NetworkInterfaceKind: Sendable, Equatable {
    case ethernet
    case wifi
    case cellular
    case other

    /// 由 SCNetworkInterface 的类型字符串映射。
    public init(systemType: String) {
        switch systemType {
        case "Ethernet": self = .ethernet
        case "IEEE80211": self = .wifi
        case "WWAN": self = .cellular
        default: self = .other
        }
    }
}

public enum WiFiBand {
    /// CWChannelBand 的原始值：1 = 2.4 GHz，2 = 5 GHz，3 = 6 GHz。
    public static func label(rawBand: Int) -> String? {
        switch rawBand {
        case 1: "2.4 GHz"
        case 2: "5 GHz"
        case 3: "6 GHz"
        default: nil
        }
    }
}

/// 一块已连接的物理网卡。
public struct NetworkInterfaceInfo: Sendable, Equatable, Identifiable {
    public let bsdName: String
    public let displayName: String
    public let kind: NetworkInterfaceKind
    public let ipv4: String
    /// Wi-Fi 的发送速率（Mb/s）与频段；系统未提供（未连接或缺少权限）时为 nil。
    public let wifiRate: Double?
    public let wifiBand: String?

    public var id: String { bsdName }
}

/// 网络面板顶部的概况：已连接网卡与“本机 → 路由器 → 公网”路径。
public struct NetworkOverview: Sendable, Equatable {
    public let interfaces: [NetworkInterfaceInfo]
    public let internalIP: String?
    public let router: String?

    public static let empty = NetworkOverview(interfaces: [], internalIP: nil, router: nil)
}

public enum NetworkOverviewReader {
    /// 读取已连接（有 IPv4 地址）的物理网卡；主网卡排在最前。
    public static func read() -> NetworkOverview {
        let primary = LocalNetworkReader.read()
        let addresses = ipv4Addresses()
        let wifi = CWWiFiClient.shared().interface()
        let interfaces = ((SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? []).compactMap { item -> NetworkInterfaceInfo? in
            guard let bsd = SCNetworkInterfaceGetBSDName(item) as String?,
                  NetworkInterfaceFilter.isPhysical(bsd),
                  let ipv4 = addresses[bsd]
            else { return nil }
            let kind = NetworkInterfaceKind(systemType: SCNetworkInterfaceGetInterfaceType(item) as String? ?? "")
            let isWiFi = kind == .wifi && wifi?.interfaceName == bsd
            let rate = isWiFi ? wifi?.transmitRate() : nil
            return NetworkInterfaceInfo(
                bsdName: bsd,
                displayName: SCNetworkInterfaceGetLocalizedDisplayName(item) as String? ?? bsd,
                kind: kind,
                ipv4: ipv4,
                wifiRate: rate.flatMap { $0 > 0 ? $0 : nil },
                wifiBand: isWiFi ? wifi?.wlanChannel().flatMap { WiFiBand.label(rawBand: $0.channelBand.rawValue) } : nil
            )
        }
        let sorted = interfaces.sorted { lhs, rhs in
            (lhs.bsdName == primary?.interfaceName ? 0 : 1, lhs.bsdName) < (rhs.bsdName == primary?.interfaceName ? 0 : 1, rhs.bsdName)
        }
        return NetworkOverview(interfaces: sorted, internalIP: primary?.address, router: primary?.router)
    }

    private static func ipv4Addresses() -> [String: String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [:] }
        defer { freeifaddrs(list) }
        var result: [String: String] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let item = pointer.pointee
            let flags = Int32(item.ifa_flags)
            guard let address = item.ifa_addr, Int32(address.pointee.sa_family) == AF_INET,
                  flags & IFF_UP != 0, flags & IFF_RUNNING != 0
            else { continue }
            let name = String(cString: item.ifa_name)
            if result[name] == nil {
                result[name] = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    IPv4Subnet.format(UInt32(bigEndian: $0.pointee.sin_addr.s_addr))
                }
            }
        }
        return result
    }
}

/// 公网 IP 查询（可在设置中关闭）。只发送一个不带任何参数的 GET 请求。
public enum PublicIPParser {
    public static let endpoint = URL(string: "https://api.ipify.org")!

    /// 只接受合法的 IPv4 / IPv6 文本，避免把错误页面当成地址显示。
    public static func parse(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 45 else { return nil }
        var v4 = in_addr()
        var v6 = in6_addr()
        guard inet_pton(AF_INET, text, &v4) == 1 || inet_pton(AF_INET6, text, &v6) == 1 else { return nil }
        return text
    }

    public static func fetch(timeout: TimeInterval = 5) async -> String? {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("SJStats", forHTTPHeaderField: "User-Agent")
        // 每次用新会话：复用的连接可能建立于代理开关之前，查到的会是旧出口。
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return parse(data)
    }
}
