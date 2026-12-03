import Foundation

/// 残留文件的种类，决定界面上的分组与说明。
public enum LeftoverKind: String, Sendable, CaseIterable, Identifiable {
    case applicationSupport
    case caches
    case preferences
    case containers
    case groupContainers
    case savedState
    case webData
    case logs
    case launchAgents
    case applicationScripts

    public var id: String { rawValue }

    /// 其他应用的沙盒容器：进入其中读取需要用户授权（“访问其他 App 的数据”）。
    public var isProtectedContainer: Bool { self == .containers || self == .groupContainers }

    public var title: String {
        switch self {
        case .applicationSupport: L("应用支持文件")
        case .caches: L("缓存")
        case .preferences: L("偏好设置")
        case .containers: L("沙盒容器")
        case .groupContainers: L("共享容器")
        case .savedState: L("窗口状态")
        case .webData: L("网页数据与 Cookie")
        case .logs: L("日志")
        case .launchAgents: L("启动项")
        case .applicationScripts: L("应用脚本")
        }
    }
}

/// 一项残留：种类 + 可交给 `CleanupExecutor` 复核执行的清理项。
public struct AppLeftover: Sendable, Equatable, Identifiable {
    public let kind: LeftoverKind
    public let item: CleanupItem
    /// 是否统计了大小。沙盒容器里是其他应用的数据，读取会触发系统的隐私授权，因此不统计。
    public let isSizeKnown: Bool

    public var id: String { item.id }
}

/// 在用户资源库中查找某个应用的残留文件。只读、不跟随符号链接；阻塞调用。
///
/// 匹配规则（只看资源库各目录的直接子项，名称完全相同才算）：
/// - bundle id 及其子 id（`<id>.xxx`，如扩展、辅助程序）：安全；
/// - 应用名或可执行文件名：可能与其他软件同名，标为“需确认”，默认不勾选；
/// - App Group：签名授权中声明、且没有被其他已安装应用共用的组；组 id 不以本应用 Team ID 开头时需确认；
/// - 属于其他已安装应用（其 bundle id、子 id 或名称）的项目一律跳过。
public struct LeftoverFinder: Sendable {
    public let home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// 少于 3 个字符或过于通用的名称不参与按名称匹配。
    static let genericNames: Set<String> = [
        "helper", "helpers", "update", "updater", "updates", "launcher", "agent", "daemon", "service",
        "app", "apps", "data", "cache", "caches", "logs", "log", "temp", "tmp", "default", "settings",
        "preferences", "plugins", "plugin", "extensions", "resources", "support", "common", "shared",
        "user", "users", "backup", "backups", "crashpad", "crashes", "sentry", "electron", "chromium",
        "google", "microsoft", "adobe", "apple", "mozilla", "jetbrains", "setapp", "steam",
    ]

    enum Match {
        case bundleID
        case name
        case group
        /// 组 id 不以本应用的 Team ID 开头（或应用没有 Team ID）：无法确认归属，需确认。
        case unverifiedGroup
    }

    private struct Location {
        let kind: LeftoverKind
        let path: String
        let matches: (String, Keys) -> Match?
    }

    /// 本应用的匹配键（统一小写）。
    struct Keys {
        let bundleID: String
        let names: Set<String>
        let groups: Set<String>
        /// 小写的 Team ID；没有签名或临时签名时为 nil。
        let teamID: String?

        /// 组 id 以本应用 Team ID 开头时才算确定属于它（系统按团队约束组 id）。
        func groupMatch(_ candidate: String) -> Match? {
            guard groups.contains(candidate) else { return nil }
            guard let teamID, candidate.hasPrefix(teamID + ".") else { return .unverifiedGroup }
            return .group
        }

        func isOwnID(_ candidate: String) -> Bool {
            candidate == bundleID || candidate.hasPrefix(bundleID + ".")
        }
    }

