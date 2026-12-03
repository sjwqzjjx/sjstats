import Foundation
import os
import Testing
@testable import SJStatsCore

/// 在临时目录里搭建一个假的用户主目录。
private struct FakeHome {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sjstats-cleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    @discardableResult
    func file(_ path: String, bytes: Int = 5_000, modified: Date? = nil) throws -> URL {
        let file = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: file)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
        }
        return file
    }

    func directory(_ path: String) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent(path), withIntermediateDirectories: true)
    }

    func symlink(_ path: String, to destination: URL) throws {
        let link = url.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: destination)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    func scanner(now: Date = Date()) -> CleanupScanner { CleanupScanner(home: url, now: now) }
}

/// 测试用的删除器：真正删除文件并记录路径，不触碰用户的废纸篓。
private final class RecordingRemover: FileRemover, Sendable {
    private let removed = OSAllocatedUnfairLock(initialState: [String]())
    private let deleted = OSAllocatedUnfairLock(initialState: [String]())
    let failing: Set<String>

    init(failing: Set<String> = []) { self.failing = failing }

    var paths: [String] { removed.withLock { $0 } }
    var deletedPaths: [String] { deleted.withLock { $0 } }

    func moveToTrash(_ url: URL) throws {
        if failing.contains(url.lastPathComponent) { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.removeItem(at: url)
        removed.withLock { $0.append(url.path) }
    }

    func delete(_ url: URL) throws {
        if failing.contains(url.lastPathComponent) { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.removeItem(at: url)
        deleted.withLock { $0.append(url.path) }
    }
}

private func rule(_ id: CleanupRuleID) -> CleanupRule {
    CleanupRule.builtIn.first { $0.id == id }!
}

@Suite("清理规则")
struct CleanupRuleTests {
    @Test("内置规则：编号唯一、路径相对主目录、除大文件外每个类别都有规则")
    func builtIn() {
        let rules = CleanupRule.builtIn
        #expect(Set(rules.map(\.id)).count == rules.count)
        #expect(rules.allSatisfy { !$0.root.hasPrefix("/") && !$0.root.contains("..") && !$0.root.isEmpty })
        #expect(Set(rules.map(\.category)) == Set(CleanupCategory.allCases).subtracting([.largeFiles, .appLeftovers]))
        #expect(!rules.contains { $0.id == .largeFile })
    }

    @Test("应用缓存规则排除包管理器各自的缓存目录，避免重复计算")
    func noOverlap() {
        guard case let .children(excluding, _) = rule(.userCaches).match else {
            Issue.record("应用缓存应按子项匹配")
            return
        }
        let nested = CleanupRule.builtIn.filter { $0.root.hasPrefix("Library/Caches/") }
        #expect(!nested.isEmpty)
        for item in nested {
            #expect(excluding.contains(String(item.root.dropFirst("Library/Caches/".count))))
        }
    }

    @Test("运行中的应用：名称等于或以 bundle ID 加点开头，或等于应用名", arguments: [
        ("com.google.Chrome", "Google Chrome"),
        ("com.google.chrome", "Google Chrome"),
        ("com.tencent.workbuddy.mac.BundleMigration", "WorkBuddy"),
        ("Visual Studio Code", "Visual Studio Code"),
        ("Google", "Google Chrome"),
        ("JetBrains", "IntelliJ IDEA"),
    ])
    func owner(child: String, expected: String) {
        let running = [
            CacheOwnerApp(bundleID: "com.google.Chrome", name: "Google Chrome"),
            CacheOwnerApp(bundleID: "com.tencent.workbuddy.mac", name: "WorkBuddy"),
            CacheOwnerApp(bundleID: "com.microsoft.VSCode", name: "Visual Studio Code"),
            CacheOwnerApp(bundleID: "com.jetbrains.intellij", name: "IntelliJ IDEA"),
        ]
        #expect(CleanupOwnership.owner(ofChild: child, running: running) == expected)
    }

    @Test("不相关的名称不算占用")
    func noOwner() {
        let running = [CacheOwnerApp(bundleID: "com.google.Chrome", name: "Google Chrome")]
        #expect(CleanupOwnership.owner(ofChild: "com.google.ChromeBeta", running: running) == nil)
        #expect(CleanupOwnership.owner(ofChild: "GoogleUpdater", running: running) == nil)
        #expect(CleanupOwnership.owner(ofChild: "electron", running: [CacheOwnerApp(bundleID: "com.electron.foo", name: "Foo")]) == nil)
        #expect(CleanupOwnership.owner(ofChild: "x", running: [CacheOwnerApp(bundleID: nil, name: nil)]) == nil)
    }
}

@Suite("清理扫描")
struct CleanupScannerTests {
    @Test("应用缓存：列出子项，跳过苹果系统缓存、隐藏文件、符号链接与空目录")
    func appCaches() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let outside = try FakeHome()
        defer { outside.remove() }
        try home.file("Library/Caches/com.foo.App/a.bin", bytes: 10_000)
        try home.file("Library/Caches/com.foo.App/sub/b.bin", bytes: 4_000)
        try home.file("Library/Caches/loose.db", bytes: 3_000)
        try home.file("Library/Caches/com.apple.Safari/x", bytes: 3_000)
        try home.file("Library/Caches/.DS_Store", bytes: 3_000)
        try home.file("Library/Caches/Homebrew/x.tar.gz", bytes: 3_000)
        try home.directory("Library/Caches/empty")
        try outside.file("big", bytes: 50_000)
        try home.symlink("Library/Caches/link", to: outside.url)

        let items = home.scanner().scan(rules: [rule(.userCaches)])
        #expect(items.map(\.name).sorted() == ["com.foo.App", "loose.db"])
        let app = try #require(items.first { $0.name == "com.foo.App" })
        #expect(app.size >= 14_000)
        #expect(app.category == .appCaches)
        #expect(app.isRecommended)
        #expect(app.path.hasSuffix("/Library/Caches/com.foo.App"))
        #expect(app.rootPath.hasSuffix("/Library/Caches"))
    }

    @Test("对应应用正在运行时标注占用，且不推荐默认勾选")
    func inUse() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/com.foo.App/a.bin")
        let items = home.scanner().scan(
            rules: [rule(.userCaches)], running: [CacheOwnerApp(bundleID: "com.foo.App", name: "Foo")]
        )
        #expect(items.first?.inUseBy == "Foo")
        #expect(items.first?.isRecommended == false)
    }

