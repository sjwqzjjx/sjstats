import Foundation

public enum ProcessSort: Sendable, Equatable, CaseIterable {
    case name
    case cpu
    case gpu
    case memory
}

/// 进程列表的筛选与排序（纯函数）。
public struct ProcessListQuery: Sendable, Equatable {
    /// nil 表示全部类别。
    public let category: ProcessCategory?
    public let sort: ProcessSort

    public init(category: ProcessCategory?, sort: ProcessSort) {
        self.category = category
        self.sort = sort
    }

    public func apply(to groups: [ProcessGroup]) -> [ProcessGroup] {
        let filtered = category.map { wanted in groups.filter { $0.category == wanted } } ?? groups
        return filtered.sorted(by: Self.order(sort))
    }

    /// 按 CPU 或内存取前 N 名，忽略数值未知的组。
    public static func top(_ groups: [ProcessGroup], by sort: ProcessSort, limit: Int) -> [ProcessGroup] {
        let known = groups.filter { group in
            switch sort {
            case .cpu: group.cpu != nil
            case .gpu: group.gpu != nil
            case .memory: group.memory != nil
            case .name: true
            }
        }
        return Array(known.sorted(by: order(sort)).prefix(max(0, limit)))
    }

    /// GPU 主要被当前类别之外的进程占用时，返回那个占用最高的组，用于提示用户切换类别。
    /// 要求它的占用不低于 `threshold`，且高于当前类别中占用最高的组。
    public static func gpuLeaderOutside(
        _ category: ProcessCategory?,
        in groups: [ProcessGroup],
        threshold: Double = 0.1
    ) -> ProcessGroup? {
        guard let category else { return nil }
        let insideTop = groups.filter { $0.category == category }.compactMap(\.gpu).max() ?? 0
        guard let leader = top(groups.filter { $0.category != category }, by: .gpu, limit: 1).first,
              let gpu = leader.gpu, gpu >= threshold, gpu > insideTop
        else { return nil }
        return leader
    }

    static func order(_ sort: ProcessSort) -> (ProcessGroup, ProcessGroup) -> Bool {
        { lhs, rhs in
            switch sort {
            case .name:
                return byName(lhs, rhs)
            case .cpu:
                return descending(lhs.cpu, rhs.cpu) ?? byName(lhs, rhs)
            case .gpu:
                return descending(lhs.gpu, rhs.gpu) ?? byName(lhs, rhs)
            case .memory:
                return descending(lhs.memory.map(Double.init), rhs.memory.map(Double.init)) ?? byName(lhs, rhs)
            }
        }
    }

    /// 降序比较，未知值排最后；相等时返回 nil 交给次级排序。
    private static func descending(_ lhs: Double?, _ rhs: Double?) -> Bool? {
        switch (lhs, rhs) {
        case let (left?, right?) where left != right: left > right
        case (.some, nil): true
        case (nil, .some): false
        default: nil
        }
    }

    private static func byName(_ lhs: ProcessGroup, _ rhs: ProcessGroup) -> Bool {
        lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
