import AppKit

/// 应用与可执行文件图标缓存（按路径）。
@MainActor
final class IconCache {
    static let shared = IconCache()

    private var icons: [String: NSImage] = [:]

    /// 运行中的应用优先用其自带图标（系统应用的文件图标有时只是占位图）。
    func icon(for path: String, appPid: Int32? = nil) -> NSImage {
        if let cached = icons[path] { return cached }
        let running = appPid.flatMap { NSRunningApplication(processIdentifier: $0)?.icon }
        let icon = running ?? NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        icons[path] = icon
        return icon
    }
}
