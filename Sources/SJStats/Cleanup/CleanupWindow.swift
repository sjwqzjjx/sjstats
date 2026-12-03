import AppKit
import SJStatsCore
import SwiftUI

enum CleanupPage: String, CaseIterable, Identifiable {
    case memory, disk, largeFiles, uninstall, advanced, history

    /// 侧边栏显示的页面：“高级”页只在设置中开启后出现。
    static func visible(showAdvanced: Bool) -> [CleanupPage] {
        allCases.filter { $0 != .advanced || showAdvanced }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .memory: L("内存")
        case .disk: L("磁盘")
        case .largeFiles: L("大文件")
        case .uninstall: L("卸载")
        case .advanced: L("高级")
        case .history: L("历史")
        }
    }

    var glyph: Glyph {
        switch self {
        case .memory: .memory
        case .disk: .disk
        case .largeFiles: .search
        case .uninstall: .application
        case .advanced: .system
        case .history: .uptime
        }
    }
}

/// 清理窗口的状态：当前页与各页模型。由窗口持有，切换语言重建视图时不会丢失。
@MainActor
@Observable
final class CleanupSession {
    var page: CleanupPage?
    let memory: MemoryCleanupModel
    let disk: DiskCleanupModel
    let largeFiles: LargeFileModel
    let uninstall: UninstallModel
    let advanced: AdvancedCleanupModel
    let history: CleanupHistoryModel

    init(store: MonitorStore, page: CleanupPage) {
        self.page = page
        let history = CleanupHistoryModel()
        self.history = history
        memory = MemoryCleanupModel(store: store, history: history)
        disk = DiskCleanupModel(settings: store.settings, history: history)
        largeFiles = LargeFileModel(settings: store.settings, history: history)
        uninstall = UninstallModel(history: history)
        advanced = AdvancedCleanupModel(store: store)
    }

    func cancel() {
        disk.cancel()
        largeFiles.cancel()
        uninstall.cancel()
    }
}

/// 清理窗口：侧边栏 + 页面。
struct CleanupView: View {
    let store: MonitorStore
    @Bindable var session: CleanupSession

    var body: some View {
        // 读取语言使视图在切换语言时整体重建；状态保存在窗口持有的会话里，不会丢失。
        splitView.id(store.settings.resolvedLanguage)
    }

    private var showAdvanced: Bool { store.settings.preferences.cleanup.showAdvancedActions }

    private var splitView: some View {
        NavigationSplitView {
            List(CleanupPage.visible(showAdvanced: showAdvanced), selection: $session.page) { item in
                GlyphLabel(title: item.title, glyph: item.glyph, size: 16).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 210)
        } detail: {
            switch session.page ?? .memory {
            case .memory: MemoryCleanupView(model: session.memory)
            case .disk: DiskCleanupView(model: session.disk)
            case .largeFiles: LargeFileView(model: session.largeFiles)
            case .uninstall: UninstallView(model: session.uninstall)
            // 关闭“显示高级操作”后停留在此页时回到内存页。
            case .advanced:
                if showAdvanced { AdvancedCleanupView(model: session.advanced) } else { MemoryCleanupView(model: session.memory) }
            case .history: CleanupHistoryView(model: session.history)
            }
        }
    }
}

/// 独立的“清理”窗口。关闭时中止扫描并释放内容。
@MainActor
final class CleanupWindow: NSObject, NSWindowDelegate {
    static let shared = CleanupWindow()

    private var window: NSWindow?
    private var session: CleanupSession?

    func show(store: MonitorStore, page: CleanupPage) {
        let session = self.session ?? CleanupSession(store: store, page: page)
        session.page = page
        self.session = session
        let window = self.window ?? makeWindow(store: store, session: session)
        self.window = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(store: MonitorStore, session: CleanupSession) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("清理")
        observeLanguage(store: store)
        window.contentViewController = NSHostingController(rootView: CleanupView(store: store, session: session))
        window.contentMinSize = NSSize(width: 720, height: 480)
        window.setContentSize(NSSize(width: 860, height: 620))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("SJStatsCleanup")
        return window
    }

    private func observeLanguage(store: MonitorStore) {
        withObservationTracking {
            _ = store.settings.preferences.language
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let window = self.window else { return }
                window.title = L("清理")
                self.observeLanguage(store: store)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        session?.cancel()
        session = nil
        window?.contentViewController = nil
        window = nil
    }
}
