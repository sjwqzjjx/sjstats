import Foundation

/// 清理类别：决定界面上的分组顺序。
public enum CleanupCategory: String, Sendable, CaseIterable, Identifiable {
    case appCaches
    case logs
    case packageCaches
    case developerTools
    case developerModules
    case installers
    /// 大文件查找的结果，不来自白名单规则扫描。
    case largeFiles
    /// 卸载应用时找到的残留文件，不来自白名单规则扫描。
    case appLeftovers

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .appCaches: L("应用缓存")
        case .logs: L("日志与崩溃报告")
        case .packageCaches: L("包管理器缓存")
        case .developerTools: L("开发工具")
        case .developerModules: L("依赖模块")
        case .installers: L("下载的安装包")
        case .largeFiles: L("大文件")
        case .appLeftovers: L("应用残留")
        }
    }

    public var detail: String {
        switch self {
        case .appCaches: L("应用运行时生成的缓存，删除后会按需重建")
        case .logs: L("超过保留天数未更新的日志，以及应用的崩溃报告")
        case .packageCaches: L("Homebrew、npm、pip 等下载缓存，需要时会重新下载")
        case .developerTools: L("Xcode 编译产物、归档、设备支持文件与模拟器缓存")
        case .developerModules: L("项目依赖的模块，删除后构建时要重新下载")
        case .installers: L("“下载”文件夹中较早的 dmg、pkg、zip 等安装包，请确认已不再需要")
        case .largeFiles: L("个人文件夹中的大文件，请逐个确认后再移到废纸篓")
        case .appLeftovers: L("卸载应用时一并移除的偏好设置、缓存与支持文件")
        }
    }
}

/// 安全级别。“需确认”的项目默认不勾选。
public enum CleanupSafety: Sendable, Equatable {
    case safe
    case review

    public var title: String {
        switch self {
        case .safe: L("安全")
        case .review: L("需确认")
        }
    }
}

/// 规则匹配方式。
public enum CleanupMatch: Sendable, Equatable {
    /// 根目录本身作为一项。
    case itself
    /// 根目录下的每个子项各为一项；排除指定名称与前缀。
    case children(excluding: Set<String>, excludingPrefixes: [String])
    /// 只列出最近一次修改早于指定天数的子项。
    case childrenOlderThan(days: Int, excluding: Set<String>)
    /// 只列出扩展名匹配、且修改时间早于指定天数的普通文件。
    case filesOlderThan(days: Int, extensions: Set<String>)
}

public enum CleanupRuleID: String, Sendable, CaseIterable {
    case userCaches, userLogs, crashReports
    case homebrew, npm, pnpm, pip, yarn, goBuild, gradle, cargo
    case xcodeDerivedData, xcodeArchives, deviceSupport, simulatorCaches
    case goModules
    case downloadedInstallers
    case largeFile
    case appLeftover
}

/// 一条白名单规则：只有规则覆盖的位置才会被扫描和清理。
public struct CleanupRule: Sendable, Equatable, Identifiable {
    public let id: CleanupRuleID
    public let category: CleanupCategory
    /// 相对用户主目录的路径。
    public let root: String
    public let match: CleanupMatch
    public let safety: CleanupSafety

    public init(id: CleanupRuleID, category: CleanupCategory, root: String, match: CleanupMatch, safety: CleanupSafety) {
        self.id = id
        self.category = category
        self.root = root
        self.match = match
        self.safety = safety
    }

    /// 整目录规则在界面上显示的名称；按子项匹配的规则显示文件名。
    public var title: String {
        switch id {
        case .userCaches: L("应用缓存")
        case .userLogs: L("日志")
        case .crashReports: L("崩溃报告")
        case .homebrew: L("Homebrew 下载缓存")
        case .npm: L("npm 缓存")
        case .pnpm: L("pnpm 存储")
        case .pip: L("pip 缓存")
        case .yarn: L("Yarn 缓存")
        case .goBuild: L("Go 编译缓存")
        case .gradle: L("Gradle 缓存")
        case .cargo: L("Cargo 下载缓存")
        case .xcodeDerivedData: L("Xcode 编译产物")
        case .xcodeArchives: L("Xcode 归档")
        case .deviceSupport: L("iOS 设备支持文件")
        case .simulatorCaches: L("模拟器缓存")
        case .goModules: L("Go 模块缓存")
        case .downloadedInstallers: L("下载的安装包")
        case .largeFile: L("大文件")
        case .appLeftover: L("应用残留")
        }
    }

    /// 位于 ~/Library/Caches 内、由专门规则处理的目录名，应用缓存规则需排除它们。
    static let packageCacheNames: Set<String> = ["Homebrew", "pip", "Yarn", "go-build"]

