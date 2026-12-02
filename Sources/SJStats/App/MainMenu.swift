import AppKit
import SJStatsCore

/// 主菜单。菜单栏应用不显示主菜单，但窗口激活时仍由它分发快捷键：
/// ⌘W 关闭窗口、⌘M 最小化，以及搜索框等处的编辑快捷键。
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(submenu(title: "SJStats", items: [
            item(L("退出 SJStats"), #selector(NSApplication.terminate(_:)), "q"),
        ]))
        menu.addItem(submenu(title: L("编辑"), items: [
            item(L("撤销"), Selector(("undo:")), "z"),
            item(L("重做"), Selector(("redo:")), "Z"),
            .separator(),
            item(L("剪切"), #selector(NSText.cut(_:)), "x"),
            item(L("拷贝"), #selector(NSText.copy(_:)), "c"),
            item(L("粘贴"), #selector(NSText.paste(_:)), "v"),
            item(L("全选"), #selector(NSText.selectAll(_:)), "a"),
        ]))
        menu.addItem(submenu(title: L("窗口"), items: [
            item(L("关闭窗口"), #selector(NSWindow.performClose(_:)), "w"),
            item(L("最小化"), #selector(NSWindow.performMiniaturize(_:)), "m"),
        ]))
        return menu
    }

    private static func submenu(title: String, items: [NSMenuItem]) -> NSMenuItem {
        let container = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        items.forEach(submenu.addItem)
        container.submenu = submenu
        return container
    }

    /// target 为 nil：沿响应链发送给当前关键窗口或其中的输入框。
    private static func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }
}
