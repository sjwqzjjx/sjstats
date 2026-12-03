import Foundation
import os

/// 一次清理的记录：磁盘清理或退出应用。
public struct CleanupHistoryEntry: Sendable, Equatable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case disk
        case memory
        case uninstall
    }

    public let id: UUID
    public let date: Date
    public let kind: Kind
    /// 磁盘：成功清理的项目数；内存：请求退出的应用数；卸载：移走的项目数（含应用本身）。
    public let itemCount: Int
    /// 磁盘：清理掉的大小；内存：已用内存的减少量。
    public let freedBytes: UInt64
    /// 其中直接删除（未进废纸篓）的大小。
    public let deletedBytes: UInt64
    public let problemCount: Int
    /// 退出或卸载的应用名称（内存、卸载）。
    public let apps: [String]

    public init(report: CleanupReport, date: Date = Date()) {
        id = UUID()
        self.date = date
        kind = .disk
        itemCount = report.removedCount
        freedBytes = report.removedBytes
        deletedBytes = report.deletedBytes
        problemCount = report.problems.count
        apps = []
    }

    public init(uninstall report: UninstallReport, date: Date = Date()) {
        id = UUID()
        self.date = date
        kind = .uninstall
        itemCount = (report.appRemoved ? 1 : 0) + report.leftovers.removedCount
        freedBytes = report.removedBytes
        deletedBytes = 0
        problemCount = (report.appRemoved ? 0 : 1) + report.leftovers.problems.count
        apps = [report.app.name]
    }

    public init(quitApps: [String], freedBytes: UInt64, problemCount: Int = 0, date: Date = Date()) {
        id = UUID()
        self.date = date
        kind = .memory
        itemCount = quitApps.count
        self.freedBytes = freedBytes
        deletedBytes = 0
        self.problemCount = problemCount
        apps = quitApps
    }
}

/// 清理历史，按时间倒序。
public struct CleanupHistory: Sendable, Equatable, Codable {
    public static let defaultLimit = 100

    public let entries: [CleanupHistoryEntry]

    public init(entries: [CleanupHistoryEntry] = []) {
        self.entries = entries
    }

    /// 返回加入新条目后的历史，超过上限时丢弃最旧的。
    public func appending(_ entry: CleanupHistoryEntry, limit: Int = defaultLimit) -> CleanupHistory {
        CleanupHistory(entries: Array(([entry] + entries).sorted { $0.date > $1.date }.prefix(limit)))
    }

    public var totalFreedBytes: UInt64 { entries.reduce(0) { $0 + $1.freedBytes } }

    /// 只统计磁盘清理与卸载的释放量（内存减少量口径不同，不混在一起）。
    public var diskFreedBytes: UInt64 { entries.filter { $0.kind != .memory }.reduce(0) { $0 + $1.freedBytes } }
}

/// 清理历史的本地文件存储（JSON）。
public struct CleanupHistoryStore: Sendable {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "Cleanup")

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// 默认位置：~/Library/Application Support/SJStats/cleanup-history.json
    public static var standard: CleanupHistoryStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return CleanupHistoryStore(url: base.appendingPathComponent("SJStats/cleanup-history.json"))
    }

    /// 文件不存在或损坏时返回空历史（损坏时记录日志）。
    public func load() -> CleanupHistory {
        guard let data = try? Data(contentsOf: url) else { return CleanupHistory() }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CleanupHistory.self, from: data)
        } catch {
            Self.logger.error("清理历史无法读取：\(error.localizedDescription, privacy: .public)")
            return CleanupHistory()
        }
    }

    public func save(_ history: CleanupHistory) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(history).write(to: url, options: .atomic)
    }
}
