import Foundation
import os
import Testing
@testable import SJStatsCore

/// 临时目录：模拟“应用程序”文件夹与用户主目录。
private struct Sandbox {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sjstats-uninstall-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    var applications: URL { url.appendingPathComponent("Applications") }
    var home: URL { url.appendingPathComponent("home") }
    var realHome: String { FileStat.realPath(home.path) ?? home.path }

    /// 在指定目录下做一个最小的 .app：只有 Info.plist 与一个可执行文件。
    @discardableResult
    func app(
        _ name: String, bundleID: String?, in folder: URL? = nil, version: String = "1.0",
        executable: String? = nil, bytes: Int = 1000
    ) throws -> URL {
        let app = (folder ?? applications).appendingPathComponent("\(name).app")
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleName": name, "CFBundleShortVersionString": version]
        if let bundleID { info["CFBundleIdentifier"] = bundleID }
        let exe = executable ?? name
        info["CFBundleExecutable"] = exe
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        try Data(repeating: 7, count: bytes).write(to: contents.appendingPathComponent("MacOS/\(exe)"))
        return app
    }

    @discardableResult
    func homeFile(_ path: String, bytes: Int = 10) throws -> URL {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: file)
        return file
    }

    func homeDir(_ path: String) throws {
        try FileManager.default.createDirectory(at: home.appendingPathComponent(path), withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

private final class RemoverRecorder: FileRemover, Sendable {
    private let trashed = OSAllocatedUnfairLock(initialState: [String]())
    var trashedPaths: [String] { trashed.withLock { $0 } }

    func moveToTrash(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        trashed.withLock { $0.append(url.path) }
    }

    func delete(_ url: URL) throws {
        Issue.record("卸载不应直接删除：\(url.path)")
    }
}

@Suite("已安装应用扫描")
struct InstalledAppScannerTests {
    @Test("列出第三方应用，跳过 Apple 应用、自身与没有 bundle id 的包")
    func listsThirdPartyApps() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.app("Foo", bundleID: "com.example.foo", version: "2.1")
        try box.app("Safari", bundleID: "com.apple.Safari")
        try box.app("Windows Paint", bundleID: "com.parallels.winapp.abc123")
        try box.app("SJStats", bundleID: "com.sjstats.app")
        try box.app("Broken", bundleID: nil)

        let apps = InstalledAppScanner(roots: [box.applications], excludedBundleIDs: ["com.sjstats.app"]).scan()

        #expect(apps.map(\.bundleID) == ["com.example.foo"])
        let foo = try #require(apps.first)
        #expect(foo.name == "Foo")
        #expect(foo.version == "2.1")
        #expect(foo.path == FileStat.realPath(box.applications.appendingPathComponent("Foo.app").path))
    }

    @Test("进入应用程序下的普通文件夹一层，但不进入 .app 内部")
    func descendsIntoVendorFolders() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let vendor = box.applications.appendingPathComponent("Vendor Suite")
        try box.app("Tool", bundleID: "com.vendor.tool", in: vendor)
        let outer = try box.app("Outer", bundleID: "com.example.outer")
        try box.app("Inner", bundleID: "com.example.inner", in: outer.appendingPathComponent("Contents/Helpers"))

        let ids = Set(InstalledAppScanner(roots: [box.applications], excludedBundleIDs: []).scan().map(\.bundleID))

        #expect(ids == ["com.vendor.tool", "com.example.outer"])
    }

    @Test("按名称排序（不区分大小写）")
    func sortedByName() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.app("zeta", bundleID: "com.example.zeta")
        try box.app("Alpha", bundleID: "com.example.alpha")
        let names = InstalledAppScanner(roots: [box.applications], excludedBundleIDs: []).scan().map(\.name)
        #expect(names == ["Alpha", "zeta"])
    }
}

