import SJStatsCore
import AppKit
import SwiftUI

/// 独立的“网络监控”窗口。关闭时释放内容，并停止逐秒采样。
@MainActor
final class NetworkMonitorWindow: NSObject, NSWindowDelegate {
    static let shared = NetworkMonitorWindow()
    static let detailReason = "window"

    private var window: NSWindow?
    private weak var store: MonitorStore?

    func show(store: MonitorStore) {
        self.store = store
        store.setNetworkDetail(Self.detailReason, visible: true)
        store.setLANMonitoring(true)
        let window = self.window ?? makeWindow(store: store)
        self.window = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(store: MonitorStore) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("网络监控")
        observeLanguage(store: store)
        window.contentViewController = NSHostingController(rootView: NetworkMonitorView(store: store))
        window.contentMinSize = NSSize(width: 900, height: 540)
        window.setContentSize(NSSize(width: 1080, height: 680))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("SJStatsNetworkMonitor")
        return window
    }

    /// 切换语言时更新窗口标题（内容由视图自身按语言重建）。
    private func observeLanguage(store: MonitorStore) {
        withObservationTracking {
            _ = store.settings.preferences.language
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let window = self.window else { return }
                window.title = L("网络监控")
                self.observeLanguage(store: store)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        store?.setNetworkDetail(Self.detailReason, visible: false)
        store?.setLANMonitoring(false)
        window?.contentViewController = nil
        window = nil
    }
}
