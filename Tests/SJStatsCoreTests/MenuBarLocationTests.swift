import Foundation
@testable import SJStatsCore
import Testing

@Suite("菜单栏 IP 所在地")
struct MenuBarLocationTests {
    @Test("国家与城市分两行；无城市时用地区；同名只留一行")
    func shortParts() {
        let shenzhen = IPLocation(ip: "203.0.113.7", countryCode: "CN", region: "Guangdong", city: "Shenzhen")
        #expect(shenzhen.shortParts(language: .chinese) == ["中国", "Shenzhen"])
        let oregon = IPLocation(ip: "203.0.113.7", countryCode: "US", region: "Oregon", city: "")
        #expect(oregon.shortParts(language: .english) == ["United States", "Oregon"])
        let singapore = IPLocation(ip: "203.0.113.7", countryCode: "SG", region: "Singapore", city: "Singapore")
        #expect(singapore.shortParts(language: .english) == ["Singapore"])
        #expect(IPLocation(ip: "203.0.113.7").shortParts(language: .chinese).isEmpty)
    }

    @Test("港澳用通常叫法，避免“特别行政区”占满菜单栏")
    func shortRegionNames() {
        let hongKong = IPLocation(ip: "203.0.113.7", countryCode: "HK")
        #expect(hongKong.shortParts(language: .chinese) == ["中国香港"])
        #expect(hongKong.shortParts(language: .english) == ["Hong Kong"])
        #expect(IPLocation(ip: "203.0.113.7", countryCode: "mo").shortParts(language: .chinese) == ["中国澳门"])
    }

    @Test("所在地紧跟在网速之后，默认不开启")
    func ordering() {
        #expect(Preferences.normalized([.location, .cpu, .network]) == [.cpu, .network, .location])
        #expect(!Preferences.default.menuBarItems.contains(.location))
    }

    @Test("关闭公网 IP 查询后不显示所在地，也不在后台查询；开关恢复后选择仍在")
    func requiresPublicIP() {
        var preferences = Preferences.default
        preferences.menuBarItems = [.network, .location]
        #expect(preferences.showsLocationInMenuBar)
        #expect(preferences.visibleMenuBarItems == [.network, .location])
        preferences.showPublicIP = false
        #expect(!preferences.showsLocationInMenuBar)
        #expect(preferences.visibleMenuBarItems == [.network])
        #expect(preferences.menuBarItems == [.network, .location])
        preferences.menuBarItems = [.location]
        #expect(preferences.visibleMenuBarItems == [.cpu])
    }
}

@Suite("公网出口刷新节奏")
struct PublicIPRefreshPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func due(_ age: TimeInterval?, failures: Int = 0, proxyChanged: Bool = false) -> Bool {
        PublicIPRefreshPolicy.isDue(
            lastAttempt: age.map { now.addingTimeInterval(-$0) }, failures: failures,
            proxyChanged: proxyChanged, now: now
        )
    }

    @Test("首次与代理开关变化时立即查询，成功后间隔 5 分钟")
    func normal() {
        #expect(due(nil))
        #expect(due(1, proxyChanged: true))
        #expect(!due(299))
        #expect(due(300))
    }

    @Test("失败后 30 秒重试，逐次加倍，最长 5 分钟")
    func backoff() {
        #expect(!due(29, failures: 1))
        #expect(due(30, failures: 1))
        #expect(!due(59, failures: 2))
        #expect(due(60, failures: 2))
        #expect(!due(299, failures: 100))
        #expect(due(300, failures: 100))
    }
}
