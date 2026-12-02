import SJStatsCore
import AppKit
import SwiftUI

/// 设置窗口。关闭时释放内容。
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    static let shared = SettingsWindow()

    private var window: NSWindow?

    func show(store: MonitorStore) {
        store.settings.refreshLaunchAtLoginStatus()
        let window = self.window ?? makeWindow(store: store)
        self.window = window
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow(store: MonitorStore) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("SJStats 设置")
        observeLanguage(store: store)
        window.contentViewController = NSHostingController(rootView: SettingsView(store: store))
        window.contentMinSize = NSSize(width: 520, height: 480)
        window.setContentSize(NSSize(width: 560, height: 680))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("SJStatsSettings")
        return window
    }

    /// 切换语言时更新窗口标题（内容由视图自身按语言重建）。
    private func observeLanguage(store: MonitorStore) {
        withObservationTracking {
            _ = store.settings.preferences.language
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let window = self.window else { return }
                window.title = L("SJStats 设置")
                self.observeLanguage(store: store)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
    }
}
