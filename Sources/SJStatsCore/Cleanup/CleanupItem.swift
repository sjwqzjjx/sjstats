import Darwin
import Foundation

/// 文件身份：卷号 + inode。用于确认执行时面对的仍是扫描时那个文件。
public struct FileIdentity: Sendable, Equatable, Hashable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

/// 扫描得到的一项可清理内容。
public struct CleanupItem: Sendable, Equatable, Identifiable {
    public let ruleID: CleanupRuleID
    public let category: CleanupCategory
    public let safety: CleanupSafety
    public let name: String
    /// 规范化的绝对路径（已解析上级目录的符号链接）。
    public let path: String
    /// 所属规则根目录的规范化路径。
    public let rootPath: String
    public let identity: FileIdentity
    public let size: UInt64
    public let lastModified: Date?
    /// 正在占用它的运行中应用。
    public let inUseBy: String?

    public init(
        ruleID: CleanupRuleID,
        category: CleanupCategory,
        safety: CleanupSafety,
        name: String,
        path: String,
        rootPath: String,
        identity: FileIdentity,
        size: UInt64,
        lastModified: Date?,
        inUseBy: String?
    ) {
        self.ruleID = ruleID
        self.category = category
        self.safety = safety
        self.name = name
        self.path = path
        self.rootPath = rootPath
        self.identity = identity
        self.size = size
        self.lastModified = lastModified
        self.inUseBy = inUseBy
    }

    public var id: String { path }

    /// 默认勾选：安全级别且没有被运行中的应用占用。
    public var isRecommended: Bool { safety == .safe && inUseBy == nil }
}

/// 文件系统的底层查询：不跟随最后一级符号链接。
enum FileStat {
    struct Info {
        let identity: FileIdentity
        let isSymlink: Bool
        let isDirectory: Bool
        let isRegularFile: Bool
    }

    static func lstatInfo(_ path: String) -> Info? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let type = info.st_mode & S_IFMT
        return Info(
            identity: FileIdentity(device: UInt64(UInt32(bitPattern: info.st_dev)), inode: info.st_ino),
            isSymlink: type == S_IFLNK,
            isDirectory: type == S_IFDIR,
            isRegularFile: type == S_IFREG
        )
    }

    /// realpath(3)：解析全部符号链接。与 `URL.resolvingSymlinksInPath` 不同，它不会去掉 /private 前缀。
    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 只解析上级目录、保留最后一级名称的规范化路径。
    static func canonicalPath(_ path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard let parent = realPath(url.deletingLastPathComponent().path) else { return nil }
        return (parent as NSString).appendingPathComponent(url.lastPathComponent)
    }

    static func isInside(_ path: String, root: String) -> Bool {
        path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }
}