    public func find(
        for app: InstalledApp, otherApps: [InstalledApp], isCancelled: () -> Bool = { false }
    ) -> [AppLeftover] {
        guard let homePath = FileStat.realPath(home.path) else { return [] }
        let keys = Self.keys(for: app, otherApps: otherApps)
        let others = otherApps.filter { $0.bundleID.lowercased() != keys.bundleID }
        var result: [AppLeftover] = []
        for location in Self.locations(homePath: homePath) {
            guard let rootPath = FileStat.realPath(location.path),
                  FileStat.isInside(rootPath, root: homePath), rootPath != homePath,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: rootPath)
            else { continue }
            for name in names.sorted() where !name.hasPrefix(".") {
                if isCancelled() { return [] }
                let lower = name.lowercased()
                guard let match = location.matches(lower, keys), !Self.belongsToOther(lower, others) else { continue }
                let path = (rootPath as NSString).appendingPathComponent(name)
                guard let info = FileStat.lstatInfo(path), !info.isSymlink else { continue }
                let measurable = !location.kind.isProtectedContainer
                let usage = measurable ? DiskUsageCounter.measure(path: path, isCancelled: isCancelled)
                    : DiskUsageCounter.Usage(size: 0, lastModified: nil)
                let safety: CleanupSafety = (match == .name || match == .unverifiedGroup || location.kind == .launchAgents)
                    ? .review : .safe
                let item = CleanupItem(
                    ruleID: .appLeftover, category: .appLeftovers, safety: safety, name: name,
                    path: path, rootPath: rootPath, identity: info.identity, size: usage.size,
                    lastModified: usage.lastModified, inUseBy: nil
                )
                result.append(AppLeftover(kind: location.kind, item: item, isSizeKnown: measurable))
            }
        }
        return result
    }

    static func keys(for app: InstalledApp, otherApps: [InstalledApp]) -> Keys {
        let sharedGroups = Set(otherApps.filter { $0.bundleID != app.bundleID }.flatMap(\.appGroups).map { $0.lowercased() })
        let names = [app.name, app.executableName].compactMap { $0?.lowercased() }
            .filter { $0.count >= 3 && !genericNames.contains($0) }
        return Keys(
            bundleID: app.bundleID.lowercased(),
            names: Set(names),
            groups: Set(app.appGroups.map { $0.lowercased() }).subtracting(sharedGroups),
            teamID: app.teamID?.lowercased()
        )
    }

    /// 名称等于其他已安装应用的 bundle id、子 id，或者应用名、可执行文件名。
    private static func belongsToOther(_ lower: String, _ others: [InstalledApp]) -> Bool {
        let stem = stripped(lower)
        return others.contains { other in
            let id = other.bundleID.lowercased()
            if stem == id || stem.hasPrefix(id + ".") { return true }
            return [other.name, other.executableName].compactMap { $0?.lowercased() }.contains(lower)
        }
    }

    /// 去掉偏好设置、窗口状态、Cookie 文件的后缀，得到其中的 id。
    private static func stripped(_ lower: String) -> String {
        for suffix in [".plist", ".savedstate", ".binarycookies"] where lower.hasSuffix(suffix) {
            return String(lower.dropLast(suffix.count))
        }
        return lower
    }

    private static func locations(homePath: String) -> [Location] {
        func library(_ sub: String) -> String { (homePath as NSString).appendingPathComponent("Library/" + sub) }
        let idOrName: (String, Keys) -> Match? = { name, keys in
            if name == keys.bundleID { return .bundleID }
            return keys.names.contains(name) ? .name : nil
        }
        let ownID: (String, Keys) -> Match? = { name, keys in keys.isOwnID(name) ? .bundleID : nil }
        let exactID: (String, Keys) -> Match? = { name, keys in name == keys.bundleID ? .bundleID : nil }
        let plist: (String, Keys) -> Match? = { name, keys in
            name.hasSuffix(".plist") && keys.isOwnID(stripped(name)) ? .bundleID : nil
        }
        // ByHost 偏好设置形如 <id>.<硬件 UUID>.plist，与子 id 无法区分，按前缀统一处理。
        let byHost: (String, Keys) -> Match? = { name, keys in
            name.hasSuffix(".plist") && name.hasPrefix(keys.bundleID + ".") ? .bundleID : nil
        }
        return [
            Location(kind: .applicationSupport, path: library("Application Support"), matches: idOrName),
            Location(kind: .caches, path: library("Caches"), matches: idOrName),
            Location(kind: .preferences, path: library("Preferences"), matches: plist),
            Location(kind: .preferences, path: library("Preferences/ByHost"), matches: byHost),
            Location(kind: .containers, path: library("Containers"), matches: ownID),
            Location(kind: .groupContainers, path: library("Group Containers")) { name, keys in
                keys.groupMatch(name)
            },
            Location(kind: .savedState, path: library("Saved Application State")) { name, keys in
                name == keys.bundleID + ".savedstate" ? .bundleID : nil
            },
            Location(kind: .webData, path: library("HTTPStorages")) { name, keys in
                name == keys.bundleID || name == keys.bundleID + ".binarycookies" ? .bundleID : nil
            },
            Location(kind: .webData, path: library("WebKit"), matches: exactID),
            Location(kind: .webData, path: library("Cookies")) { name, keys in
                name == keys.bundleID + ".binarycookies" ? .bundleID : nil
            },
            Location(kind: .logs, path: library("Logs"), matches: idOrName),
            // 崩溃报告形如 <可执行文件名>-<日期>.ips，只是诊断信息，按前缀匹配。
            Location(kind: .logs, path: library("Logs/DiagnosticReports")) { name, keys in
                func matches(_ stem: String) -> Bool { name.hasPrefix(stem + "-") || name.hasPrefix(stem + "_") }
                if matches(keys.bundleID) { return .bundleID }
                return keys.names.contains(where: matches) ? .name : nil
            },
            Location(kind: .launchAgents, path: library("LaunchAgents"), matches: plist),
            Location(kind: .applicationScripts, path: library("Application Scripts")) { name, keys in
                if keys.isOwnID(name) { return .bundleID }
                return keys.groupMatch(name)
            },
        ]
    }
}
