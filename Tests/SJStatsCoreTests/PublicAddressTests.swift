import Foundation
@testable import SJStatsCore
import Testing

@Suite("公网出口与代理识别")
struct PublicAddressTests {
    @Test("解析 ip.sb 的位置 JSON")
    func parsesGeo() throws {
        let json = #"{"region":"Guangdong","isp":"China Telecom","city":"Shenzhen","ip":"203.0.113.7","country":"China","country_code":"CN"}"#
        let location = try #require(IPGeoParser.parse(Data(json.utf8)))
        #expect(location.ip == "203.0.113.7")
        #expect(location.isp == "China Telecom")
        #expect(location.summary(language: .chinese) == "中国 · Guangdong · Shenzhen")
        #expect(location.summary(language: .english) == "China · Guangdong · Shenzhen")
    }

    @Test("非法 IP 或错误页面不当作结果")
    func rejectsInvalidGeo() {
        #expect(IPGeoParser.parse(Data(#"{"ip":"<html>","country":"X"}"#.utf8)) == nil)
        #expect(IPGeoParser.parse(Data("not json".utf8)) == nil)
    }

    @Test("位置摘要去重、缺失时为空")
    func summaryDeduplicates() {
        let city = IPLocation(ip: "198.51.100.1", countryCode: "SG", region: "Singapore", city: "Singapore")
        #expect(city.summary(language: .chinese) == "新加坡 · Singapore")
        #expect(IPLocation(ip: "198.51.100.1").summary() == nil)
    }

    @Test("只有出口不同才算经过代理")
    func proxiedOnlyWhenDifferent() {
        let visible = IPLocation(ip: "198.51.100.1")
        #expect(PublicAddressReport(visible: visible, direct: IPLocation(ip: "203.0.113.7"), proxy: .tunnel).isProxied)
        #expect(!PublicAddressReport(visible: visible, direct: IPLocation(ip: "198.51.100.1"), proxy: .tunnel).isProxied)
        #expect(!PublicAddressReport(visible: visible, proxy: .system).isProxied)
    }

    @Test("TUN / VPN 网卡需带可路由地址，系统常驻 utun 不算")
    func detectsTunnel() {
        let fakeIP = VirtualInterfaceAddress(name: "utun1024", address: "198.18.0.1", netmask: "255.255.255.252")
        let linkLocal = VirtualInterfaceAddress(name: "utun0", address: "fe80::1", netmask: "ffff:ffff:ffff:ffff::")
        let bridge = VirtualInterfaceAddress(name: "bridge100", address: "192.168.64.1", netmask: "255.255.255.0")
        #expect(ProxyDetector.detect(virtualInterfaces: [linkLocal, fakeIP], proxySettings: [:]) == .tunnel)
        #expect(ProxyDetector.detect(virtualInterfaces: [linkLocal, bridge], proxySettings: [:]) == nil)
    }

    @Test("系统代理设置")
    func detectsSystemProxy() {
        #expect(ProxyDetector.detect(virtualInterfaces: [], proxySettings: ["HTTPSEnable": NSNumber(value: 1)]) == .system)
        #expect(ProxyDetector.detect(virtualInterfaces: [], proxySettings: ["HTTPEnable": NSNumber(value: 0)]) == nil)
    }

    @Test("DoH 应答取第一个 A 记录，跳过 CNAME")
    func parsesDoH() {
        let json = #"{"Status":0,"Answer":[{"type":5,"data":"x.cdn.net."},{"type":1,"data":"104.26.12.31"}]}"#
        #expect(DoHAnswerParser.firstIPv4(Data(json.utf8)) == "104.26.12.31")
        #expect(DoHAnswerParser.firstIPv4(Data(#"{"Status":3}"#.utf8)) == nil)
    }

    @Test("HTTP 响应：普通、分块与非 200")
    func parsesHTTP() {
        let plain = Data("HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\nhello".utf8)
        #expect(HTTPResponseParser.body(plain) == Data("hello".utf8))
        let chunked = Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n".utf8)
        #expect(HTTPResponseParser.body(chunked) == Data("hello world".utf8))
        #expect(HTTPResponseParser.body(Data("HTTP/1.1 403 Forbidden\r\n\r\nno".utf8)) == nil)
        #expect(HTTPResponseParser.body(Data("garbage".utf8)) == nil)
    }

    /// 真实网络验证，默认跳过：SJSTATS_LIVE_NETWORK=1 swift test --filter PublicAddressTests
    @Test("真实网络：绕过代理查询真实出口", .enabled(if: ProcessInfo.processInfo.environment["SJSTATS_LIVE_NETWORK"] == "1"))
    func liveDirect() async throws {
        let direct = try #require(await DirectHTTPSClient.fetchDirectLocation())
        let report = try #require(await PublicAddressFetcher.fetch(proxy: ProxyDetector.current()))
        print("proxy \(String(describing: report.proxy)) visible \(report.visible.ip) \(report.visible.summary() ?? "-") direct \(direct.ip) \(direct.summary() ?? "-")")
    }
}

@Suite("公网出口位置文字")
struct PublicAddressTextTests {
    @Test("简短位置只保留国家与城市")
    func shortSummary() {
        let location = IPLocation(ip: "203.0.113.7", countryCode: "CN", region: "Guangdong", city: "Shenzhen", isp: "China Telecom")
        #expect(location.shortSummary(language: .chinese) == "中国 · Shenzhen")
        #expect(IPLocation(ip: "203.0.113.7", countryCode: "US", region: "Oregon").shortSummary(language: .english) == "United States · Oregon")
        #expect(location.detailText(language: .chinese) == "203.0.113.7\n中国 · Guangdong · Shenzhen\nChina Telecom")
    }
}
