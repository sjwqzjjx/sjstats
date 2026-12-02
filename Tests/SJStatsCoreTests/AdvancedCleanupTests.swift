import Foundation
import os
import Testing
@testable import SJStatsCore

/// 临时主目录，模拟用户文件夹。
private struct TempHome {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sjstats-large-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    @discardableResult
    func file(_ path: String, bytes: Int) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: file)
        return file
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

private final class TrashRecorder: FileRemover, Sendable {
    private let trashed = OSAllocatedUnfairLock(initialState: [String]())
    private let deleted = OSAllocatedUnfairLock(initialState: [String]())
    var trashedPaths: [String] { trashed.withLock { $0 } }
    var deletedPaths: [String] { deleted.withLock { $0 } }

    func moveToTrash(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        trashed.withLock { $0.append(url.path) }
    }

    func delete(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        deleted.withLock { $0.append(url.path) }
    }
}

@Suite("大文件查找")
struct LargeFileFinderTests {
    @Test("只列出超过阈值的普通文件，按大小降序")
    func findsLargeFilesSorted() throws {
        let home = try TempHome()
        defer { home.remove() }
        try home.file("Documents/big.mov", bytes: 300_000)
        try home.file("Documents/nested/bigger.iso", bytes: 500_000)
        try home.file("Documents/small.txt", bytes: 1_000)
        try home.file("Movies/clip.mp4", bytes: 200_000)

        let files = LargeFileFinder(home: home.url).find(minimumSize: 150_000)
        #expect(files.map(\.name) == ["bigger.iso", "big.mov", "clip.mp4"])
        #expect(files.allSatisfy { $0.ruleID == .largeFile && $0.safety == .review && !$0.isRecommended })
        let first = try #require(files.first)
        #expect(first.rootPath.hasSuffix("/Documents"))
        #expect(first.size >= 500_000)
    }

    @Test("跳过资源库、隐藏目录、软件包内部与符号链接")
    func skipsProtectedLocations() throws {
        let home = try TempHome()
        defer { home.remove() }
        try home.file("Library/Caches/huge.bin", bytes: 400_000)
        try home.file(".hidden/huge.bin", bytes: 400_000)
        try home.file("Documents/.secret.bin", bytes: 400_000)
        try home.file("Pictures/Photos Library.photoslibrary/originals/a.heic", bytes: 400_000)
        let target = try home.file("Documents/real.bin", bytes: 400_000)
        try home.file("Desktop/small.txt", bytes: 10)
        try home.file("Documents/app/node_modules/pkg/huge.node", bytes: 400_000)
        try FileManager.default.createSymbolicLink(
            at: home.url.appendingPathComponent("Desktop/link.bin"), withDestinationURL: target
        )

        let files = LargeFileFinder(home: home.url).find(minimumSize: 100_000)
        #expect(files.map(\.name) == ["real.bin"])
    }

    @Test("排除列表中的路径不出现，数量受上限约束")
    func honorsExclusionsAndLimit() throws {
        let home = try TempHome()
        defer { home.remove() }
        for index in 0..<5 { try home.file("Documents/f\(index).bin", bytes: 100_000 + index * 10_000) }
        let finder = LargeFileFinder(home: home.url)
        let all = finder.find(minimumSize: 50_000)
        let excluded = try #require(all.first).path

        let limited = finder.find(minimumSize: 50_000, limit: 2, excluded: [excluded])
        #expect(limited.count == 2)
        #expect(!limited.contains { $0.path == excluded })
    }

    @Test("找到的大文件经执行器复核后移到废纸篓，即使开启直接删除也不会永久删除")
    func largeFilesAlwaysTrashed() throws {
        let home = try TempHome()
        defer { home.remove() }
        try home.file("Downloads/movie.mkv", bytes: 300_000)
        let files = LargeFileFinder(home: home.url).find(minimumSize: 100_000)
        let remover = TrashRecorder()
        let report = CleanupExecutor(home: home.url, remover: remover)
            .execute(CleanupPlan(selecting: Set(files.map(\.id)), from: files), deleteSafeDirectly: true)
        #expect(report.removedCount == 1)
        #expect(remover.trashedPaths.count == 1)
        #expect(remover.deletedPaths.isEmpty)
    }
}

@Suite("本地快照与管理员命令")
struct AdminCommandTests {
    @Test("解析 tmutil 输出，只保留时间机器快照")
    func parsesSnapshots() {
        let output = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-01-101530.local
        com.apple.os.update-ABCDEF
        com.apple.TimeMachine.2026-11-30-235959.local

        """
        let snapshots = LocalSnapshotParser.parse(output)
        #expect(snapshots.map(\.dateString) == ["2026-12-01-101530", "2026-11-30-235959"])
        #expect(snapshots.first?.date != nil)
    }

    @Test("清除文件缓存命令")
    func purgeScript() {
        #expect(AdminCommand.purge.shellCommand == "/usr/sbin/purge")
        #expect(AdminCommand.purge.appleScriptSource
            == #"do shell script "/usr/sbin/purge" with administrator privileges"#)
    }

    @Test("删除快照命令逐个日期拼接")
    func deleteSnapshotsScript() {
        let command = AdminCommand.deleteLocalSnapshots(["2026-12-01-101530", "2026-11-30-235959"])
        #expect(command.shellCommand
            == "/usr/bin/tmutil deletelocalsnapshots 2026-12-01-101530; /usr/bin/tmutil deletelocalsnapshots 2026-11-30-235959")
    }

    @Test("非法日期或空列表不生成命令，防止注入", arguments: [
        [String](), ["2026-12-01"], ["2026-12-01-101530; rm -rf ~"], ["2026-12-01-10153\""],
    ])
    func rejectsInvalidDates(_ dates: [String]) {
        #expect(AdminCommand.deleteLocalSnapshots(dates).shellCommand == nil)
        #expect(AdminCommand.deleteLocalSnapshots(dates).appleScriptSource == nil)
    }
}

@Suite("清理设置：高级操作")
struct AdvancedSettingsTests {
    @Test("高级操作默认隐藏，旧数据缺字段时回落默认值")
    func advancedHiddenByDefault() throws {
        #expect(CleanupSettings.default.showAdvancedActions == false)
        let decoded = try JSONDecoder().decode(CleanupSettings.self, from: Data(#"{"logRetentionDays":14}"#.utf8))
        #expect(decoded.showAdvancedActions == false)
        #expect(decoded.logRetentionDays == 14)
        let enabled = try JSONDecoder().decode(CleanupSettings.self, from: Data(#"{"showAdvancedActions":true}"#.utf8))
        #expect(enabled.showAdvancedActions)
    }

    @Test("大文件阈值只接受预设值")
    func largeFileThreshold() throws {
        #expect(CleanupSettings.default.largeFileMinimumMB == 500)
        let decoded = try JSONDecoder().decode(CleanupSettings.self, from: Data(#"{"largeFileMinimumMB":123}"#.utf8))
        #expect(decoded.largeFileMinimumMB == 500)
    }
}

@Suite("日期区域")
struct LocalizerLocaleTests {
    @Test("区域跟随界面语言")
    func localeFollowsLanguage() {
        Localizer.$override.withValue(.english) {
            #expect(Localizer.locale.identifier == "en_US")
        }
        Localizer.$override.withValue(.chinese) {
            #expect(Localizer.locale.identifier == "zh_CN")
        }
    }
}
