import CFNetwork
import Foundation

/// 一个公网出口地址及其大致位置（位置可能缺失）。
public struct IPLocation: Sendable, Equatable {
    public let ip: String
    public let countryCode: String?
    public let country: String?
    public let region: String?
    public let city: String?
    public let isp: String?

    public init(
        ip: String,
        countryCode: String? = nil,
        country: String? = nil,
        region: String? = nil,
        city: String? = nil,
        isp: String? = nil
    ) {
        self.ip = ip
        self.countryCode = countryCode
        self.country = country
        self.region = region
        self.city = city
        self.isp = isp
    }

    /// 简短位置“国家 · 城市”（无城市时用地区），用于空间有限的地方。
    public func shortSummary(language: ResolvedLanguage = Localizer.language) -> String? {
        let parts = shortParts(language: language)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 国家与城市（无城市时用地区），同名只保留一个，最多两项；菜单栏按行显示。
    public func shortParts(language: ResolvedLanguage = Localizer.language) -> [String] {
        let place = (city?.isEmpty == false ? city : nil) ?? region
        return Self.distinct([countryName(language: language), place])
    }

    /// 完整位置与运营商，用于悬停提示。
    public func detailText(language: ResolvedLanguage = Localizer.language) -> String {
        [ip, summary(language: language), isp].compactMap { $0 }.joined(separator: "\n")
    }

    /// “国家 · 地区 · 城市”，国家名按界面语言本地化，重复项只保留一个；无位置时为 nil。
    public func summary(language: ResolvedLanguage = Localizer.language) -> String? {
        let parts = Self.distinct([countryName(language: language), region, city])
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 系统把 CN 显示为“中国大陆 / China mainland”，港澳带“特别行政区”，这里按通常叫法显示。
    private func countryName(language: ResolvedLanguage) -> String? {
        guard let countryCode else { return country }
        let english = language == .english
        switch countryCode.uppercased() {
        case "CN": return english ? "China" : "中国"
        case "HK": return english ? "Hong Kong" : "中国香港"
        case "MO": return english ? "Macao" : "中国澳门"
        default:
            return Locale(identifier: english ? "en_US" : "zh_CN").localizedString(forRegionCode: countryCode) ?? country
        }
    }

    /// 去掉空白项与重复项（不区分大小写），保持顺序。
    private static func distinct(_ candidates: [String?]) -> [String] {
        var parts: [String] = []
        for part in candidates {
            guard let part = part?.trimmingCharacters(in: .whitespaces), !part.isEmpty,
                  !parts.contains(where: { $0.caseInsensitiveCompare(part) == .orderedSame })
            else { continue }
            parts.append(part)
        }
        return parts
    }
}

/// 检测到的代理方式。
public enum ProxyKind: Sendable, Equatable {
    /// TUN 模式或 VPN：存在带地址的隧道网卡。
    case tunnel
    /// 系统设置里的 HTTP / HTTPS / SOCKS 代理或自动代理配置。
    case system
}

/// 公网地址查询结果：普通请求看到的出口，以及开启代理时绕过代理查到的真实出口。
public struct PublicAddressReport: Sendable, Equatable {
    public let visible: IPLocation
    public let direct: IPLocation?
    public let proxy: ProxyKind?

    public init(visible: IPLocation, direct: IPLocation? = nil, proxy: ProxyKind? = nil) {
        self.visible = visible
        self.direct = direct
        self.proxy = proxy
    }

    /// 真实出口与普通请求的出口不同，说明流量确实经过了代理。
    public var isProxied: Bool {
        guard let direct else { return false }
        return direct.ip != visible.ip
    }
}

public enum ProxyDetector {
    /// 隧道网卡名前缀（代理 TUN、系统 VPN、WireGuard 等）。桥接、AWDL 等不算。
    private static let tunnelPrefixes = ["utun", "ipsec", "ppp", "tun", "tap", "wg"]

    public static func current() -> ProxyKind? {
        let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:]
        return detect(virtualInterfaces: VirtualInterfaceReader.read(), proxySettings: settings)
    }

    /// 隧道网卡要有 IPv4 或非链路本地的 IPv6 地址；系统里常驻的 utun（iCloud 等）只有 fe80 地址。
    public static func detect(virtualInterfaces: [VirtualInterfaceAddress], proxySettings: [String: Any]) -> ProxyKind? {
        let hasTunnel = virtualInterfaces.contains { item in
            tunnelPrefixes.contains { item.name.hasPrefix($0) }
                && !item.address.lowercased().hasPrefix("fe80")
                && !item.address.hasPrefix("169.254.")
        }
        if hasTunnel { return .tunnel }
        let keys = ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable"]
        let enabled = keys.contains { (proxySettings[$0] as? NSNumber)?.intValue == 1 }
        return enabled ? .system : nil
    }
}

/// 解析 api.ip.sb 的 geoip JSON。
public enum IPGeoParser {
    private struct Payload: Decodable {
        let ip: String?
        let country_code: String?
        let country: String?
        let region: String?
        let city: String?
        let isp: String?
        let organization: String?
    }