    @Test("包管理器缓存：整个目录作为一项；需确认级别不推荐")
    func itself() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/Homebrew/downloads/a.tar.gz", bytes: 8_000)
        try home.file("go/pkg/mod/github.com/x/y.go", bytes: 8_000)
        let items = home.scanner().scan(rules: [rule(.homebrew), rule(.goModules), rule(.npm)])
        #expect(items.map(\.ruleID).sorted { $0.rawValue < $1.rawValue } == [.goModules, .homebrew])
        let brew = try #require(items.first { $0.ruleID == .homebrew })
        #expect(brew.path.hasSuffix("/Library/Caches/Homebrew"))
        #expect(brew.rootPath == brew.path)
        #expect(brew.isRecommended)
        #expect(items.first { $0.ruleID == .goModules }?.isRecommended == false)
    }

    @Test("日志：只列出最近一次修改早于保留天数的子项，崩溃报告单独成类")
    func logs() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let now = Date()
        let old = now.addingTimeInterval(-30 * 86_400)
        try home.file("Library/Logs/OldApp/a.log", modified: old)
        try home.file("Library/Logs/OldApp/b.log", modified: old)
        try home.file("Library/Logs/MixedApp/a.log", modified: old)
        try home.file("Library/Logs/MixedApp/b.log", modified: now)
        try home.file("Library/Logs/old.log", modified: old)
        try home.file("Library/Logs/DiagnosticReports/x.ips", modified: now)

        let items = home.scanner(now: now).scan(rules: [rule(.userLogs), rule(.crashReports)])
        #expect(items.filter { $0.ruleID == .userLogs }.map(\.name).sorted() == ["OldApp", "old.log"])
        #expect(items.filter { $0.ruleID == .crashReports }.map(\.name) == ["x.ips"])
    }

    @Test("根目录本身是符号链接时整条规则跳过")
    func symlinkRoot() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let outside = try FakeHome()
        defer { outside.remove() }
        try outside.file("Caches/com.foo/a.bin")
        try home.directory("Library")
        try home.symlink("Library/Caches", to: outside.url.appendingPathComponent("Caches"))
        #expect(home.scanner().scan(rules: [rule(.userCaches)]).isEmpty)
    }

    @Test("中途取消时返回空结果")
    func cancelled() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/com.foo/a.bin")
        #expect(home.scanner().scan(rules: [rule(.userCaches)], isCancelled: { true }).isEmpty)
    }
}

