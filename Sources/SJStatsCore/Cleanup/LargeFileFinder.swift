import Foundation

/// 在个人文件夹中查找大文件。只读，不跟随符号链接，不进入隐藏目录与软件包（如照片图库）。
/// 每个非隐藏的顶层文件夹（资源库、应用程序除外）各作为一个根目录，结果交给 `CleanupExecutor` 复核后移到废纸篓。
public struct LargeFileFinder: Sendable {
    public let home: URL

    /// 不查找的顶层文件夹：资源库由清理规则处理，应用程序里的文件不能单独删除。
    static let excludedTopLevel: Set<String> = ["Library", "Applications"]
    /// 不进入的依赖目录：文件数量巨大、拖慢查找，且其中的文件不应单独删除。
    static let skippedDirectoryNames: Set<String> = ["node_modules", "Pods", "site-packages", "DerivedData"]
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey,
    ]

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }

    /// 要查找的根目录：主目录下非隐藏、非符号链接的文件夹。
    func roots() -> [String] {
        guard let homePath = FileStat.realPath(home.path),
              let names = try? FileManager.default.contentsOfDirectory(atPath: homePath)
        else { return [] }
        return names.sorted().compactMap { name in
            guard !name.hasPrefix("."), !Self.excludedTopLevel.contains(name) else { return nil }
            let path = (homePath as NSString).appendingPathComponent(name)
            guard let info = FileStat.lstatInfo(path), info.isDirectory, !info.isSymlink else { return nil }
            return path
        }
    }

    /// 阻塞调用，应放在独立的 DispatchQueue 上运行。
    /// - Parameters:
    ///   - minimumSize: 占用空间不小于该值（字节）的文件才列出。
    ///   - limit: 最多返回多少个（按大小降序）。
    ///   - excluded: 不再显示的路径。
    ///   - progress: 当前正在查找的根目录名称。
    public func find(
        minimumSize: UInt64,
        limit: Int = 200,
        excluded: Set<String> = [],
        isCancelled: () -> Bool = { false },
        progress: (String) -> Void = { _ in }
    ) -> [CleanupItem] {
        var found: [CleanupItem] = []
        for root in roots() {
            if isCancelled() { break }
            progress((root as NSString).lastPathComponent)
            found += scan(root: root, minimumSize: minimumSize, excluded: excluded, isCancelled: isCancelled)
        }
        return Array(found.sorted { $0.size > $1.size }.prefix(limit))
    }

    private func scan(root: String, minimumSize: UInt64, excluded: Set<String>, isCancelled: () -> Bool) -> [CleanupItem] {
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: root, isDirectory: true),
            includingPropertiesForKeys: Self.keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return [] }
        var items: [CleanupItem] = []
        for case let url as URL in enumerator {
            if isCancelled() { break }
            guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { continue }
            if values.isDirectory == true {
                if Self.skippedDirectoryNames.contains(url.lastPathComponent) { enumerator.skipDescendants() }
                continue
            }
            guard values.isRegularFile == true, values.isSymbolicLink != true
            else { continue }
            let size = UInt64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            guard size >= minimumSize,
                  let item = makeItem(url: url, root: root, size: size, modified: values.contentModificationDate),
                  !excluded.contains(item.path)
            else { continue }
            items.append(item)
        }
        return items
    }

    private func makeItem(url: URL, root: String, size: UInt64, modified: Date?) -> CleanupItem? {
        guard let path = FileStat.canonicalPath(url.path), FileStat.isInside(path, root: root),
              let info = FileStat.lstatInfo(path), info.isRegularFile
        else { return nil }
        return CleanupItem(
            ruleID: .largeFile, category: .largeFiles, safety: .review,
            name: url.lastPathComponent, path: path, rootPath: root,
            identity: info.identity, size: size, lastModified: modified, inUseBy: nil
        )
    }
}
