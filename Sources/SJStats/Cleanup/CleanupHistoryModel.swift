import Observation
import os
import SJStatsCore

/// 清理历史：从本地文件读取，每次清理或退出应用后追加并保存。
@MainActor
@Observable
final class CleanupHistoryModel {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "Cleanup")

    private(set) var history: CleanupHistory
    private(set) var saveError: String?
    @ObservationIgnored private let store: CleanupHistoryStore

    init(store: CleanupHistoryStore = .standard) {
        self.store = store
        history = store.load()
    }

    func record(_ entry: CleanupHistoryEntry) {
        update(history.appending(entry))
    }

    func clear() {
        update(CleanupHistory())
    }

    private func update(_ next: CleanupHistory) {
        history = next
        do {
            try store.save(next)
            saveError = nil
        } catch {
            Self.logger.error("保存清理历史失败：\(error.localizedDescription, privacy: .public)")
            saveError = L("保存清理历史失败：%@", error.localizedDescription)
        }
    }
}