@Suite("应用残留查找")
struct LeftoverFinderTests {
    private func app(_ box: Sandbox, groups: [String] = [], team: String? = "TEAM123456") throws -> InstalledApp {
        let url = try box.app("Foo Editor", bundleID: "com.example.foo", executable: "FooEditor")
        let real = try #require(FileStat.realPath(url.path))
        let base = try #require(InstalledAppScanner.read(real))
        return InstalledApp(
            name: base.name, bundleID: base.bundleID, version: base.version, path: base.path,
            identity: base.identity, executableName: base.executableName, teamID: team,
            appGroups: groups, isAppStore: false
        )
    }

    private func names(_ leftovers: [AppLeftover]) -> Set<String> {
        Set(leftovers.map { ($0.item.path as NSString).lastPathComponent })
    }

    @Test("按 bundle id 找到各类残留")
    func findsByBundleID() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let foo = try app(box)
        try box.homeFile("Library/Application Support/com.example.foo/data.db")
        try box.homeFile("Library/Caches/com.example.foo/cache.bin")
        try box.homeFile("Library/Preferences/com.example.foo.plist")
        try box.homeFile("Library/Preferences/ByHost/com.example.foo.0000-1111.plist")
        try box.homeFile("Library/Containers/com.example.foo/Data/x")
        try box.homeFile("Library/Containers/com.example.foo.ShareExtension/Data/x")
        try box.homeFile("Library/Saved Application State/com.example.foo.savedState/windows.plist")
        try box.homeFile("Library/HTTPStorages/com.example.foo/x")
        try box.homeFile("Library/WebKit/com.example.foo/x")
        try box.homeFile("Library/Cookies/com.example.foo.binarycookies")
        try box.homeFile("Library/Logs/com.example.foo/log.txt")
        try box.homeFile("Library/LaunchAgents/com.example.foo.updater.plist")
        try box.homeFile("Library/Logs/DiagnosticReports/FooEditor-2026-12-01-101010.ips")
        try box.homeFile("Library/Logs/DiagnosticReports/Other-2026-12-01-101010.ips")

        let found = LeftoverFinder(home: box.home).find(for: foo, otherApps: [])