@Suite("清理执行")
struct CleanupExecutorTests {
    private func scanCaches(_ home: FakeHome) -> [CleanupItem] {
        home.scanner().scan(rules: [rule(.userCaches)])
    }

    @Test("计划只包含勾选项，并去掉已被父目录覆盖的子项")
    func plan() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x", bytes: 1_000)
        try home.file("Library/Caches/b/x", bytes: 1_000)
        let items = scanCaches(home)
        let a = try #require(items.first { $0.name == "a" })
        let nested = CleanupItem(
            ruleID: a.ruleID, category: a.category, safety: a.safety, name: "x", path: a.path + "/x",
            rootPath: a.rootPath, identity: a.identity, size: 1, lastModified: nil, inUseBy: nil
        )
        let plan = CleanupPlan(selecting: [a.id, nested.id], from: items + [nested, a])
        #expect(plan.items.map(\.name) == ["a"])
        #expect(plan.totalBytes == a.size)
    }

    @Test("正常执行：移除计划中的项目并累计释放量")
    func executes() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x", bytes: 4_000)
        try home.file("Library/Caches/b/x", bytes: 4_000)
        let items = scanCaches(home)
        let remover = RecordingRemover()
        let report = CleanupExecutor(home: home.url, remover: remover)
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.removedCount == 2)
        #expect(report.removedBytes == items.reduce(0) { $0 + $1.size })
        #expect(remover.paths.count == 2)
        #expect(!FileManager.default.fileExists(atPath: home.url.appendingPathComponent("Library/Caches/a").path))
    }

    @Test("扫描后被替换为符号链接：拒绝删除")
    func swappedForSymlink() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let victim = try FakeHome()
        defer { victim.remove() }
        try home.file("Library/Caches/a/x")
        try victim.file("important.txt")
        let items = scanCaches(home)
        try FileManager.default.removeItem(at: home.url.appendingPathComponent("Library/Caches/a"))
        try home.symlink("Library/Caches/a", to: victim.url)

        let remover = RecordingRemover()
        let report = CleanupExecutor(home: home.url, remover: remover)
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .skipped(.symlink))
        #expect(remover.paths.isEmpty)
        #expect(FileManager.default.fileExists(atPath: victim.url.appendingPathComponent("important.txt").path))
    }

    @Test("扫描后被换成另一个同名目录（inode 变化）：拒绝删除")
    func identityChanged() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x")
        let items = scanCaches(home)
        let a = home.url.appendingPathComponent("Library/Caches/a")
        try FileManager.default.moveItem(at: a, to: home.url.appendingPathComponent("moved"))
        try home.file("Library/Caches/a/y")

        let report = CleanupExecutor(home: home.url, remover: RecordingRemover())
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .skipped(.identityChanged))
    }

    @Test("扫描后已不存在：记为跳过")
    func missing() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x")
        let items = scanCaches(home)
        try FileManager.default.removeItem(at: home.url.appendingPathComponent("Library/Caches/a"))
        let report = CleanupExecutor(home: home.url, remover: RecordingRemover())
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .skipped(.missing))
        #expect(report.removedBytes == 0)
    }

    @Test("上级目录被换成指向别处的符号链接：路径越界，拒绝删除")
    func parentSwapped() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let elsewhere = try FakeHome()
        defer { elsewhere.remove() }
        try home.file("Library/Caches/a/x")
        let items = scanCaches(home)
        let caches = home.url.appendingPathComponent("Library/Caches")
        try FileManager.default.moveItem(at: caches, to: elsewhere.url.appendingPathComponent("Caches"))
        try home.symlink("Library/Caches", to: elsewhere.url.appendingPathComponent("Caches"))

        let report = CleanupExecutor(home: home.url, remover: RecordingRemover())
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .skipped(.outsideRoot))
    }

    @Test("不在主目录内的项目一律拒绝")
    func outsideHome() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let other = try FakeHome()
        defer { other.remove() }
        try other.file("Library/Caches/a/x")
        let items = other.scanner().scan(rules: [rule(.userCaches)])
        let report = CleanupExecutor(home: home.url, remover: RecordingRemover())
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .skipped(.outsideRoot))
    }

    @Test("删除失败：记录错误并继续处理其余项目")
    func failure() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x")
        try home.file("Library/Caches/b/x")
        let items = scanCaches(home)
        let report = CleanupExecutor(home: home.url, remover: RecordingRemover(failing: ["a"]))
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.removedCount == 1)
        #expect(report.failedCount == 1)
    }
}

