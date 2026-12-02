import AppKit
import Observation
import SJStatsCore

/// 内存优化页的状态：勾选应用 → 请求退出 → 等待 → 结果（含前后对比与仍在运行的应用）。
@MainActor
@Observable
final class MemoryCleanupModel {
    struct QuitResult: Equatable {
        let requested: [String]
        let failures: [String]
        /// 等待后仍未退出的应用（可能在提示保存文档），可选择强制退出。
        var stillRunning: [ProcessGroup]
        let before: MemoryUsage?
        let after: MemoryUsage?

        /// 已用内存的减少量；没有减少时为 0。
        var usedDecrease: UInt64 {
            guard let before, let after, before.used > after.used else { return 0 }
            return before.used - after.used
        }
    }

    enum Phase: Equatable {
        case idle
        case waiting
        case done(QuitResult)
    }

    /// 请求退出后等待多久再统计结果。
    static let settleDelay: Duration = .seconds(5)
    static let processReason = "cleanup"

    let store: MonitorStore
    let history: CleanupHistoryModel
    private(set) var phase: Phase = .idle
    private(set) var selection: Set<String> = []

    init(store: MonitorStore, history: CleanupHistoryModel) {
        self.store = store
        self.history = history
    }

    var candidates: [ProcessGroup] {
        MemoryAdvisor.candidates(from: store.processSnapshot.groups, excludingPid: getpid())
    }

    var selectedGroups: [ProcessGroup] { candidates.filter { selection.contains($0.id) } }
    var selectedBytes: UInt64 { selectedGroups.reduce(0) { $0 + ($1.memory ?? 0) } }
    var isWaiting: Bool { phase == .waiting }

    func setVisible(_ visible: Bool) {
        store.setProcessSampling(visible, reason: Self.processReason)
    }

    func isSelected(_ group: ProcessGroup) -> Bool { selection.contains(group.id) }

    func toggle(_ group: ProcessGroup) {
        guard !isWaiting else { return }
        if selection.contains(group.id) { selection.remove(group.id) } else { selection.insert(group.id) }
    }

    /// 优雅退出所选应用：应用会自行提示保存未保存的文档。
    func quitSelected() {
        let groups = selectedGroups
        guard !isWaiting, !groups.isEmpty else { return }
        let before = store.snapshot.memory
        let failures = groups.compactMap { ProcessTerminator.terminate($0, mode: .graceful)?.message }
        selection.removeAll()
        phase = .waiting
        Task { [weak self] in
            try? await Task.sleep(for: Self.settleDelay)
            guard let self else { return }
            let result = QuitResult(
                requested: groups.map(\.name),
                failures: failures,
                stillRunning: groups.filter(Self.isStillRunning),
                before: before,
                after: self.store.snapshot.memory
            )
            self.history.record(CleanupHistoryEntry(
                quitApps: result.requested, freedBytes: result.usedDecrease, problemCount: failures.count
            ))
            self.phase = .done(result)
        }
    }

    /// 强制退出仍在运行的应用（未保存的内容会丢失，界面上需二次确认）。
    func forceQuit(_ group: ProcessGroup) {
        guard case var .done(result) = phase else { return }
        if let failure = ProcessTerminator.terminate(group, mode: .force) {
            result = QuitResult(
                requested: result.requested, failures: result.failures + [failure.message],
                stillRunning: result.stillRunning, before: result.before, after: result.after
            )
        }
        result.stillRunning.removeAll { $0.id == group.id }
        phase = .done(result)
    }

    func dismissResult() {
        if case .done = phase { phase = .idle }
    }

    private static func isStillRunning(_ group: ProcessGroup) -> Bool {
        guard let pid = group.appPid, let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return !app.isTerminated
    }
}