        #expect(names(found) == [
            "com.example.foo", "com.example.foo.plist", "com.example.foo.0000-1111.plist",
            "com.example.foo.ShareExtension", "com.example.foo.savedState",
            "com.example.foo.binarycookies", "com.example.foo.updater.plist",
            "FooEditor-2026-12-01-101010.ips",
        ])
        #expect(found.count == 13)
        #expect(found.allSatisfy { $0.item.ruleID == .appLeftover })
        #expect(found.allSatisfy { $0.isSizeKnown == ($0.item.size > 0) })
        #expect(found.filter { !$0.isSizeKnown }.allSatisfy { $0.kind == .containers })
        #expect(found.allSatisfy { FileStat.isInside($0.item.path, root: box.realHome) })
        let agent = try #require(found.first { $0.kind == .launchAgents })
        #expect(agent.item.safety == .review)
    }

    @Test("按应用名称或可执行文件名匹配的残留标记为需确认")
    func nameMatchesNeedReview() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let foo = try app(box)
        try box.homeFile("Library/Application Support/Foo Editor/settings.json")
        try box.homeFile("Library/Caches/FooEditor/x")
        try box.homeFile("Library/Application Support/Foo/unrelated")

        let found = LeftoverFinder(home: box.home).find(for: foo, otherApps: [])

        #expect(names(found) == ["Foo Editor", "FooEditor"])
        #expect(found.allSatisfy { $0.item.safety == .review && !$0.item.isRecommended })
    }

    @Test("App Group 容器只在其他应用不共用时列出")
    func groupContainers() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let foo = try app(box, groups: ["TEAM123456.com.example.shared", "TEAM123456.com.example.foo"])
        let other = InstalledApp(
            name: "Bar", bundleID: "com.example.bar", version: nil, path: "/Applications/Bar.app",
            identity: FileIdentity(device: 0, inode: 0), executableName: "Bar", teamID: "TEAM123456",
            appGroups: ["TEAM123456.com.example.shared"], isAppStore: false
        )
        try box.homeFile("Library/Group Containers/TEAM123456.com.example.shared/x")
        try box.homeFile("Library/Group Containers/TEAM123456.com.example.foo/x")

        let found = LeftoverFinder(home: box.home).find(for: foo, otherApps: [other])

        #expect(names(found) == ["TEAM123456.com.example.foo"])
        #expect(found.first?.kind == .groupContainers)
        #expect(found.first?.item.safety == .safe)
    }

    @Test("不以本应用 Team ID 开头的 App Group（或没有 Team ID）需确认")
    func unverifiedGroupsNeedReview() throws {
        let box = try Sandbox()
        defer { box.remove() }
        try box.homeFile("Library/Group Containers/OTHERTEAM1.com.example.shared/x")
        try box.homeFile("Library/Group Containers/group.com.example.foo/x")
        let signed = try app(box, groups: ["OTHERTEAM1.com.example.shared", "group.com.example.foo"])
        let unsigned = try app(box, groups: ["group.com.example.foo"], team: nil)

        let first = LeftoverFinder(home: box.home).find(for: signed, otherApps: [])
        let second = LeftoverFinder(home: box.home).find(for: unsigned, otherApps: [])

        #expect(names(first) == ["OTHERTEAM1.com.example.shared", "group.com.example.foo"])
        #expect(first.allSatisfy { $0.item.safety == .review })
        #expect(second.count == 1 && second.allSatisfy { $0.item.safety == .review })
    }

    @Test("崩溃报告：按 bundle id 匹配为安全，按名称匹配需确认")
    func diagnosticReportsSafety() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let foo = try app(box)
        try box.homeFile("Library/Logs/DiagnosticReports/FooEditor-2026-12-01-101010.ips")
        try box.homeFile("Library/Logs/DiagnosticReports/com.example.foo_2026-12-01-101010.ips")

        let found = LeftoverFinder(home: box.home).find(for: foo, otherApps: [])

        let byName = try #require(found.first { $0.item.name.hasPrefix("FooEditor") })
        let byID = try #require(found.first { $0.item.name.hasPrefix("com.example.foo") })
        #expect(byName.item.safety == .review)
        #expect(byID.item.safety == .safe)
    }

    @Test("不碰属于其他已安装应用的项目")
    func skipsItemsOfOtherApps() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let foo = try app(box)
        let helper = InstalledApp(
            name: "Foo Helper", bundleID: "com.example.foo.helper", version: nil, path: "/Applications/Foo Helper.app",
            identity: FileIdentity(device: 0, inode: 0), executableName: "FooHelper", teamID: nil,
            appGroups: [], isAppStore: false
        )
        try box.homeFile("Library/Containers/com.example.foo.helper/x")
        try box.homeFile("Library/Preferences/com.example.foo.helper.plist")
        try box.homeFile("Library/Containers/com.example.foo/x")

        let found = LeftoverFinder(home: box.home).find(for: foo, otherApps: [helper])

        #expect(names(found) == ["com.example.foo"])
    }

    @Test("过短或通用的名称不参与匹配，符号链接不列出")
    func guardsAgainstGenericNames() throws {
        let box = try Sandbox()
        defer { box.remove() }
        let url = try box.app("Go", bundleID: "com.example.go", executable: "Helper")
        let real = try #require(FileStat.realPath(url.path))
        let go = try #require(InstalledAppScanner.read(real))
        try box.homeFile("Library/Application Support/Go/x")
        try box.homeFile("Library/Caches/Helper/x")
        try box.homeDir("Library/Caches/target")
        try FileManager.default.createSymbolicLink(
            atPath: box.home.appendingPathComponent("Library/Caches/com.example.go").path,
            withDestinationPath: box.home.appendingPathComponent("Library/Caches/target").path
        )

        #expect(LeftoverFinder(home: box.home).find(for: go, otherApps: []).isEmpty)
    }
}

@Suite("卸载执行")
struct AppUninstallerTests {
    private struct Fixture {
        let box: Sandbox
        let app: InstalledApp
        let leftovers: [AppLeftover]

