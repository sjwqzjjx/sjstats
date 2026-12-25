import AppKit
import SJStatsCore
import SwiftUI

/// 调试用：设置环境变量 SJSTATS_EXPORT_DIR 后，把菜单栏胶囊与面板渲染为 PNG 并退出。
@MainActor
enum SnapshotExporter {
    static let environmentKey = "SJSTATS_EXPORT_DIR"

    static var exportDirectory: URL? {
        ProcessInfo.processInfo.environment[environmentKey].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func export(store: MonitorStore, to directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let demoBattery = store.batteryOverride.map {
                BatteryReading(level: $0.level, isCharging: $0.isCharging, isOnAC: $0.isOnAC, minutesRemaining: nil)
            }
            let content = StatusBarContent(
                snapshot: store.snapshot, items: MenuBarItem.allCases, battery: demoBattery.map { .some($0) },
                location: store.publicAddress?.visible
            )
            if let image = StatusBarRenderer.image(for: content, scale: 2) {
                try write(Image(nsImage: image).foregroundStyle(.black).padding(6).background(Color.white),
                          appearance: .aqua, to: directory.appendingPathComponent("statusbar.png"))
            }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                for tab in PopoverTab.visible(hasBattery: store.hasBattery) {
                    try write(PopoverRootView(store: store, initialTab: tab).background(.background),
                              appearance: appearance,
                              to: directory.appendingPathComponent("\(tab.rawValue)-\(name).png"))
                }
            }
            let usage = store.snapshot.network
            try (networkReport(store.networkActivity)
                + "\ninterface \(Int(usage?.downloadPerSecond ?? 0))/\(Int(usage?.uploadPerSecond ?? 0))"
                + " session \(usage?.sessionDownloaded ?? 0)/\(usage?.sessionUploaded ?? 0)")
                .write(to: directory.appendingPathComponent("network.txt"), atomically: true, encoding: .utf8)
        } catch {
            FileHandle.standardError.write(Data("导出失败：\(error)\n".utf8))
        }
    }

    /// 列表与表格（NSTableView）只有在真实窗口中才会绘制，因此临时显示窗口再截取其内容。
    static func exportWindows(store: MonitorStore, to directory: URL) async {
        for page in NetworkPage.allCases {
            await capture(
                NetworkMonitorView(store: store, initialPage: page), size: NSSize(width: 1080, height: 680),
                to: directory.appendingPathComponent("window-\(page.rawValue).png")
            )
        }
        await capture(
            SettingsView(store: store), size: NSSize(width: 560, height: 1500),
            to: directory.appendingPathComponent("settings.png")
        )
        await exportCleanup(store: store, to: directory)
    }

    /// 清理窗口：只扫描不执行。扫描较慢，等它结束再截图（最多 60 秒）。
    /// 离屏截取时窗口背景不绘制，深色模式下文字会“消失”，因此用浅色外观截取。
    private static func exportCleanup(store: MonitorStore, to directory: URL) async {
        let session = CleanupSession(store: store, page: .memory)
        session.disk.scan()
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        await capture(
            CleanupView(store: store, session: session), size: NSSize(width: 860, height: 620),
            to: directory.appendingPathComponent("window-cleanup-memory.png")
        )
        for _ in 0..<120 where session.disk.isBusy {
            try? await Task.sleep(for: .milliseconds(500))
        }
        session.page = .disk
        await capture(
            CleanupView(store: store, session: session), size: NSSize(width: 860, height: 620),
            to: directory.appendingPathComponent("window-cleanup-disk.png")
        )
        // 大文件页只截初始状态：查找会遍历“文稿”等文件夹并触发授权提示。
        session.page = .largeFiles
        await capture(
            CleanupView(store: store, session: session), size: NSSize(width: 860, height: 620),
            to: directory.appendingPathComponent("window-cleanup-large-files.png")
        )
        await exportUninstall(store: store, session: session, to: directory)
        // 高级页默认隐藏；直接渲染页面本身，不改动用户的偏好设置。只读取快照列表，不执行任何管理员命令。
        session.advanced.loadSnapshots()
        for _ in 0..<20 where session.advanced.isSnapshotBusy {
            try? await Task.sleep(for: .milliseconds(250))
        }
        await capture(
            AdvancedCleanupView(model: session.advanced), size: NSSize(width: 690, height: 620),
            to: directory.appendingPathComponent("window-cleanup-advanced.png")
        )
        session.page = .history
        await capture(
            CleanupView(store: store, session: session), size: NSSize(width: 860, height: 620),
            to: directory.appendingPathComponent("window-cleanup-history.png")
        )
        NSApplication.shared.appearance = nil
        let lines = session.disk.items.map { "\($0.category.rawValue)\t\($0.size)\t\($0.isRecommended)\t\($0.path)" }
        try? lines.joined(separator: "\n")
            .write(to: directory.appendingPathComponent("cleanup.txt"), atomically: true, encoding: .utf8)
    }

    /// 卸载页：列出应用并选中一个查看残留，不执行卸载。默认选第一个应用，
    /// 可用 SJSTATS_EXPORT_UNINSTALL_APP 指定 bundle id。残留清单写入 uninstall.txt。
    private static func exportUninstall(store: MonitorStore, session: CleanupSession, to directory: URL) async {
        let model = session.uninstall
        model.reload()
        for _ in 0..<60 where model.isBusy {
            try? await Task.sleep(for: .milliseconds(250))
        }
        let wanted = ProcessInfo.processInfo.environment["SJSTATS_EXPORT_UNINSTALL_APP"]
        if let app = model.apps.first(where: { $0.bundleID == wanted }) ?? model.apps.first {
            model.select(app)
            for _ in 0..<120 where model.isBusy {
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        // 等大小统计跑一会儿，列表里的大小不至于全是省略号。
        try? await Task.sleep(for: .seconds(3))
        session.page = .uninstall
        await capture(
            CleanupView(store: store, session: session), size: NSSize(width: 860, height: 620),
            to: directory.appendingPathComponent("window-cleanup-uninstall.png")
        )
        var lines = model.apps.map { "app\t\($0.bundleID)\t\($0.teamID ?? "-")\t\($0.appGroups.joined(separator: ","))\t\($0.path)" }
        lines += model.leftovers.map { "leftover\t\($0.kind.rawValue)\t\($0.item.safety == .safe)\t\($0.item.size)\t\($0.item.path)" }
        try? lines.joined(separator: "\n")
            .write(to: directory.appendingPathComponent("uninstall.txt"), atomically: true, encoding: .utf8)
    }

    /// 截取真实弹出的面板（含系统外框），用于检查背景、圆角与箭头。
    static func exportRealPopover(store: MonitorStore, to directory: URL) async {
        guard let screen = NSScreen.main else { return }
        let cases = [("light", NSAppearance.Name.aqua, PopoverTab.overview), ("dark", .darkAqua, .overview),
                     ("network-light", .aqua, .network), ("network-dark", .darkAqua, .network),
                     ("processes-light", .aqua, .processes), ("processes-dark", .darkAqua, .processes)]
        for (name, appearance, tab) in cases {
            NSApplication.shared.appearance = NSAppearance(named: appearance)
            let anchor = NSWindow(
                contentRect: NSRect(x: screen.visibleFrame.maxX - 420, y: screen.visibleFrame.maxY - 4, width: 40, height: 4),
                styleMask: [.borderless], backing: .buffered, defer: false
            )
            anchor.isReleasedWhenClosed = false
            anchor.orderFrontRegardless()
            let popover = NSPopover()
            StatusBarController.hideAnchor(of: popover)
            let controller = NSHostingController(rootView: PopoverRootView(store: store, initialTab: tab))
            controller.sizingOptions = .preferredContentSize
            popover.contentViewController = controller
            popover.appearance = NSApplication.shared.appearance
            if let view = anchor.contentView {
                popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            }
            try? await Task.sleep(for: .seconds(1.5))
            if let frame = popover.contentViewController?.view.window?.contentView?.superview,
               let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?
                    .write(to: directory.appendingPathComponent("popover-real-\(name).png"))
            }
            popover.close()
            anchor.close()
        }
        NSApplication.shared.appearance = nil
    }

    private static func capture(_ view: some View, size: NSSize, to url: URL) async {
        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(1.5))
        if let content = window.contentView,
           let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        window.close()
    }

    /// 套接字明细（gencnt 十六进制、收发字节），用于与 `netstat -anv` 逐条核对。
    static func networkReport(_ snapshot: NetworkActivitySnapshot) -> String {
        var lines = ["connections \(snapshot.connections.count) listeners \(snapshot.listeners.count) apps \(snapshot.apps.count)"]
        let duplicates = Dictionary(grouping: snapshot.connections, by: \.id).filter { $0.value.count > 1 }
        lines.append("duplicate ids \(duplicates.count)")
        let routes = Dictionary(grouping: snapshot.connections, by: { "\($0.route)" }).mapValues(\.count)
        lines.append("routes " + routes.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " "))
        for (id, items) in duplicates.prefix(10) {
            let detail = items.map { "\($0.record.processName):\($0.record.pid) \($0.record.local.display) rx \($0.record.rxBytes)" }
            lines.append("dup \(String(id, radix: 16)) " + detail.joined(separator: " | "))
        }
        for app in snapshot.apps.prefix(10) {
            lines.append("app \(app.identity.name) pids \(app.pids.count) conns \(app.connections) rate \(Int(app.current.download))/\(Int(app.current.upload)) session \(app.session.received)/\(app.session.sent)\(app.relaysTunnel ? " proxy" : "")\(app.usesTunnel ? " via-tunnel" : "")")
        }
        for item in snapshot.connections.prefix(400) {
            let record = item.record
            lines.append("sock \(String(record.id, radix: 16)) \(record.transport.rawValue) \(record.local.display) \(record.remote?.display ?? "-") \(record.state ?? "-") \(record.rxBytes) \(record.txBytes) \(record.processName):\(record.pid)")
        }
        return lines.joined(separator: "\n")
    }

    private static func write(_ view: some View, appearance: NSAppearance.Name, to url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: appearance)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}
