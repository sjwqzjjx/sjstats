import Foundation
import Testing
@testable import SJStatsCore

@Suite("更新源")
struct UpdateFeedTests {
    @Test("测试用更新源只接受本机地址", arguments: [
        ("http://127.0.0.1:8765/appcast.xml", true),
        ("http://localhost/appcast.xml", true),
        ("https://localhost:8443/feed.xml", true),
        ("https://example.com/appcast.xml", false),
        ("http://127.0.0.1.evil.com/appcast.xml", false),
        ("file:///tmp/appcast.xml", false),
        ("not a url", false),
        ("", false),
    ])
    func overrideOnlyLocal(_ raw: String, accepted: Bool) {
        #expect((UpdateFeed.validatedOverride(raw) != nil) == accepted)
    }

    @Test("未设置时没有覆盖")
    func noOverride() {
        #expect(UpdateFeed.validatedOverride(nil) == nil)
    }

    @Test("正式更新源指向 GitHub 最新 Release 的 appcast")
    func productionFeed() {
        #expect(UpdateFeed.production.absoluteString
            == "https://github.com/sjwqzjjx/sjstats/releases/latest/download/appcast.xml")
        #expect(UpdateFeed.production.scheme == "https")
    }

    @Test("Info.plist 的更新配置与代码一致：更新源、公钥、默认不自动安装、不上报系统信息")
    func infoPlistMatches() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let plist = try #require(
            try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        )
        #expect(plist["SUFeedURL"] as? String == UpdateFeed.production.absoluteString)
        let key = try #require(plist["SUPublicEDKey"] as? String)
        #expect(Data(base64Encoded: key)?.count == 32)
        #expect(plist["SUAutomaticallyUpdate"] as? Bool == false)
        #expect(plist["SUEnableSystemProfiling"] as? Bool == false)
    }
}