@Suite("清理设置与新规则")
struct CleanupSettingsTests {
    @Test("规则随设置变化：日志保留天数与安装包天数")
    func rulesFollowSettings() {
        var settings = CleanupSettings.default
        settings.logRetentionDays = 30
        settings.installerAgeDays = 90
        let rules = CleanupRule.rules(for: settings)
        #expect(rules.first { $0.id == .userLogs }?.match == .childrenOlderThan(days: 30, excluding: ["DiagnosticReports"]))
        guard case let .filesOlderThan(days, extensions) = rules.first(where: { $0.id == .downloadedInstallers })?.match else {
            Issue.record("下载安装包规则应按文件与天数匹配")
            return
        }
        #expect(days == 90)
        #expect(extensions.contains("dmg") && extensions.contains("pkg"))
        #expect(CleanupRule.builtIn == CleanupRule.rules(for: .default))
    }

    @Test("非法的天数回落到默认值；旧设置缺少清理字段时用默认值")
    func decoding() throws {
        let decoded = try JSONDecoder().decode(
            CleanupSettings.self, from: Data(#"{"logRetentionDays": 5, "excludedPaths": ["/a"]}"#.utf8)
        )
        #expect(decoded.logRetentionDays == CleanupSettings.default.logRetentionDays)
        #expect(decoded.installerAgeDays == CleanupSettings.default.installerAgeDays)
        #expect(decoded.excludedPaths == ["/a"])
        #expect(decoded.deleteSafeItemsDirectly == false)
        let preferences = try JSONDecoder().decode(Preferences.self, from: Data(#"{"sampleInterval": 2}"#.utf8))
        #expect(preferences.cleanup == .default)
    }

    @Test("下载文件夹：只列出超过天数的安装包类文件，目录与其他文件不列")
    func installers() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let now = Date()
        let old = now.addingTimeInterval(-60 * 86_400)
        try home.file("Downloads/Old.dmg", modified: old)
        try home.file("Downloads/OLD2.PKG", modified: old)
        try home.file("Downloads/New.dmg", modified: now)
        try home.file("Downloads/report.pdf", modified: old)
        try home.file("Downloads/folder.zip/inner", modified: old)
        let items = home.scanner(now: now).scan(rules: [rule(.downloadedInstallers)])
        #expect(items.map(\.name).sorted() == ["OLD2.PKG", "Old.dmg"])
        #expect(items.allSatisfy { $0.safety == .review && $0.category == .installers })
    }

    @Test("开发工具：DerivedData 按子项列出，模拟器缓存整目录一项")
    func developerTools() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Developer/Xcode/DerivedData/App-abc/Build/x.o")
        try home.file("Library/Developer/CoreSimulator/Caches/dyld/x")
        let items = home.scanner().scan(rules: [rule(.xcodeDerivedData), rule(.simulatorCaches)])
        #expect(items.map(\.name).sorted() == ["App-abc", rule(.simulatorCaches).title].sorted())
        #expect(items.allSatisfy { $0.category == .developerTools })
    }

    @Test("排除列表中的路径不出现在扫描结果里")
    func excluded() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/keep/x")
        try home.file("Library/Caches/drop/x")
        let all = home.scanner().scan(rules: [rule(.userCaches)])
        let keep = try #require(all.first { $0.name == "keep" })
        let items = home.scanner().scan(rules: [rule(.userCaches)], excluded: [keep.path])
        #expect(items.map(\.name) == ["drop"])
    }
}

