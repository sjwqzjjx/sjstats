import Observation
import SJStatsCore

/// 高级页的状态：清除文件缓存、删除时间机器本地快照。两者都需要管理员密码，默认在设置中隐藏。
@MainActor
@Observable
final class AdvancedCleanupModel {
    enum PurgeState: Equatable {
        case idle
        case running
        /// 清除前后的文件缓存大小。
        case done(before: UInt64?, after: UInt64?)
        case failed(String)
    }

    enum SnapshotState: Equatable {
        case idle
        case loading
        case loaded
        case deleting
        case failed(String)
    }

    /// 清除后等待多久再读取内存，让采样跟上。
    static let settleDelay: Duration = .seconds(3)

    let store: MonitorStore
    private(set) var purgeState: PurgeState = .idle
    private(set) var snapshotState: SnapshotState = .idle
    private(set) var snapshots: [LocalSnapshot] = []
    private(set) var selection: Set<String> = []
    private(set) var snapshotMessage: String?

    init(store: MonitorStore) {
        self.store = store
    }

    var isSnapshotBusy: Bool { snapshotState == .loading || snapshotState == .deleting }

    func purge() {
        guard purgeState != .running else { return }
        purgeState = .running
        let before = store.snapshot.memory?.fileCache
        Task {
            switch await AdminRunner.run(.purge) {
            case .succeeded:
                try? await Task.sleep(for: Self.settleDelay)
                purgeState = .done(before: before, after: store.snapshot.memory?.fileCache)
            case .cancelled:
                purgeState = .idle
            case let .failed(message):
                purgeState = .failed(message)
            }
        }
    }

    func dismissPurge() {
        if purgeState != .running { purgeState = .idle }
    }

    func loadSnapshots() {
        guard !isSnapshotBusy else { return }
        snapshotState = .loading
        Task {
            switch await LocalSnapshotService.list() {
            case let .success(list):
                snapshots = list
                selection.formIntersection(Set(list.map(\.id)))
                snapshotState = .loaded
            case let .failure(error):
                snapshotState = .failed(error.message)
            }
        }
    }

    func isSelected(_ snapshot: LocalSnapshot) -> Bool { selection.contains(snapshot.id) }

    func toggle(_ snapshot: LocalSnapshot) {
        guard !isSnapshotBusy else { return }
        if selection.contains(snapshot.id) { selection.remove(snapshot.id) } else { selection.insert(snapshot.id) }
    }

    func deleteSelectedSnapshots() {
        let dates = snapshots.map(\.dateString).filter(selection.contains)
        guard !isSnapshotBusy, !dates.isEmpty else { return }
        snapshotState = .deleting
        snapshotMessage = nil
        Task {
            let outcome = await AdminRunner.run(.deleteLocalSnapshots(dates))
            switch outcome {
            case .succeeded:
                snapshotMessage = L("已删除 %@ 个本地快照。", String(dates.count))
                selection.removeAll()
            case .cancelled:
                break
            case let .failed(message):
                snapshotMessage = L("删除失败：%@", message)
            }
            snapshotState = .idle
            loadSnapshots()
        }
    }
}
