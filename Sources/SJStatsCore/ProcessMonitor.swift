import Darwin
import Foundation

/// 进程采样：维护静态信息缓存与 CPU 时间基线。
///
/// 本用户进程每轮通过 libproc 精确读取；其他用户的进程只能借助 `ps`（约 20 ms/次），
/// 因此按 `psInterval` 节流，CPU 用两次 ps 之间的差值计算，期间沿用上次结果。
public actor ProcessMonitor {
    static let psInterval: TimeInterval = 2.5

    private let currentUID = getuid()
    private var cache: [ProcessKey: StaticProcessInfo] = [:]
    private var previousCPU: [ProcessKey: Double] = [:]
    private var previousTime: Date?
    private var ps = PsState()
    private var lastSnapshot: ProcessSnapshot?

    public init() {}

    /// 丢弃 CPU 基线（面板关闭较久后再打开时使用，避免跨越长时间的平均值）。
    public func resetBaseline() {
        previousCPU = [:]
        previousTime = nil
        ps = PsState()
        lastSnapshot = nil
    }

    public func sample(runningApps: [RunningAppInfo]) -> ProcessSnapshot {
        let now = Date()
        let raws = readProcesses()
        // 进程列表读取失败（极端的进程创建风暴）时沿用上一轮，避免列表闪空。
        if raws.isEmpty, let lastSnapshot { return lastSnapshot }
        let alive = Set(raws.map(\.key))
        cache = cache.filter { alive.contains($0.key) }

        let needsPs = raws.contains { $0.cpuTime == nil }
        if needsPs { ps.refreshIfNeeded(now: now, keys: raws.filter { $0.cpuTime == nil }.map(\.key)) }

        let interval = previousTime.map { now.timeIntervalSince($0) } ?? 0
        var cpu: [ProcessKey: Double] = [:]
        var nextBaseline: [ProcessKey: Double] = [:]
        let merged = raws.map { raw -> RawProcess in
            if let time = raw.cpuTime {
                nextBaseline[raw.key] = time
                cpu[raw.key] = ProcessCPUCalculator.usage(
                    previous: previousCPU[raw.key], current: time, interval: interval
                )
                return raw
            }
            cpu[raw.key] = ps.cpu[raw.key]
            return raw.withMemory(ps.memory[raw.key])
        }
        previousCPU = nextBaseline
        previousTime = now

        let groups = ProcessGrouper.group(merged, cpu: cpu, runningApps: runningApps, currentUID: currentUID)
        let snapshot = ProcessSnapshot(timestamp: now, groups: groups)
        lastSnapshot = snapshot
        return snapshot
    }

    private func readProcesses() -> [RawProcess] {
        ProcessReader.listProcesses().map { item in
            let pid = item.key.pid
            let info = cache[item.key] ?? ProcessReader.staticInfo(pid: pid, uid: item.uid, name: item.name)
            cache[item.key] = info
            let usage = ProcessReader.usage(pid: pid)
            return RawProcess(
                key: item.key,
                uid: info.uid,
                name: info.name,
                path: info.path,
                responsiblePid: info.responsiblePid,
                cpuTime: usage?.cpuTime,
                memory: usage?.memory
            )
        }
    }
}

/// 基于 ps 的数据与基线。
private struct PsState {
    private(set) var cpu: [ProcessKey: Double] = [:]
    private(set) var memory: [ProcessKey: UInt64] = [:]
    private var cpuTime: [ProcessKey: Double] = [:]
    private var lastRun: Date?

    mutating func refreshIfNeeded(now: Date, keys: [ProcessKey]) {
        if let lastRun, now.timeIntervalSince(lastRun) < ProcessMonitor.psInterval { return }
        let records = ProcessReader.psRecords()
        guard !records.isEmpty else { return }

        let interval = lastRun.map { now.timeIntervalSince($0) } ?? 0
        var nextCPU: [ProcessKey: Double] = [:]
        var nextMemory: [ProcessKey: UInt64] = [:]
        var nextTime: [ProcessKey: Double] = [:]
        for key in keys {
            guard let record = records[key.pid] else { continue }
            nextTime[key] = record.cpuTime
            nextMemory[key] = record.rssBytes
            nextCPU[key] = ProcessCPUCalculator.usage(previous: cpuTime[key], current: record.cpuTime, interval: interval)
        }
        cpu = nextCPU
        memory = nextMemory
        cpuTime = nextTime
        lastRun = now
    }
}

private extension RawProcess {
    func withMemory(_ value: UInt64?) -> RawProcess {
        RawProcess(
            key: key, uid: uid, name: name, path: path,
            responsiblePid: responsiblePid, cpuTime: cpuTime, memory: value
        )
    }
}