@Suite("直接删除与清理历史")
struct CleanupHistoryTests {
    @Test("开启直接删除时：安全级直接删除，需确认级仍移到废纸篓")
    func directDelete() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x")
        try home.file("go/pkg/mod/x")
        let items = home.scanner().scan(rules: [rule(.userCaches), rule(.goModules)])
        let remover = RecordingRemover()
        let report = CleanupExecutor(home: home.url, remover: remover)
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items), deleteSafeDirectly: true)
        let byName = Dictionary(uniqueKeysWithValues: report.outcomes.map { ($0.item.ruleID, $0.result) })
        #expect(byName[.userCaches] == .deleted)
        #expect(byName[.goModules] == .trashed)
        #expect(report.removedCount == 2)
        #expect(report.deletedBytes > 0 && report.trashedBytes > 0)
        #expect(report.removedBytes == report.deletedBytes + report.trashedBytes)
        #expect(remover.deletedPaths.count == 1)
    }

    @Test("默认全部移到废纸篓")
    func defaultTrash() throws {
        let home = try FakeHome()
        defer { home.remove() }
        try home.file("Library/Caches/a/x")
        let items = home.scanner().scan(rules: [rule(.userCaches)])
        let report = CleanupExecutor(home: home.url, remover: RecordingRemover())
            .execute(CleanupPlan(selecting: Set(items.map(\.id)), from: items))
        #expect(report.outcomes.first?.result == .trashed)
        #expect(report.deletedBytes == 0)
    }

    @Test("历史记录：由报告生成条目，按时间倒序，超过上限丢弃最旧的")
    func history() {
        let item = CleanupItem(
            ruleID: .userCaches, category: .appCaches, safety: .safe, name: "a", path: "/x/a", rootPath: "/x",
            identity: FileIdentity(device: 1, inode: 1), size: 1_000, lastModified: nil, inUseBy: nil
        )
        let report = CleanupReport(outcomes: [
            CleanupOutcome(item: item, result: .trashed),
            CleanupOutcome(item: item, result: .skipped(.missing)),
        ])
        let entry = CleanupHistoryEntry(report: report, date: Date(timeIntervalSince1970: 10))
        #expect(entry.kind == .disk)
        #expect(entry.itemCount == 1)
        #expect(entry.freedBytes == 1_000)
        #expect(entry.problemCount == 1)

        var history = CleanupHistory()
        for index in 0..<5 {
            history = history.appending(
                CleanupHistoryEntry(quitApps: ["A\(index)"], freedBytes: 10, date: Date(timeIntervalSince1970: Double(index))),
                limit: 3
            )
        }
        #expect(history.entries.map(\.date.timeIntervalSince1970) == [4, 3, 2])
        #expect(history.totalFreedBytes == 30)
    }

    @Test("历史文件：保存后读回一致；文件损坏时返回空历史")
    func store() throws {
        let home = try FakeHome()
        defer { home.remove() }
        let store = CleanupHistoryStore(url: home.url.appendingPathComponent("sub/history.json"))
        #expect(store.load().entries.isEmpty)
        let history = CleanupHistory().appending(
            CleanupHistoryEntry(quitApps: ["Foo"], freedBytes: 5, date: Date(timeIntervalSince1970: 100)), limit: 10
        )
        try store.save(history)
        #expect(store.load() == history)
        try Data("not json".utf8).write(to: store.url)
        #expect(store.load().entries.isEmpty)
    }
}