    public static func parse(_ data: Data) -> IPLocation? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              let ip = payload.ip.flatMap({ PublicIPParser.parse(Data($0.utf8)) })
        else { return nil }
        return IPLocation(
            ip: ip,
            countryCode: payload.country_code,
            country: payload.country,
            region: payload.region,
            city: payload.city,
            isp: payload.isp ?? payload.organization
        )
    }
}

/// 解析 DNS-over-HTTPS 的 JSON 应答（阿里 / Cloudflare 格式相同），取第一个 A 记录。
public enum DoHAnswerParser {
    private struct Payload: Decodable {
        struct Answer: Decodable {
            let type: Int
            let data: String
        }
        let Status: Int?
        let Answer: [Answer]?
    }

    public static func firstIPv4(_ data: Data) -> String? {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data), payload.Status ?? 0 == 0 else {
            return nil
        }
        for answer in payload.Answer ?? [] where answer.type == 1 {
            var address = in_addr()
            if inet_pton(AF_INET, answer.data, &address) == 1 { return answer.data }
        }
        return nil
    }
}

/// 最简 HTTP/1.x 响应解析（支持分块编码），只接受 200。
public enum HTTPResponseParser {
    public static func body(_ data: Data) -> Data? {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return nil }
        let head = String(decoding: data[..<range.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let status = lines.first?.split(separator: " ")
        guard let status, status.count >= 2, status[0].hasPrefix("HTTP/"), status[1] == "200" else { return nil }
        let body = Data(data[range.upperBound...])
        let chunked = lines.dropFirst().contains {
            let lower = $0.lowercased()
            return lower.hasPrefix("transfer-encoding:") && lower.contains("chunked")
        }
        return chunked ? dechunk(body) : body
    }

    static func dechunk(_ data: Data) -> Data? {
        var result = Data()
        var index = data.startIndex
        let crlf = Data("\r\n".utf8)
        while index < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: index..<data.endIndex) else { return nil }
            let sizeText = String(decoding: data[index..<lineEnd.lowerBound], as: UTF8.self)
                .split(separator: ";").first.map(String.init) ?? ""
            guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16) else { return nil }
            if size == 0 { return result }
            let start = lineEnd.upperBound
            guard data.distance(from: start, to: data.endIndex) >= size else { return nil }
            let end = data.index(start, offsetBy: size)
            result.append(data[start..<end])
            index = data.index(end, offsetBy: 2, limitedBy: data.endIndex) ?? data.endIndex
        }
        return result
    }
}

/// 公网出口的刷新节奏：成功后按固定间隔，失败后短间隔重试并逐次加倍，避免反复访问外部服务。
public enum PublicIPRefreshPolicy {
    /// 成功后的最短查询间隔，也是失败重试的最长间隔。
    public static let interval: TimeInterval = 300
    static let firstRetry: TimeInterval = 30

    public static func isDue(lastAttempt: Date?, failures: Int, proxyChanged: Bool, now: Date) -> Bool {
        guard let lastAttempt, !proxyChanged else { return true }
        return now.timeIntervalSince(lastAttempt) >= delay(failures: failures)
    }

    static func delay(failures: Int) -> TimeInterval {
        guard failures > 0 else { return interval }
        return min(interval, firstRetry * pow(2, Double(failures - 1)))
    }
}

/// 公网出口查询：普通请求（经代理时即代理出口）+ 位置；检测到代理时再绕过代理查真实出口。
public enum PublicAddressFetcher {
    public static let geoHost = "api.ip.sb"

    public static func fetch(proxy: ProxyKind?, timeout: TimeInterval = 5) async -> PublicAddressReport? {
        guard let visibleIP = await PublicIPParser.fetch(timeout: timeout) else { return nil }
        async let visibleGeo = lookup(visibleIP, timeout: timeout)
        async let direct = proxy == nil ? nil : DirectHTTPSClient.fetchDirectLocation(timeout: timeout)
        let geo = await visibleGeo
        let visible = geo?.ip == visibleIP ? geo! : IPLocation(ip: visibleIP)
        return PublicAddressReport(visible: visible, direct: await direct, proxy: proxy)
    }

    /// 按 IP 查位置（普通请求，不携带其他信息）。
    static func lookup(_ ip: String, timeout: TimeInterval) async -> IPLocation? {
        guard let url = URL(string: "https://\(geoHost)/geoip/\(ip)") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("SJStats", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return IPGeoParser.parse(data)
    }
}
