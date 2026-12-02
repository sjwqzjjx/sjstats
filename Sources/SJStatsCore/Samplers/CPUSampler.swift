import Darwin

/// 单个核心累计的 tick 数。
public struct CoreTicks: Sendable, Equatable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// 一档核心（`hw.perflevelN`）。
public struct PerfLevel: Sendable, Equatable {
    public let name: String
    public let count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

/// 逻辑核心编号与类别的对应关系。
public enum CoreLayout {
    /// Apple Silicon 上编号小的核心属于低档（perflevel 编号大），因此倒序展开。
    public static func kinds(perfLevels: [PerfLevel]) -> [CoreKind] {
        perfLevels.reversed().flatMap { level in
            Array(repeating: CoreKind(perfLevelName: level.name), count: max(0, level.count))
        }
    }

    /// 从 sysctl 读取本机的核心分档。
    public static func current() -> [PerfLevel] {
        let levels = Int(Sysctl.integer("hw.nperflevels") ?? 0)
        return (0..<levels).compactMap { index in
            guard let count = Sysctl.integer("hw.perflevel\(index).logicalcpu") else { return nil }
            let name = Sysctl.string("hw.perflevel\(index).name") ?? ""
            return PerfLevel(name: name, count: Int(count))
        }
    }
}

/// 纯函数：由两次 tick 快照计算使用率。
public enum CPUUsageCalculator {
    public static func usage(previous: [CoreTicks], current: [CoreTicks], kinds: [CoreKind]) -> CPUUsage {
        guard !current.isEmpty, previous.count == current.count else { return .zero }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalAll: UInt64 = 0
        let cores = zip(previous, current).enumerated().map { index, pair -> CoreLoad in
            let user = delta(pair.0.user, pair.1.user) + delta(pair.0.nice, pair.1.nice)
            let system = delta(pair.0.system, pair.1.system)
            let idle = delta(pair.0.idle, pair.1.idle)
            let all = user + system + idle
            totalUser += user
            totalSystem += system
            totalAll += all
            let kind = index < kinds.count ? kinds[index] : .unknown
            return CoreLoad(id: index, kind: kind, usage: ratio(user + system, all))
        }
        return CPUUsage(
            total: ratio(totalUser + totalSystem, totalAll),
            user: ratio(totalUser, totalAll),
            system: ratio(totalSystem, totalAll),
            cores: cores
        )
    }

    private static func delta(_ old: UInt64, _ new: UInt64) -> UInt64 {
        new >= old ? new - old : 0
    }

    private static func ratio(_ part: UInt64, _ whole: UInt64) -> Double {
        whole == 0 ? 0 : Double(part) / Double(whole)
    }
}

/// 通过 `host_processor_info` 采样各核心负载。
struct CPUSampler {
    private let kinds: [CoreKind]
    private var previous: [CoreTicks] = []

    init(perfLevels: [PerfLevel] = CoreLayout.current()) {
        kinds = CoreLayout.kinds(perfLevels: perfLevels)
    }

    /// 第一次调用只记录基线，返回 nil。
    mutating func sample() -> CPUUsage? {
        guard let current = Self.readTicks() else { return nil }
        defer { previous = current }
        guard !previous.isEmpty else { return nil }
        return CPUUsageCalculator.usage(previous: previous, current: current, kinds: kinds)
    }

    static func readTicks() -> [CoreTicks]? {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self(), vm_address_t(UInt(bitPattern: info)), size)
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(cpuCount)).map { cpu in
            let base = cpu * stride
            func ticks(_ state: Int32) -> UInt64 {
                UInt64(UInt32(bitPattern: info[base + Int(state)]))
            }
            return CoreTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }

    static func loadAverage() -> LoadAverage? {
        var values = [Double](repeating: 0, count: 3)
        guard getloadavg(&values, 3) == 3 else { return nil }
        return LoadAverage(one: values[0], five: values[1], fifteen: values[2])
    }
}

/// 封装 `mach_task_self_`，避免在 Swift 6 严格并发下直接引用全局可变变量。
@inline(__always)
func mach_task_self() -> mach_port_t {
    MachPorts.taskSelf
}

private enum MachPorts {
    static let taskSelf: mach_port_t = mach_task_self_
}
