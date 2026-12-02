import Foundation

/// 只读扫描白名单位置。不跟随符号链接，不修改任何文件。
/// 扫描是阻塞的文件 I/O，调用方应放到独立的 DispatchQueue 上执行，而不是协作线程池。
public struct CleanupScanner: Sendable {
    public let home: URL
    public let now: Date

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, now: Date = Date()) {
        self.home = home
        self.now = now
    }

    /// 按规则依次扫描，返回大小大于 0 的项目（每条规则内按大小降序）。取消时返回空数组。
    public func scan(
        rules: [CleanupRule] = CleanupRule.builtIn,
        running: [CacheOwnerApp] = [],
        excluded: Set<String> = [],
        isCancelled: () -> Bool = { false },
        progress: (CleanupRule) -> Void = { _ in }
    ) -> [CleanupItem] {
        guard let homePath = FileStat.realPath(home.path) else { return [] }
        var items: [CleanupItem] = []
        for rule in rules {
            if isCancelled() { return [] }
            progress(rule)
            let found = scan(rule: rule, homePath: homePath, running: running, isCancelled: isCancelled)
            items += found.filter { !excluded.contains($0.path) }.sorted { $0.size > $1.size }
        }
        return isCancelled() ? [] : items
    }

    private func scan(
        rule: CleanupRule, homePath: String, running: [CacheOwnerApp], isCancelled: () -> Bool
    ) -> [CleanupItem] {
        let rootURL = home.appendingPathComponent(rule.root, isDirectory: true)
        guard let root = FileStat.lstatInfo(rootURL.path), !root.isSymlink, root.isDirectory,
              let rootPath = FileStat.canonicalPath(rootURL.path),
              FileStat.isInside(rootPath, root: homePath), rootPath != homePath
        else { return [] }

        switch rule.match {
        case .itself:
            let item = makeItem(rule: rule, name: rule.title, path: rootPath, rootPath: rootPath,
                                identity: root.identity, inUseBy: nil, isCancelled: isCancelled)
            return item.map { [$0] } ?? []
        case let .children(excluding, prefixes):
            return children(of: rootPath, excluding: excluding, prefixes: prefixes).compactMap { name, info in
                makeItem(rule: rule, name: name, path: rootPath + "/" + name, rootPath: rootPath,
                         identity: info.identity, inUseBy: CleanupOwnership.owner(ofChild: name, running: running),
                         isCancelled: isCancelled)
            }
        case let .childrenOlderThan(days, excluding):
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            return children(of: rootPath, excluding: excluding, prefixes: []).compactMap { name, info in
                guard let item = makeItem(rule: rule, name: name, path: rootPath + "/" + name, rootPath: rootPath,
                                          identity: info.identity, inUseBy: nil, isCancelled: isCancelled),
                      let modified = item.lastModified, modified < cutoff
                else { return nil }
                return item
            }
        case let .filesOlderThan(days, extensions):
            let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
            return children(of: rootPath, excluding: [], prefixes: []).compactMap { name, info in
                let ext = (name as NSString).pathExtension.lowercased()
                guard info.isRegularFile, extensions.contains(ext),
                      let item = makeItem(rule: rule, name: name, path: rootPath + "/" + name, rootPath: rootPath,
                                          identity: info.identity, inUseBy: nil, isCancelled: isCancelled),
                      let modified = item.lastModified, modified < cutoff
                else { return nil }
                return item
            }
        }
    }

    /// 根目录的直接子项，跳过隐藏文件、排除项与符号链接。
    private func children(of rootPath: String, excluding: Set<String>, prefixes: [String]) -> [(String, FileStat.Info)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: rootPath)) ?? []
        return names.sorted().compactMap { name in
            guard !name.hasPrefix("."), !excluding.contains(name),
                  !prefixes.contains(where: { name.hasPrefix($0) }),
                  let info = FileStat.lstatInfo(rootPath + "/" + name), !info.isSymlink
            else { return nil }
            return (name, info)
        }
    }

    private func makeItem(
        rule: CleanupRule, name: String, path: String, rootPath: String,
        identity: FileIdentity, inUseBy: String?, isCancelled: () -> Bool
    ) -> CleanupItem? {
        let usage = DiskUsageCounter.measure(path: path, isCancelled: isCancelled)
        guard usage.size > 0 else { return nil }
        return CleanupItem(
            ruleID: rule.id, category: rule.category, safety: rule.safety, name: name, path: path,
            rootPath: rootPath, identity: identity, size: usage.size, lastModified: usage.lastModified,
            inUseBy: inUseBy
        )
    }
}

/// 统计一个文件或目录树的实际占用（与访达口径一致）及其中文件的最近修改时间。
enum DiskUsageCounter {
    struct Usage {
        let size: UInt64
        /// 树中普通文件的最近修改时间；没有文件时取自身的修改时间。
        let lastModified: Date?
    }

    private static let keys: [URLResourceKey] = [
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey,
        .isRegularFileKey, .isSymbolicLinkKey,
    ]

    static func measure(path: String, isCancelled: () -> Bool) -> Usage {
        let url = URL(fileURLWithPath: path)
        let own = try? url.resourceValues(forKeys: Set(keys))
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }
        ), FileStat.lstatInfo(path)?.isDirectory == true else {
            return Usage(size: allocated(own), lastModified: own?.contentModificationDate)
        }
        var size: UInt64 = 0
        var latest: Date?
        var count = 0
        for case let child as URL in enumerator {
            count += 1
            if count % 512 == 0, isCancelled() { break }
            guard let values = try? child.resourceValues(forKeys: Set(keys)) else { continue }
            size += allocated(values)
            if values.isRegularFile == true, let modified = values.contentModificationDate {
                latest = max(latest ?? modified, modified)
            }
        }
        return Usage(size: size, lastModified: latest ?? own?.contentModificationDate)
    }

    private static func allocated(_ values: URLResourceValues?) -> UInt64 {
        UInt64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }
}