    /// 视为安装包的扩展名（小写）。
    static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "zip", "xip", "iso"]

    public static let builtIn: [CleanupRule] = rules(for: .default)

    /// 按清理设置生成规则（日志保留天数、安装包天数）。
    public static func rules(for settings: CleanupSettings) -> [CleanupRule] {
        [
            CleanupRule(
                id: .userCaches, category: .appCaches, root: "Library/Caches",
                match: .children(excluding: packageCacheNames, excludingPrefixes: ["com.apple."]), safety: .safe
            ),
            CleanupRule(
                id: .userLogs, category: .logs, root: "Library/Logs",
                match: .childrenOlderThan(days: settings.logRetentionDays, excluding: ["DiagnosticReports"]),
                safety: .safe
            ),
            CleanupRule(
                id: .crashReports, category: .logs, root: "Library/Logs/DiagnosticReports",
                match: .children(excluding: [], excludingPrefixes: []), safety: .safe
            ),
            packageCache(.homebrew, "Library/Caches/Homebrew"),
            packageCache(.npm, ".npm/_cacache"),
            // pnpm 存储与项目内 node_modules 是硬链接，删除后不一定释放对应空间。
            packageCache(.pnpm, "Library/pnpm/store", safety: .review),
            packageCache(.pip, "Library/Caches/pip"),
            packageCache(.yarn, "Library/Caches/Yarn"),
            packageCache(.goBuild, "Library/Caches/go-build"),
            packageCache(.gradle, ".gradle/caches"),
            packageCache(.cargo, ".cargo/registry/cache"),
            developerTool(.xcodeDerivedData, "Library/Developer/Xcode/DerivedData", match: allChildren, safety: .safe),
            // 归档用于符号化崩溃日志和重新提交，删除前需确认。
            developerTool(.xcodeArchives, "Library/Developer/Xcode/Archives", match: allChildren, safety: .review),
            // 设备支持文件在下次连接设备时会重新拷贝，耗时较长。
            developerTool(.deviceSupport, "Library/Developer/Xcode/iOS DeviceSupport", match: allChildren, safety: .review),
            developerTool(.simulatorCaches, "Library/Developer/CoreSimulator/Caches", match: .itself, safety: .safe),
            CleanupRule(id: .goModules, category: .developerModules, root: "go/pkg/mod", match: .itself, safety: .review),
            CleanupRule(
                id: .downloadedInstallers, category: .installers, root: "Downloads",
                match: .filesOlderThan(days: settings.installerAgeDays, extensions: installerExtensions),
                safety: .review
            ),
        ]
    }

    private static let allChildren = CleanupMatch.children(excluding: [], excludingPrefixes: [])

    private static func developerTool(
        _ id: CleanupRuleID, _ root: String, match: CleanupMatch, safety: CleanupSafety
    ) -> CleanupRule {
        CleanupRule(id: id, category: .developerTools, root: root, match: match, safety: safety)
    }

    private static func packageCache(_ id: CleanupRuleID, _ root: String, safety: CleanupSafety = .safe) -> CleanupRule {
        CleanupRule(id: id, category: .packageCaches, root: root, match: .itself, safety: safety)
    }
}

/// 运行中的应用，用于判断缓存是否正被占用。
public struct CacheOwnerApp: Sendable, Equatable {
    public let bundleID: String?
    public let name: String?

    public init(bundleID: String?, name: String?) {
        self.bundleID = bundleID
        self.name = name
    }
}

public enum CleanupOwnership {
    /// 缓存子项的名称与运行中应用的 bundle ID 相同、以“bundle ID.”开头，或与应用名相同时，返回应用名。
    public static func owner(ofChild name: String, running: [CacheOwnerApp]) -> String? {
        let lowered = name.lowercased()
        for app in running {
            let display = app.name ?? app.bundleID ?? name
            if let bundleID = app.bundleID?.lowercased(), !bundleID.isEmpty,
               lowered == bundleID || lowered.hasPrefix(bundleID + ".") {
                return display
            }
            if let appName = app.name?.lowercased(), !appName.isEmpty, lowered == appName {
                return display
            }
            // 以厂商命名的缓存目录（Google、JetBrains）：取 bundle ID 的第二段比较。
            if let vendor = vendor(of: app.bundleID), lowered == vendor {
                return display
            }
        }
        return nil
    }

    /// bundle ID 的厂商段，例如 com.google.Chrome → google；过短或通用的段不算。
    static func vendor(of bundleID: String?) -> String? {
        let parts = bundleID?.lowercased().split(separator: ".") ?? []
        guard parts.count >= 3 else { return nil }
        let vendor = String(parts[1])
        return vendor.count >= 4 && !genericVendors.contains(vendor) ? vendor : nil
    }

    private static let genericVendors: Set<String> = ["apple", "github", "electron", "example", "company"]
}
