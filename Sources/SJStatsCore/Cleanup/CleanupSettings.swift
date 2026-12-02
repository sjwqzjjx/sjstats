import Foundation

/// 清理相关的偏好设置。解码时缺失或非法的字段回落到默认值。
public struct CleanupSettings: Sendable, Equatable, Codable {
    public static let logRetentionChoices = [3, 7, 14, 30]
    public static let installerAgeChoices = [14, 30, 60, 90]
    /// 大文件阈值（MB，1000 进制，与磁盘容量口径一致）。
    public static let largeFileChoices = [100, 500, 1000, 5000]

    /// 日志超过这么多天未更新才列出。
    public var logRetentionDays: Int
    /// “下载”中的安装包超过这么多天才列出。
    public var installerAgeDays: Int
    /// 安全级别的项目直接删除（不可恢复），不放入废纸篓。“需确认”的项目始终移到废纸篓。
    public var deleteSafeItemsDirectly: Bool
    /// 用户选择不再显示的路径（规范化的绝对路径）。
    public var excludedPaths: [String]
    /// 显示需要管理员密码的高级操作（清除文件缓存、删除本地快照）。默认隐藏。
    public var showAdvancedActions: Bool
    /// 大文件查找的最小大小（MB）。
    public var largeFileMinimumMB: Int

    public init(
        logRetentionDays: Int = 7,
        installerAgeDays: Int = 30,
        deleteSafeItemsDirectly: Bool = false,
        excludedPaths: [String] = [],
        showAdvancedActions: Bool = false,
        largeFileMinimumMB: Int = 500
    ) {
        self.logRetentionDays = Self.logRetentionChoices.contains(logRetentionDays) ? logRetentionDays : 7
        self.installerAgeDays = Self.installerAgeChoices.contains(installerAgeDays) ? installerAgeDays : 30
        self.deleteSafeItemsDirectly = deleteSafeItemsDirectly
        self.excludedPaths = excludedPaths
        self.showAdvancedActions = showAdvancedActions
        self.largeFileMinimumMB = Self.largeFileChoices.contains(largeFileMinimumMB) ? largeFileMinimumMB : 500
    }

    /// 大文件阈值（字节）。
    public var largeFileMinimumBytes: UInt64 { UInt64(largeFileMinimumMB) * 1_000_000 }

    public static let `default` = CleanupSettings()

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        self.init(
            logRetentionDays: (try? container.decodeIfPresent(Int.self, forKey: .logRetentionDays)) ?? fallback.logRetentionDays,
            installerAgeDays: (try? container.decodeIfPresent(Int.self, forKey: .installerAgeDays)) ?? fallback.installerAgeDays,
            deleteSafeItemsDirectly: (try? container.decodeIfPresent(Bool.self, forKey: .deleteSafeItemsDirectly))
                ?? fallback.deleteSafeItemsDirectly,
            excludedPaths: (try? container.decodeIfPresent([String].self, forKey: .excludedPaths)) ?? fallback.excludedPaths,
            showAdvancedActions: (try? container.decodeIfPresent(Bool.self, forKey: .showAdvancedActions))
                ?? fallback.showAdvancedActions,
            largeFileMinimumMB: (try? container.decodeIfPresent(Int.self, forKey: .largeFileMinimumMB))
                ?? fallback.largeFileMinimumMB
        )
    }

    /// 返回加入排除项后的新设置（去重）。
    public func excluding(_ path: String) -> CleanupSettings {
        var next = self
        if !next.excludedPaths.contains(path) { next.excludedPaths.append(path) }
        return next
    }
}