        init() throws {
            box = try Sandbox()
            let url = try box.app("Foo", bundleID: "com.example.foo")
            let real = try #require(FileStat.realPath(url.path))
            app = try #require(InstalledAppScanner.read(real))
            try box.homeFile("Library/Caches/com.example.foo/x", bytes: 100)
            try box.homeFile("Library/Preferences/com.example.foo.plist", bytes: 10)
            leftovers = LeftoverFinder(home: box.home).find(for: app, otherApps: [])
        }

        func uninstaller(_ remover: RemoverRecorder, running: Bool = false) -> AppUninstaller {
            AppUninstaller(
                appRoots: [box.applications], home: box.home, remover: remover, isRunning: { _ in running }
            )
        }
    }

    @Test("先把应用移到废纸篓，再移走勾选的残留")
    func removesAppThenLeftovers() throws {
        let f = try Fixture()
        defer { f.box.remove() }
        let recorder = RemoverRecorder()
        let cache = try #require(f.leftovers.first { $0.kind == .caches })
        let plan = UninstallPlan(app: f.app, appSize: 5000, selecting: [cache.id], from: f.leftovers)

        let report = f.uninstaller(recorder).execute(plan)

        #expect(report.appResult == .trashed)
        #expect(report.leftovers.removedCount == 1)
        #expect(recorder.trashedPaths == [f.app.path, cache.item.path])
        #expect(report.removedBytes == 5000 + cache.item.size)
        #expect(FileManager.default.fileExists(atPath: f.box.home.appendingPathComponent("Library/Preferences/com.example.foo.plist").path))
    }

    @Test("应用仍在运行时不卸载，残留也不动")
    func refusesWhileRunning() throws {
        let f = try Fixture()
        defer { f.box.remove() }
        let recorder = RemoverRecorder()
        let plan = UninstallPlan(app: f.app, selecting: Set(f.leftovers.map(\.id)), from: f.leftovers)

        let report = f.uninstaller(recorder, running: true).execute(plan)

        #expect(report.appResult == .skipped(.running))
        #expect(report.leftovers.outcomes.allSatisfy { $0.result == .skipped(.appKept) })
        #expect(recorder.trashedPaths.isEmpty)
    }

    @Test("应用包被替换或 bundle id 改变时跳过")
    func refusesReplacedBundle() throws {
        let f = try Fixture()
        defer { f.box.remove() }
        try FileManager.default.removeItem(atPath: f.app.path)
        try f.box.app("Foo", bundleID: "com.example.other")
        let recorder = RemoverRecorder()

        let report = f.uninstaller(recorder).execute(UninstallPlan(app: f.app, selecting: [], from: f.leftovers))

        #expect(report.appResult == .skipped(.identityChanged))
        #expect(recorder.trashedPaths.isEmpty)
    }

    @Test("不在应用程序文件夹内的包、Apple 应用一律拒绝")
    func refusesOutsideRootsAndAppleApps() throws {
        let f = try Fixture()
        defer { f.box.remove() }
        let elsewhere = try f.box.app("Stray", bundleID: "com.example.stray", in: f.box.home)
        let strayPath = try #require(FileStat.realPath(elsewhere.path))
        let stray = try #require(InstalledAppScanner.read(strayPath))
        let appleURL = try f.box.app("Pages", bundleID: "com.apple.iWork.Pages")
        let applePath = try #require(FileStat.realPath(appleURL.path))
        let apple = try #require(InstalledAppScanner.read(applePath))
        let recorder = RemoverRecorder()
        let uninstaller = f.uninstaller(recorder)

        #expect(uninstaller.execute(UninstallPlan(app: stray, selecting: [], from: [])).appResult == .skipped(.outsideRoot))
        #expect(uninstaller.execute(UninstallPlan(app: apple, selecting: [], from: [])).appResult == .skipped(.outsideRoot))
        #expect(recorder.trashedPaths.isEmpty)
    }

    @Test("计划只接受属于该应用的残留")
    func planIgnoresForeignItems() throws {
        let f = try Fixture()
        defer { f.box.remove() }
        let plan = UninstallPlan(app: f.app, selecting: Set(["/etc/hosts"] + f.leftovers.map(\.id)), from: f.leftovers)
        #expect(plan.leftovers.items.count == f.leftovers.count)
    }
}
