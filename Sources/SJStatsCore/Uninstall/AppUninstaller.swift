import Foundation

/// 用户确认后的卸载计划：应用本身 + 勾选的残留。生成后不可修改。
public struct UninstallPlan: Sendable, Equatable {
    public let app: InstalledApp
    /// 应用本身的占用（界面另行统计后传入，用于报告释放量）。
    public let appSize: UInt64
    /// 勾选的残留；只接受 `candidates` 中属于这个应用的项目。
    public let leftovers: CleanupPlan
    /// 启动项（LaunchAgents）的路径：移走前先从 launchd 卸载。
    public let launchAgentPaths: Set<String>

    public init(app: InstalledApp, appSize: UInt64 = 0, selecting ids: Set<String>, from candidates: [AppLeftover]) {
        self.app = app
        self.appSize = appSize
        leftovers = CleanupPlan(selecting: ids, from: candidates.map(\.item))
        let chosen = Set(leftovers.items.map(\.path))
        launchAgentPaths = Set(candidates.filter { $0.kind == .launchAgents && chosen.contains($0.item.path) }.map(\.item.path))
    }

    public var totalBytes: UInt64 { appSize + leftovers.totalBytes }
}

public struct UninstallReport: Sendable, Equatable {
    public let app: InstalledApp
    public let appSize: UInt64
    public let appResult: CleanupOutcome.Result
    public let leftovers: CleanupReport

    public var appRemoved: Bool { appResult.isRemoved }

    /// 移走的总大小：应用本身（已移走时）+ 残留。
    public var removedBytes: UInt64 { (appRemoved ? appSize : 0) + leftovers.removedBytes }
}

/// 卸载：先复核并移走应用本身，成功后再逐项复核、移走勾选的残留。阻塞调用。
///
/// 应用本身没有移走（仍在运行、被替换、失败）时，残留一律保留，避免把还在使用的应用弄坏。
/// 所有项目都移到废纸篓，不提供直接删除。
public struct AppUninstaller: Sendable {
    public let appRoots: [URL]
    public let home: URL
    public let remover: any FileRemover
    public let isRunning: @Sendable (InstalledApp) -> Bool
    /// 移走启动项 plist 之前调用（生产环境用 `launchctl bootout` 卸载）。
    public let unloadLaunchAgent: @Sendable (String) -> Void

    public init(
        appRoots: [URL] = InstalledAppScanner.defaultRoots,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        remover: any FileRemover = SystemTrash(),
        isRunning: @escaping @Sendable (InstalledApp) -> Bool,
        unloadLaunchAgent: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.appRoots = appRoots
        self.home = home
        self.remover = remover
        self.isRunning = isRunning
        self.unloadLaunchAgent = unloadLaunchAgent
    }

    public func execute(_ plan: UninstallPlan) -> UninstallReport {
        let appResult = removeApp(plan.app)
        guard appResult.isRemoved else {
            let kept = plan.leftovers.items.map { CleanupOutcome(item: $0, result: .skipped(.appKept)) }
            return UninstallReport(
                app: plan.app, appSize: plan.appSize, appResult: appResult, leftovers: CleanupReport(outcomes: kept)
            )
        }
        for path in plan.launchAgentPaths { unloadLaunchAgent(path) }
        let executor = CleanupExecutor(home: home, remover: remover)
        return UninstallReport(
            app: plan.app, appSize: plan.appSize, appResult: appResult, leftovers: executor.execute(plan.leftovers)
        )
    }

    private func removeApp(_ app: InstalledApp) -> CleanupOutcome.Result {
        if let reason = validate(app) { return .skipped(reason) }
        if isRunning(app) { return .skipped(.running) }
        do {
            try remover.moveToTrash(URL(fileURLWithPath: app.path))
            return .trashed
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// 复核：仍是扫描时那个 .app、不是符号链接、真实路径直接位于“应用程序”文件夹（或其中一层子文件夹）内，
    /// 并且 bundle id 没变、不是 Apple 的应用。
    func validate(_ app: InstalledApp) -> CleanupSkipReason? {
        guard let info = FileStat.lstatInfo(app.path) else { return .missing }
        if info.isSymlink { return .symlink }
        guard info.isDirectory, app.path.hasSuffix(".app"),
              InstalledAppScanner.isUninstallable(app.bundleID),
              FileStat.canonicalPath(app.path) == app.path,
              appRoots.compactMap({ FileStat.realPath($0.path) }).contains(where: { root in
                  FileStat.isInside(app.path, root: root) && app.path != root
                      && app.path.dropFirst(root.count).split(separator: "/").count <= 2
              })
        else { return .outsideRoot }
        guard info.identity == app.identity,
              InstalledAppScanner.read(app.path)?.bundleID == app.bundleID
        else { return .identityChanged }
        return nil
    }
}
