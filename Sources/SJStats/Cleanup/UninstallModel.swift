import AppKit
import Observation
import SJStatsCore

/// 卸载页的状态：列出已安装应用 → 选中一个查找残留 → 确认后卸载 → 结果。
/// 扫描、统计大小与卸载都是阻塞的文件 I/O，放在独立的 DispatchQueue 上运行。
@MainActor
@Observable
final class UninstallModel {
    enum SortOrder: String, CaseIterable, Identifiable {
        case name, size, lastUsed
        var id: String { rawValue }
        var title: String {
            switch self {
            case .name: L("名称")
            case .size: L("大小")
            case .lastUsed: L("最近使用")
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case loadingApps
        case ready
        case findingLeftovers
        case quitting
        case uninstalling
        case finished(UninstallReport)
    }

    private(set) var phase: Phase = .idle
    private(set) var apps: [InstalledApp] = []
    private(set) var usage: [String: AppUsage] = [:]
    private(set) var selectedApp: InstalledApp?
    private(set) var leftovers: [AppLeftover] = []
    private(set) var selection: Set<String> = []
    private(set) var quitFailed = false
    var searchText = ""
    var sortOrder: SortOrder = .name

    let history: CleanupHistoryModel

    @ObservationIgnored private let queue = DispatchQueue(label: "SJStats.uninstall", qos: .userInitiated)
    @ObservationIgnored private let sizeQueue = DispatchQueue(label: "SJStats.uninstall.size", qos: .utility)
    @ObservationIgnored private var cancelFlag = CancelFlag()
    /// 统计应用大小的后台任务单独取消：切换选中应用时不应打断它。
    @ObservationIgnored private var sizeFlag = CancelFlag()

    init(history: CleanupHistoryModel) {
        self.history = history
    }

    var isBusy: Bool {
        switch phase {
        case .loadingApps, .findingLeftovers, .quitting, .uninstalling: true
        default: false
        }
    }

    /// 按搜索词过滤、按当前排序方式排列的应用。
    var visibleApps: [InstalledApp] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let filtered = query.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
        switch sortOrder {
        case .name: return filtered
        case .size: return filtered.sorted { (usage[$0.path]?.size ?? 0) > (usage[$1.path]?.size ?? 0) }
        case .lastUsed:
            return filtered.sorted { (usage[$0.path]?.lastUsed ?? .distantPast) < (usage[$1.path]?.lastUsed ?? .distantPast) }
        }
    }

    var groupedLeftovers: [(kind: LeftoverKind, items: [AppLeftover])] {
        LeftoverKind.allCases.compactMap { kind in
            let items = leftovers.filter { $0.kind == kind }
            return items.isEmpty ? nil : (kind, items)
        }
    }

    var appSize: UInt64 { selectedApp.flatMap { usage[$0.path]?.size } ?? 0 }
    var selectedLeftovers: [AppLeftover] { leftovers.filter { selection.contains($0.id) } }
    var plannedBytes: UInt64 { plan.map(\.totalBytes) ?? 0 }
    var isSelectedAppRunning: Bool { selectedApp.map(UninstallServices.isRunning) ?? false }

    private var plan: UninstallPlan? {
        selectedApp.map { UninstallPlan(app: $0, appSize: appSize, selecting: selection, from: leftovers) }
    }

    // MARK: - 应用列表

    func loadIfNeeded() {
        if phase == .idle { reload() }
    }

    func reload() {
        guard !isBusy else { return }
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .loadingApps
        let ownID = Bundle.main.bundleIdentifier ?? "com.sjstats.app"
        let queue = queue
        Task {
            let found = await withCheckedContinuation { continuation in
                queue.async {
                    let apps = InstalledAppScanner(excludedBundleIDs: [ownID]).scan(isCancelled: { flag.isSet })
                    continuation.resume(returning: apps)
                }
            }
            guard !flag.isSet else { return }
            apps = found
            if let current = selectedApp, !found.contains(where: { $0.path == current.path }) { clearSelection() }
            phase = .ready
            sizeFlag.set()
            let sizes = CancelFlag()
            sizeFlag = sizes
            measureSizes(of: found, flag: sizes)
        }
    }

    /// 逐个统计大小与最近使用时间，统计完一个就刷新一个。
    private func measureSizes(of apps: [InstalledApp], flag: CancelFlag) {
        let sizeQueue = sizeQueue
        for app in apps where usage[app.path] == nil {
            sizeQueue.async {
                guard !flag.isSet else { return }
                let measured = AppUsage.measure(app.path, isCancelled: { flag.isSet })
                Task { @MainActor [weak self] in
                    guard let self, !flag.isSet else { return }
                    self.usage[app.path] = measured
                }
            }
        }
    }

    // MARK: - 选中应用与残留

    func select(_ app: InstalledApp) {
        guard !isBusy, app.path != selectedApp?.path else { return }
        selectedApp = app
        leftovers = []
        selection = []
        quitFailed = false
        findLeftovers(for: app)
    }

    private func findLeftovers(for app: InstalledApp) {
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .findingLeftovers
        let others = apps.filter { $0.path != app.path }
        let queue = queue
        Task {
            let found = await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: LeftoverFinder().find(for: app, otherApps: others, isCancelled: { flag.isSet }))
                }
            }
            guard !flag.isSet, selectedApp?.path == app.path else { return }
            leftovers = found
            selection = Set(found.filter(\.item.isRecommended).map(\.id))
            phase = .ready
        }
    }

    private func clearSelection() {
        selectedApp = nil
        leftovers = []
        selection = []
    }

    func isSelected(_ leftover: AppLeftover) -> Bool { selection.contains(leftover.id) }

    func toggle(_ leftover: AppLeftover) {
        guard !isBusy else { return }
        if selection.contains(leftover.id) { selection.remove(leftover.id) } else { selection.insert(leftover.id) }
    }

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    // MARK: - 卸载

    /// 应用在运行时先请求退出，退出后再卸载；没能退出就停下来提示用户。
    func uninstall() {
        guard !isBusy, let plan else { return }
        Task {
            if UninstallServices.isRunning(plan.app) {
                phase = .quitting
                guard await UninstallServices.quit(plan.app) else {
                    quitFailed = true
                    phase = .ready
                    return
                }
            }
            await perform(plan)
        }
    }

    private func perform(_ plan: UninstallPlan) async {
        phase = .uninstalling
        let queue = queue
        let report = await withCheckedContinuation { continuation in
            queue.async {
                let uninstaller = AppUninstaller(
                    remover: UninstallTrash(),
                    isRunning: UninstallServices.isRunning,
                    unloadLaunchAgent: UninstallServices.unloadLaunchAgent
                )
                continuation.resume(returning: uninstaller.execute(plan))
            }
        }
        history.record(CleanupHistoryEntry(uninstall: report))
        if report.appRemoved {
            apps.removeAll { $0.path == plan.app.path }
            usage[plan.app.path] = nil
            let removed = Set(report.leftovers.outcomes.filter(\.result.isRemoved).map(\.id))
            leftovers.removeAll { removed.contains($0.id) }
            selection.subtract(removed)
        }
        phase = .finished(report)
    }

    func dismissReport() {
        guard case let .finished(report) = phase else { return }
        if report.appRemoved { clearSelection() }
        phase = .ready
    }

    func cancel() {
        cancelFlag.set()
        sizeFlag.set()
        if phase == .loadingApps || phase == .findingLeftovers { phase = apps.isEmpty ? .idle : .ready }
    }
}
