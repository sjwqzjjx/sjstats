import AppKit
import Observation
import SJStatsCore

/// 大文件页的状态：查找 → 勾选 → 移到废纸篓 → 结果。
/// 查找要遍历“文稿”“桌面”等受隐私保护的文件夹，会触发系统授权提示，因此只在用户点击后才开始。
@MainActor
@Observable
final class LargeFileModel {
    enum Phase: Equatable {
        case idle
        case scanning(String?)
        case ready
        case cleaning
        case finished(CleanupReport)
    }

    private(set) var phase: Phase = .idle
    private(set) var items: [CleanupItem] = []
    private(set) var selection: Set<String> = []
    private(set) var lastScan: Date?

    let settings: AppSettings
    let history: CleanupHistoryModel

    @ObservationIgnored private let queue = DispatchQueue(label: "SJStats.largeFiles", qos: .userInitiated)
    @ObservationIgnored private var cancelFlag = CancelFlag()

    init(settings: AppSettings, history: CleanupHistoryModel) {
        self.settings = settings
        self.history = history
    }

    var minimumMB: Int {
        get { settings.preferences.cleanup.largeFileMinimumMB }
        set { settings.preferences.cleanup.largeFileMinimumMB = newValue }
    }

    var isBusy: Bool {
        switch phase {
        case .scanning, .cleaning: true
        default: false
        }
    }

    var selectedItems: [CleanupItem] { items.filter { selection.contains($0.id) } }
    var selectedBytes: UInt64 { CleanupPlan(selecting: selection, from: items).totalBytes }
    var totalBytes: UInt64 { items.reduce(0) { $0 + $1.size } }

    func find() {
        guard !isBusy else { return }
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .scanning(nil)
        let minimum = settings.preferences.cleanup.largeFileMinimumBytes
        let excluded = Set(settings.preferences.cleanup.excludedPaths)
        let queue = queue
        Task {
            let found = await withCheckedContinuation { continuation in
                queue.async {
                    let result = LargeFileFinder().find(
                        minimumSize: minimum,
                        excluded: excluded,
                        isCancelled: { flag.isSet },
                        progress: { name in
                            Task { @MainActor [weak self] in self?.updateProgress(name, flag: flag) }
                        }
                    )
                    continuation.resume(returning: result)
                }
            }
            guard !flag.isSet else { return }
            items = found
            // 大文件都是用户自己的内容，一律不默认勾选。
            selection = []
            lastScan = Date()
            phase = .ready
        }
    }

    /// 大文件始终移到废纸篓，不受“直接删除”设置影响。
    func trashSelected() {
        let plan = CleanupPlan(selecting: selection, from: items)
        guard !isBusy, !plan.isEmpty else { return }
        let flag = CancelFlag()
        cancelFlag = flag
        phase = .cleaning
        let queue = queue
        Task {
            let report = await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: CleanupExecutor().execute(plan, isCancelled: { flag.isSet }))
                }
            }
            if !report.outcomes.isEmpty { history.record(CleanupHistoryEntry(report: report)) }
            guard flag === cancelFlag else { return }
            let removed = Set(report.outcomes.filter(\.result.isRemoved).map(\.id))
            items.removeAll { removed.contains($0.id) }
            selection.subtract(removed)
            phase = .finished(report)
        }
    }

    func cancel() {
        cancelFlag.set()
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

    func exclude(_ item: CleanupItem) {
        guard !isBusy else { return }
        settings.preferences.cleanup = settings.preferences.cleanup.excluding(item.path)
        items.removeAll { $0.id == item.id }
        selection.remove(item.id)
    }

    func reveal(_ item: CleanupItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    private func updateProgress(_ name: String, flag: CancelFlag) {
        guard flag === cancelFlag, case .scanning = phase else { return }
        phase = .scanning(name)
    }
}
