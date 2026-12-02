import Foundation

/// 内存状态的结论等级。
public enum MemoryVerdict: Sendable, Equatable {
    /// 压力正常，无需处理。
    case relaxed
    /// 压力正常，但交换用量较大。
    case swapping
    case warning
    case critical
}

public struct MemoryAssessment: Sendable, Equatable {
    public let verdict: MemoryVerdict
    public let title: String
    public let advice: String
}

/// 内存优化页的判定逻辑（纯函数）。
/// 原则：不做“释放内存”这种没有实际收益的操作，只在压力升高时建议退出占用多的应用。
public enum MemoryAdvisor {
    /// 交换用量超过物理内存的这一比例时，即使压力正常也提示一下。
    static let swapNoticeRatio: UInt64 = 10

    public static func assess(_ memory: MemoryUsage) -> MemoryAssessment {
        switch memory.pressureLevel {
        case .critical:
            return MemoryAssessment(
                verdict: .critical, title: L("内存严重不足"),
                advice: L("系统正在大量压缩和交换内存，应用会明显变慢。请退出暂时不用的应用。")
            )
        case .warning:
            return MemoryAssessment(
                verdict: .warning, title: L("内存压力升高"),
                advice: L("建议退出暂时不用、占用内存较多的应用。")
            )
        case .normal:
            if memory.total > 0, memory.swapUsed * swapNoticeRatio > memory.total {
                return MemoryAssessment(
                    verdict: .swapping, title: L("内存压力正常"),
                    advice: L("已使用 %@ 交换空间。压力正常时无需处理；如果感觉卡顿，可以退出占用较多的应用。",
                              Format.bytes(memory.swapUsed))
                )
            }
            return MemoryAssessment(
                verdict: .relaxed, title: L("内存状态良好"),
                advice: L("无需处理。空闲内存被用作文件缓存是正常的，需要时系统会自动回收。")
            )
        }
    }

    /// 系统核心服务（访达、程序坞等）不出现在可退出列表中。
    static let protectedBundlePrefix = "/System/Library/CoreServices/"

    /// 可以退出的应用：本用户的前台应用组，内存已知，按内存降序取前 limit 个。
    public static func candidates(from groups: [ProcessGroup], excludingPid ownPid: Int32, limit: Int = 10) -> [ProcessGroup] {
        groups
            .filter { group in
                guard group.category == .app, let appPid = group.appPid, appPid != ownPid,
                      group.canTerminate, group.memory != nil
                else { return false }
                return !(group.bundlePath?.hasPrefix(protectedBundlePrefix) ?? false)
            }
            .sorted { ($0.memory ?? 0) > ($1.memory ?? 0) }
            .prefix(limit)
            .map { $0 }
    }
}
