import AppKit
import Observation
import SJStatsCore
import SwiftUI

/// 菜单栏条目：SwiftUI 渲染成模板图片交给按钮，AppKit 负责点击与弹出面板。
///
/// 不直接在按钮里嵌 NSHostingView：系统会在每块显示器上为状态栏条目做“副本”，
/// 每次刷新都要对 SwiftUI 视图重新布局并截图，开销明显高于设置一张图片。
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: MonitorStore
    private var renderedContent: StatusBarContent?
    private var renderedLanguage: ResolvedLanguage?
    /// 离屏视图只用于绘制位图，不进入视图层级。
    private let renderView = NSHostingView(rootView: StatusBarView(content: .placeholder))

    init(store: MonitorStore) {
        self.store = store
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        Self.hideAnchor(of: popover)
        configureButton()
        render()
        // 每次采样后直接刷新，不依赖观察链；设置变化另行观察。
        store.onSnapshotUpdate = { [weak self] in self?.render() }
        observePreferences()
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel("SJStats")
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func observePreferences() {
        withObservationTracking {
            _ = store.settings.preferences.menuBarItems
            _ = store.settings.preferences.language
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.render()
                self?.observePreferences()
            }
        }
    }

    /// 只有显示的文字变化时才重新渲染。
    private func render() {
        let content = StatusBarContent(snapshot: store.snapshot, items: store.settings.preferences.menuBarItems)
        let language = store.settings.resolvedLanguage
        guard content != renderedContent || language != renderedLanguage, let button = statusItem.button else { return }
        renderedLanguage = language
        renderedContent = content

        guard let image = makeImage(content) else { return }
        button.image = image
        button.toolTip = content.accessibilityText
        button.setAccessibilityValue(content.accessibilityText)
    }

    /// 用 CPU 位图绘制。ImageRenderer 会初始化 GPU 渲染环境，常驻约 170 MB 显存。
    private func makeImage(_ content: StatusBarContent) -> NSImage? {
        renderView.rootView = StatusBarView(content: content)
        let size = renderView.fittingSize
        guard size.width > 0, size.height > 0 else { return nil }
        renderView.frame = NSRect(origin: .zero, size: size)
        renderView.layoutSubtreeIfNeeded()
        guard let bitmap = renderView.bitmapImageRepForCachingDisplay(in: renderView.bounds) else { return nil }
        renderView.cacheDisplay(in: renderView.bounds, to: bitmap)
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        image.isTemplate = true
        return image
    }

    /// 隐藏面板箭头：箭头属于系统的半透明材质，无法与不透明背景同色。
    /// 使用私有属性，先确认存在再设置，不存在时保持默认外观。
    static func hideAnchor(of popover: NSPopover) {
        let key = "shouldHideAnchor"
        guard popover.responds(to: NSSelectorFromString("setShouldHideAnchor:")) else { return }
        popover.setValue(true, forKey: key)
    }

    /// 每次打开时新建内容，关闭时释放，避免隐藏的面板仍随采样刷新、占用 CPU 与显存。
    private func makeContent() -> NSViewController {
        let controller = NSHostingController(rootView: PopoverRootView(store: store))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    func popoverDidClose(_ notification: Notification) {
        statusItem.button?.highlight(false)
        store.setProcessSampling(false)
        store.setNetworkDetail("popover", visible: false)
        store.setOverviewMonitoring(false)
        popover.contentViewController = nil
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        store.setProcessSampling(true)
        store.setNetworkDetail("popover", visible: true)
        store.setOverviewMonitoring(true)
        popover.appearance = NSApplication.shared.appearance
        popover.contentViewController = makeContent()
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        // 面板打开期间保持按钮高亮（系统的半透明背景），关闭时取消。
        sender.highlight(true)
        popover.contentViewController?.view.window?.makeKey()
    }
}
