import Foundation

/// 进程唯一标识：pid 可能被复用，因此加上启动时间（微秒）。
public struct ProcessKey: Hashable, Sendable {
    public let pid: Int32
    public let startTime: UInt64

    public init(pid: Int32, startTime: UInt64) {
        self.pid = pid
        self.startTime = startTime
    }
}

/// 从内核读到的单个进程原始数据。
public struct RawProcess: Sendable, Equatable {
    public let key: ProcessKey
    public let uid: UInt32
    public let name: String
    public let path: String?
    public let responsiblePid: Int32
    /// 累计 CPU 时间（秒），读不到时为 nil。
    public let cpuTime: Double?
    /// 内存（字节）：本用户进程取 phys_footprint，其他进程取 RSS。
    public let memory: UInt64?

    public init(
        key: ProcessKey,
        uid: UInt32,
        name: String,
        path: String?,
        responsiblePid: Int32,
        cpuTime: Double?,
        memory: UInt64?
    ) {
        self.key = key
        self.uid = uid
        self.name = name
        self.path = path
        self.responsiblePid = responsiblePid
        self.cpuTime = cpuTime
        self.memory = memory
    }

    public var pid: Int32 { key.pid }
}

/// 正在运行的前台或菜单栏应用（来自 NSWorkspace）。
public struct RunningAppInfo: Sendable, Equatable {
    public let pid: Int32
    public let name: String
    public let bundlePath: String

    public init(pid: Int32, name: String, bundlePath: String) {
        self.pid = pid
        self.name = name
        self.bundlePath = bundlePath
    }
}

public enum ProcessCategory: Sendable, Equatable, CaseIterable {
    case app
    case commandLine
    case system
}

/// 界面上的单个进程。
public struct ProcessEntry: Sendable, Equatable, Identifiable {
    public let key: ProcessKey
    public let name: String
    public let path: String?
    /// 单核比例：1.0 表示占满一个核心。
    public let cpu: Double?
    /// GPU 占用比例：1.0 表示整段时间独占 GPU；读不到时为 nil。
    public let gpu: Double?
    public let memory: UInt64?
    public let isCurrentUser: Bool

    public init(
        key: ProcessKey,
        name: String,
        path: String?,
        cpu: Double?,
        gpu: Double? = nil,
        memory: UInt64?,
        isCurrentUser: Bool
    ) {
        self.key = key
        self.name = name
        self.path = path
        self.cpu = cpu
        self.gpu = gpu
        self.memory = memory
        self.isCurrentUser = isCurrentUser
    }

    public var id: ProcessKey { key }
    public var pid: Int32 { key.pid }
}

/// 一个应用及其辅助进程，或一个独立进程。
public struct ProcessGroup: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let bundlePath: String?
    public let category: ProcessCategory
    /// 按 CPU 降序。
    public let processes: [ProcessEntry]
    /// 对应 NSRunningApplication 的 pid，用于优雅退出。
    public let appPid: Int32?

    public init(
        id: String,
        name: String,
        bundlePath: String?,
        category: ProcessCategory,
        processes: [ProcessEntry],
        appPid: Int32?
    ) {
        self.id = id
        self.name = name
        self.bundlePath = bundlePath
        self.category = category
        self.processes = processes
        self.appPid = appPid
    }

    /// 已知值之和；全部未知时为 nil。
    public var cpu: Double? {
        let known = processes.compactMap(\.cpu)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    public var gpu: Double? {
        let known = processes.compactMap(\.gpu)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    public var memory: UInt64? {
        let known = processes.compactMap(\.memory)
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    /// 只有全部进程都属于当前用户时才允许结束。
    public var canTerminate: Bool { processes.allSatisfy(\.isCurrentUser) }

    /// 图标来源：bundle 或可执行文件路径。
    public var iconPath: String? { bundlePath ?? processes.first?.path }
}

public struct ProcessSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let groups: [ProcessGroup]
    /// 能否读取各进程的 GPU 占用；不能时界面隐藏 GPU 列。
    public let gpuAvailable: Bool

    public init(timestamp: Date, groups: [ProcessGroup], gpuAvailable: Bool = false) {
        self.timestamp = timestamp
        self.groups = groups
        self.gpuAvailable = gpuAvailable
    }

    /// category 为 nil 时统计全部。
    public func count(of category: ProcessCategory?) -> Int {
        guard let category else { return groups.count }
        return groups.filter { $0.category == category }.count
    }

    public static let empty = ProcessSnapshot(timestamp: .distantPast, groups: [])
}
