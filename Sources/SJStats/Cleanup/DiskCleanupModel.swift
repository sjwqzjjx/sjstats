import AppKit
import Observation
import os
import SJStatsCore

/// 磁盘清理页的状态：扫描 → 勾选 → 执行 → 结果。
/// 扫描与执行都是阻塞的文件 I/O，放在独立队列上，不占用协作线程池。
@MainActor
@Observable
final class DiskCleanupModel {
    enum Phase: Equatable {
        case idle
        case scanning(CleanupRuleID?)
        case ready
        case cleaning
        case finished(CleanupReport)
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [CleanupItem] = []
    private(set) var selection: Set<String> = []
    private(set) var lastScan: Date?
    private(set) var trashState: TrashService.State = .idle

    let settings: AppSettings
    let history: CleanupHistoryModel

    @ObservationIgnored private let queue = DispatchQueue(label: "SJStats.cleanup", qos: .userInitiated)
    @ObservationIgnored private var cancelFlag = CancelFlag()

    init(settings: AppSettings, history: CleanupHistoryModel) {
        self.settings = settings
        self.history = history
    }

    private var cleanupSettings: CleanupSettings { settings.preferences.cleanup }

    /// 开启“直接删除”时，安全级项目不会进入废纸篓。
    var deletesSafeItemsDirectly: Bool { cleanupSettings.deleteSafeItemsDirectly }

    var isBusy: Bool {
        switch phase {
        case .scanning, .cleaning: true
        default: false
        }
    }

    var selectedItems: [CleanupItem] { items.filter { selection.contains($0.id) } }
    var selectedBytes: UInt64 { CleanupPlan(selecting: selection, from: items).totalBytes }
    var totalBytes: UInt64 { items.reduce(0) { $0 + $1.size } }

    /// 按类别分组，保持类别的固定顺序。
    var groups: [(category: CleanupCategory, items: [CleanupItem])] {
        CleanupCategory.allCases.compactMap { category in
            let members = items.filter { $0.category == category }
            return members.isEmpty ? nil : (category, members)
        }
    }

    func scan() {
        guard !isBusy else { return }
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .scanning(nil)
        let running = Self.runningApps()
        let rules = CleanupRule.rules(for: cleanupSettings)
        let excluded = Set(cleanupSettings.excludedPaths)
        let queue = queue
        Task {
            let found = await withCheckedContinuation { continuation in
                queue.async {
                    let result = CleanupScanner().scan(
                        rules: rules,
                        running: running,
                        excluded: excluded,
                        isCancelled: { flag.isSet },
                        progress: { rule in
                            Task { @MainActor [weak self] in self?.updateProgress(rule.id, flag: flag) }
                        }
                    )
                    continuation.resume(returning: result)
                }
            }
            guard !flag.isSet else { return }
            items = found
            selection = Set(found.filter(\.isRecommended).map(\.id))
            lastScan = Date()
            phase = .ready
        }
    }

    func clean() {
        let plan = CleanupPlan(selecting: selection, from: items)
        guard !isBusy, !plan.isEmpty else { return }
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .cleaning
        let deleteDirectly = deletesSafeItemsDirectly
        let queue = queue
        Task {
            let report = await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: CleanupExecutor().execute(
                        plan, deleteSafeDirectly: deleteDirectly, isCancelled: { flag.isSet }
                    ))
                }
            }
            // 文件已经处理，无论界面是否还在都记入历史。
            if !report.outcomes.isEmpty { history.record(CleanupHistoryEntry(report: report)) }
            // 期间若已开始新一轮操作（窗口关闭后重开），结果不再写回，避免污染新的扫描结果。
            guard flag === cancelFlag else { return }
            let removed = Set(report.outcomes.filter(\.result.isRemoved).map(\.id))
            items.removeAll { removed.contains($0.id) }
            selection.subtract(removed)
            phase = .finished(report)
        }
    }

    /// 窗口关闭时中止正在进行的扫描（执行中的清理会在当前项完成后停止）。
    func cancel() {
        cancelFlag.set()
        // 执行中的清理无法中途撤回，保持“清理中”直到当前项完成，由完成回调收尾。
        if case .scanning = phase { phase = items.isEmpty ? .idle : .ready }
    }

    func dismissReport() {
        if case .finished = phase { phase = .ready }
    }

    func isSelected(_ item: CleanupItem) -> Bool { selection.contains(item.id) }

    func toggle(_ item: CleanupItem) {
        guard !isBusy else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    /// 类别勾选状态：nil 表示部分勾选。
    func categoryState(_ category: CleanupCategory) -> Bool? {
        let ids = items.filter { $0.category == category }.map(\.id)
        let chosen = ids.filter(selection.contains).count
        if chosen == 0 { return false }
        return chosen == ids.count ? true : nil
    }

    func setCategory(_ category: CleanupCategory, selected: Bool) {
        guard !isBusy else { return }
        let ids = items.filter { $0.category == category }.map(\.id)
        if selected { selection.formUnion(ids) } else { selection.subtract(ids) }
    }

    /// 不再显示此项：写入排除列表，并从当前结果中移除。
    func exclude(_ item: CleanupItem) {
        guard !isBusy else { return }
        settings.preferences.cleanup = cleanupSettings.excluding(item.path)
        items.removeAll { $0.id == item.id }
        selection.remove(item.id)
    }

    /// 让访达清空废纸篓（首次会请求“自动化”权限）。
    func emptyTrash() {
        guard trashState != .emptying else { return }
        trashState = .emptying
        Task {
            trashState = await TrashService.emptyTrash()
        }
    }

    func dismissTrashState() {
        if trashState != .emptying { trashState = .idle }
    }

    func reveal(_ item: CleanupItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    private func updateProgress(_ rule: CleanupRuleID, flag: CancelFlag) {
        guard flag === cancelFlag, case .scanning = phase else { return }
        phase = .scanning(rule)
    }

    private static func runningApps() -> [CacheOwnerApp] {
        NSWorkspace.shared.runningApplications
            .map { CacheOwnerApp(bundleID: $0.bundleIdentifier, name: $0.localizedName) }
    }
}

/// 跨队列的取消标记。
final class CancelFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isSet: Bool { state.withLock { $0 } }

    func set() { state.withLock { $0 = true } }
}
