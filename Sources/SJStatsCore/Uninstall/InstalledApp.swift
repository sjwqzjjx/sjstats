import Foundation
import CoreServices
import Security

/// 一个已安装的应用（.app 包）。
public struct InstalledApp: Sendable, Equatable, Identifiable, Hashable {
    public let name: String
    public let bundleID: String
    public let version: String?
    /// 规范化的 .app 绝对路径。
    public let path: String
    /// 扫描时 .app 目录的身份，卸载前用于复核。
    public let identity: FileIdentity
    /// 可执行文件名（Info.plist 的 CFBundleExecutable）。
    public let executableName: String?
    /// 代码签名中的团队编号；未签名或临时签名时为 nil。
    public let teamID: String?
    /// 代码签名授权中声明的 App Group（`com.apple.security.application-groups`）。
    public let appGroups: [String]
    /// 从 App Store 安装（包内有 `_MASReceipt`）。
    public let isAppStore: Bool

    public init(
        name: String, bundleID: String, version: String?, path: String, identity: FileIdentity,
        executableName: String?, teamID: String?, appGroups: [String], isAppStore: Bool
    ) {
        self.name = name
        self.bundleID = bundleID
        self.version = version
        self.path = path
        self.identity = identity
        self.executableName = executableName
        self.teamID = teamID
        self.appGroups = appGroups
        self.isAppStore = isAppStore
    }

    public var id: String { path }
}

/// 列出“应用程序”文件夹中可卸载的应用。只读，阻塞调用，应放在独立的 DispatchQueue 上运行。
public struct InstalledAppScanner: Sendable {
    /// 默认位置：/Applications 与 ~/Applications。
    public static var defaultRoots: [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]
    }

    public let roots: [URL]
    /// 不列出的 bundle id（例如 SJStats 自身）。
    public let excludedBundleIDs: Set<String>

    public init(roots: [URL] = InstalledAppScanner.defaultRoots, excludedBundleIDs: Set<String>) {
        self.roots = roots
        self.excludedBundleIDs = excludedBundleIDs
    }

    public func scan(isCancelled: () -> Bool = { false }) -> [InstalledApp] {
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for root in roots {
            guard let rootPath = FileStat.realPath(root.path) else { continue }
            for path in Self.appPaths(in: rootPath, depth: 2) {
                if isCancelled() { return [] }
                guard seen.insert(path).inserted, let app = Self.read(path),
                      Self.isUninstallable(app.bundleID), !excludedBundleIDs.contains(app.bundleID)
                else { continue }
                apps.append(app)
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Apple 自带的应用（包括 /Applications 中的 Pages 等）与虚拟机代理应用不列出、不卸载。
    /// 虚拟机为 Windows 程序生成的代理应用，由虚拟机软件自己管理。
    static let excludedPrefixes = [
        "com.apple.", "com.parallels.winapp.", "com.parallels.applicationgroupbridge",
        "com.vmware.proxyapp.", "com.codeweavers.crossoverhelper.",
    ]

    static func isUninstallable(_ bundleID: String) -> Bool {
        let lower = bundleID.lowercased()
        return !excludedPrefixes.contains { lower.hasPrefix($0) }
    }

    /// 目录中的 .app；遇到普通文件夹（如厂商套件目录）继续向下，不进入 .app 内部，也不跟随符号链接。
    private static func appPaths(in directory: String, depth: Int) -> [String] {
        guard depth > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return [] }
        var result: [String] = []
        for name in names.sorted() where !name.hasPrefix(".") {
            let path = (directory as NSString).appendingPathComponent(name)
            guard let info = FileStat.lstatInfo(path), info.isDirectory, !info.isSymlink else { continue }
            if name.hasSuffix(".app") {
                result.append(path)
            } else {
                result += appPaths(in: path, depth: depth - 1)
            }
        }
        return result
    }

    static func read(_ path: String) -> InstalledApp? {
        let plistURL = URL(fileURLWithPath: path).appendingPathComponent("Contents/Info.plist")
        guard let info = FileStat.lstatInfo(path),
              let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = (plist["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespaces),
              !bundleID.isEmpty
        else { return nil }
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let signing = CodeSigningInfo.read(path)
        return InstalledApp(
            name: fileName,
            bundleID: bundleID,
            version: plist["CFBundleShortVersionString"] as? String,
            path: path,
            identity: info.identity,
            executableName: plist["CFBundleExecutable"] as? String,
            teamID: signing.teamID,
            appGroups: signing.appGroups,
            isAppStore: FileManager.default.fileExists(atPath: path + "/Contents/_MASReceipt/receipt")
        )
    }
}

/// 从代码签名读取团队编号与 App Group。读取失败时返回空值，不影响卸载。
enum CodeSigningInfo {
    struct Result {
        let teamID: String?
        let appGroups: [String]
    }

    static func read(_ path: String) -> Result {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return Result(teamID: nil, appGroups: []) }
        var raw: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &raw) == errSecSuccess,
              let info = raw as? [String: Any]
        else { return Result(teamID: nil, appGroups: []) }
        let entitlements = info[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        let groups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
        return Result(teamID: info[kSecCodeInfoTeamIdentifier as String] as? String, appGroups: groups)
    }
}

/// 应用的占用与最近使用时间。遍历整个 .app，阻塞调用。
public struct AppUsage: Sendable, Equatable {
    public let size: UInt64
    /// Spotlight 记录的最近使用时间；没有记录时为 nil。
    public let lastUsed: Date?

    public init(size: UInt64, lastUsed: Date?) {
        self.size = size
        self.lastUsed = lastUsed
    }

    public static func measure(_ path: String, isCancelled: () -> Bool = { false }) -> AppUsage {
        let size = DiskUsageCounter.measure(path: path, isCancelled: isCancelled).size
        var lastUsed: Date?
        if let item = MDItemCreate(nil, path as CFString) {
            lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        return AppUsage(size: size, lastUsed: lastUsed)
    }
}
