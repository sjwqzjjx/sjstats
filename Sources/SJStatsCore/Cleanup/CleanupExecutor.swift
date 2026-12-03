import Foundation

/// 用户确认后的清理计划。生成后不可修改，执行只认其中的条目。
public struct CleanupPlan: Sendable, Equatable {
    public let items: [CleanupItem]

    /// 取出勾选的项目：同一路径只保留一次；若某项位于另一项之内，只保留外层那项，避免重复处理与重复计数。
    public init(selecting ids: Set<String>, from candidates: [CleanupItem]) {
        var seen = Set<String>()
        let chosen = candidates.filter { ids.contains($0.id) && seen.insert($0.path).inserted }
        items = chosen.filter { item in
            !chosen.contains { other in other.path != item.path && FileStat.isInside(item.path, root: other.path) }
        }
    }

    public var totalBytes: UInt64 { items.reduce(0) { $0 + $1.size } }
    public var isEmpty: Bool { items.isEmpty }
}

/// 实际执行删除的方式。生产环境移到废纸篓，测试注入假实现。
public protocol FileRemover: Sendable {
    func moveToTrash(_ url: URL) throws
    /// 永久删除（不可恢复）。只用于开启“直接删除”后的安全级项目。
    func delete(_ url: URL) throws
}

public struct SystemTrash: FileRemover {
    public init() {}

    public func moveToTrash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    public func delete(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// 执行前复核不通过的原因。
public enum CleanupSkipReason: Sendable, Equatable {
    case missing
    case symlink
    case identityChanged
    case outsideRoot
    /// 应用仍在运行（卸载）。
    case running
    /// 应用本身没有移除，残留保留不动（卸载）。
    case appKept

    public var title: String {
        switch self {
        case .missing: L("已不存在")
        case .symlink: L("已变成符号链接")
        case .identityChanged: L("扫描后已被替换")
        case .outsideRoot: L("路径超出允许范围")
        case .running: L("应用仍在运行")
        case .appKept: L("应用未移除，残留保留")
        }
    }
}

public struct CleanupOutcome: Sendable, Equatable, Identifiable {
    public enum Result: Sendable, Equatable {
        /// 已移到废纸篓。
        case trashed
        /// 已永久删除。
        case deleted
        case skipped(CleanupSkipReason)
        case failed(String)

        public var isRemoved: Bool { self == .trashed || self == .deleted }
    }

    public let item: CleanupItem
    public let result: Result

    public var id: String { item.id }
}

public struct CleanupReport: Sendable, Equatable {
    public let outcomes: [CleanupOutcome]

    public init(outcomes: [CleanupOutcome]) {
        self.outcomes = outcomes
    }

    public var removedCount: Int { outcomes.count { $0.result.isRemoved } }
    public var removedBytes: UInt64 { bytes { $0.isRemoved } }
    public var trashedBytes: UInt64 { bytes { $0 == .trashed } }
    public var deletedBytes: UInt64 { bytes { $0 == .deleted } }

    private func bytes(where matches: (CleanupOutcome.Result) -> Bool) -> UInt64 {
        outcomes.filter { matches($0.result) }.reduce(0) { $0 + $1.item.size }
    }
    public var failedCount: Int {
        outcomes.count { if case .failed = $0.result { true } else { false } }
    }
    public var skippedCount: Int {
        outcomes.count { if case .skipped = $0.result { true } else { false } }
    }
    /// 未成功的项目（跳过或失败），用于界面列出原因。
    public var problems: [CleanupOutcome] { outcomes.filter { !$0.result.isRemoved } }
}

/// 逐项复核后执行清理。阻塞调用，应放在独立的 DispatchQueue 上运行。
public struct CleanupExecutor: Sendable {
    public let home: URL
    public let remover: any FileRemover

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, remover: any FileRemover = SystemTrash()) {
        self.home = home
        self.remover = remover
    }

    /// - Parameter deleteSafeDirectly: 为 true 时安全级项目直接删除，其余仍移到废纸篓。
    public func execute(
        _ plan: CleanupPlan, deleteSafeDirectly: Bool = false, isCancelled: () -> Bool = { false }
    ) -> CleanupReport {
        let homePath = FileStat.realPath(home.path)
        var outcomes: [CleanupOutcome] = []
        for item in plan.items {
            if isCancelled() { break }
            if let reason = Self.validate(item, homePath: homePath) {
                outcomes.append(CleanupOutcome(item: item, result: .skipped(reason)))
                continue
            }
            do {
                let url = URL(fileURLWithPath: item.path)
                if deleteSafeDirectly, item.safety == .safe {
                    try remover.delete(url)
                    outcomes.append(CleanupOutcome(item: item, result: .deleted))
                } else {
                    try remover.moveToTrash(url)
                    outcomes.append(CleanupOutcome(item: item, result: .trashed))
                }
            } catch {
                outcomes.append(CleanupOutcome(item: item, result: .failed(error.localizedDescription)))
            }
        }
        return CleanupReport(outcomes: outcomes)
    }

    /// 复核：仍然存在、不是符号链接、还是扫描时那个文件、真实路径仍在规则根目录与主目录之内。
    static func validate(_ item: CleanupItem, homePath: String?) -> CleanupSkipReason? {
        guard let info = FileStat.lstatInfo(item.path) else { return .missing }
        if info.isSymlink { return .symlink }
        if info.identity != item.identity { return .identityChanged }
        guard let homePath,
              FileStat.canonicalPath(item.path) == item.path,
              FileStat.canonicalPath(item.rootPath) == item.rootPath,
              FileStat.isInside(item.path, root: item.rootPath),
              FileStat.isInside(item.rootPath, root: homePath),
              item.rootPath != homePath
        else { return .outsideRoot }
        return nil
    }
}
