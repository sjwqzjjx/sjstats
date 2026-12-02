import Testing
@testable import SJStatsCore

@Suite("进程归组与分类")
struct ProcessGrouperTests {
    private let me: UInt32 = 501

    private func raw(
        _ pid: Int32, path: String?, uid: UInt32 = 501, responsible: Int32? = nil,
        name: String? = nil, memory: UInt64? = 100
    ) -> RawProcess {
        RawProcess(
            key: ProcessKey(pid: pid, startTime: UInt64(pid)),
            uid: uid,
            name: name ?? path.map { String($0.split(separator: "/").last ?? "") } ?? "p\(pid)",
            path: path,
            responsiblePid: responsible ?? pid,
            cpuTime: nil,
            memory: memory
        )
    }

    private func group(
        _ raws: [RawProcess], cpu: [Int32: Double] = [:], apps: [RunningAppInfo] = []
    ) -> [ProcessGroup] {
        let cpuByKey = Dictionary(uniqueKeysWithValues: raws.compactMap { r in cpu[r.key.pid].map { (r.key, $0) } })
        return ProcessGrouper.group(raws, cpu: cpuByKey, runningApps: apps, currentUID: me)
    }

    @Test("同一 .app 内的进程合并为一组，名称取运行中应用的本地化名")
    func groupsByBundle() throws {
        let groups = group(
            [
                raw(10, path: "/Applications/WeChat.app/Contents/MacOS/WeChat"),
                raw(11, path: "/Applications/WeChat.app/Contents/MacOS/WeChatAppEx.app/Contents/MacOS/WeChatAppEx Helper"),
            ],
            cpu: [10: 0.1, 11: 0.2],
            apps: [RunningAppInfo(pid: 10, name: "微信", bundlePath: "/Applications/WeChat.app")]
        )
        let wechat = try #require(groups.first)
        #expect(groups.count == 1)
        #expect(wechat.name == "微信")
        #expect(wechat.category == .app)
        #expect(wechat.appPid == 10)
        #expect(wechat.processes.map(\.pid) == [11, 10], "组内按 CPU 降序")
        #expect(abs((wechat.cpu ?? 0) - 0.3) < 1e-9)
        #expect(wechat.memory == 200)
        #expect(wechat.canTerminate)
    }

    @Test("系统 bundle 内的 XPC 服务按责任进程归入应用")
    func responsibleGrouping() {
        let webContent = "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
        let groups = group(
            [raw(20, path: "/Applications/Safari.app/Contents/MacOS/Safari"), raw(21, path: webContent, responsible: 20)],
            apps: [RunningAppInfo(pid: 20, name: "Safari", bundlePath: "/Applications/Safari.app")]
        )
        #expect(groups.count == 1)
        #expect(groups.first?.processes.count == 2)
    }

    @Test("命令行进程不按责任进程并入终端应用")
    func cliStaysStandalone() {
        let groups = group(
            [raw(30, path: "/Applications/Terminal.app/Contents/MacOS/Terminal"), raw(31, path: "/opt/homebrew/bin/python3", responsible: 30)],
            apps: [RunningAppInfo(pid: 30, name: "终端", bundlePath: "/Applications/Terminal.app")]
        )
        let python = groups.first { $0.name == "python3" }
        #expect(groups.count == 2)
        #expect(python?.category == .commandLine)
        #expect(python?.bundlePath == nil)
    }

    @Test("其他用户、系统路径或无路径的进程归为系统", arguments: [
        ("/usr/libexec/trustd", UInt32(501)),
        ("/System/Library/CoreServices/WindowServer", UInt32(88)),
        ("/opt/homebrew/bin/postgres", UInt32(0)),
    ])
    func systemCategory(path: String, uid: UInt32) {
        let groups = group([raw(40, path: path, uid: uid)])
        #expect(groups.first?.category == .system)
    }

    @Test("未在运行列表中的用户 bundle 仍视为应用；系统目录下的 bundle 不算")
    func bundleOutsideRunningList() {
        let groups = group([
            raw(50, path: "/Applications/Zest.app/Contents/MacOS/Zest"),
            raw(51, path: "/System/Library/CoreServices/Spotlight.app/Contents/MacOS/Spotlight"),
        ])
        #expect(groups.first { $0.processes.first?.pid == 50 }?.category == .app)
        #expect(groups.first { $0.processes.first?.pid == 50 }?.name == "Zest")
        #expect(groups.first { $0.processes.first?.pid == 51 }?.category == .system)
    }

    @Test("组内含其他用户进程时不可结束；CPU 与内存全部未知时为 nil")
    func terminationAndUnknownValues() throws {
        let groups = group([
            raw(60, path: "/Applications/Docker.app/Contents/MacOS/Docker"),
            raw(61, path: "/Applications/Docker.app/Contents/Library/vmnetd", uid: 0, memory: nil),
            raw(62, path: "/usr/sbin/syslogd", uid: 0, memory: nil),
        ])
        let docker = try #require(groups.first { $0.category == .app })
        #expect(!docker.canTerminate)
        #expect(docker.memory == 100)
        let syslog = try #require(groups.first { $0.name == "syslogd" })
        #expect(syslog.cpu == nil)
        #expect(syslog.memory == nil)
    }

    @Test("不属于任何应用的 bundle 服务归为系统，而非命令行")
    func standaloneBundledServiceIsSystem() {
        let path = "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/XPCServices/Sim.xpc/Contents/MacOS/Sim"
        #expect(group([raw(80, path: path)]).first?.category == .system)
    }

    @Test("运行中应用的真实路径与 NSWorkspace 路径不同时（如 Cryptex 中的 Safari）按 pid 识别")
    func runningAppAliasByPid() throws {
        let real = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        let groups = group(
            [
                raw(90, path: real + "/Contents/MacOS/Safari"),
                raw(91, path: real + "/Contents/XPCServices/Helper.xpc/Contents/MacOS/Helper"),
            ],
            apps: [RunningAppInfo(pid: 90, name: "Safari 浏览器", bundlePath: "/Applications/Safari.app")]
        )
        let safari = try #require(groups.first)
        #expect(groups.count == 1)
        #expect(safari.name == "Safari 浏览器")
        #expect(safari.category == .app)
        #expect(safari.bundlePath == "/Applications/Safari.app")
        #expect(safari.processes.count == 2)
    }

    @Test("应用内置的非运行 bundle 优先按责任进程归入运行中的应用")
    func embeddedBundlePrefersResponsibleApp() {
        let embedded = "/Users/me/Library/Application Support/Claude/claude-code/1.0/claude.app/Contents/MacOS/claude"
        let groups = group(
            [raw(100, path: "/Applications/Claude.app/Contents/MacOS/Claude"), raw(101, path: embedded, responsible: 100)],
            apps: [RunningAppInfo(pid: 100, name: "Claude", bundlePath: "/Applications/Claude.app")]
        )
        #expect(groups.count == 1)
        #expect(groups.first?.processes.count == 2)
    }

    @Test("快照按类别计数")
    func counts() {
        let groups = group([
            raw(70, path: "/Applications/A.app/Contents/MacOS/A"),
            raw(71, path: "/opt/homebrew/bin/node"),
            raw(72, path: "/usr/sbin/cfprefsd", uid: 0),
            raw(73, path: nil, uid: 0),
        ])
        let snapshot = ProcessSnapshot(timestamp: .distantPast, groups: groups)
        #expect(snapshot.count(of: .app) == 1)
        #expect(snapshot.count(of: .commandLine) == 1)
        #expect(snapshot.count(of: .system) == 2)
        #expect(snapshot.count(of: nil) == 4)
    }
}
