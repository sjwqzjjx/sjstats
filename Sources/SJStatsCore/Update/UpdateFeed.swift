import Foundation

/// 自动更新的更新源（Sparkle appcast）。
public enum UpdateFeed {
    /// 正式更新源：GitHub 会把 latest/download 重定向到最新一个正式 Release 的同名附件。
    /// 与 Info.plist 的 SUFeedURL 保持一致。
    public static let production = URL(string: "https://github.com/sjwqzjjx/sjstats/releases/latest/download/appcast.xml")!

    private static let localHosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    /// 测试用的更新源（环境变量 SJSTATS_FEED_URL）。只接受本机地址，
    /// 避免被引导到任意外部服务器；更新包本身仍要通过 EdDSA 签名校验。
    public static func validatedOverride(_ raw: String?) -> String? {
        guard let raw, let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host(percentEncoded: false)?.lowercased(), localHosts.contains(host)
        else { return nil }
        return raw
    }
}
