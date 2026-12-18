import Darwin
import Foundation

/// 按应用统计网络活动：读取内核套接字表，逐轮比对每个套接字的累计字节。
///
/// 套接字表覆盖包括 root 在内的全部进程（需以独立应用身份运行，见 SocketTableReader）。
/// 回环流量（本机进程之间、本地代理）不计入应用速率，以免与真实网络流量重复。
public actor NetworkActivityMonitor {
    public static let historyLength = 60

    private let currentUID = getuid()
    /// 两次采样间隔低于此值时直接返回上一轮结果，避免除以极小间隔放大速率。
    static let minimumInterval: TimeInterval = 0.25
    /// 独立进程不在场超过此时长后淘汰其记录。
    static let retention: TimeInterval = 600

    private var previous: SocketDeltaCalculator.Baseline?
    private var previousTime: Date?
    private var lastSnapshot: NetworkActivitySnapshot?
    private var lastIncludedConnections = false
    /// 套接字表接收字节的倍数，由回环连接自校；样本不足时沿用上一次结果。
    private var receiveFactor: UInt64 = 1
    private var lastSeen: [String: Date] = [:]
    private var sessions: [String: ByteCounters] = [:]
    private var histories: [String: RingBuffer<TrafficPoint>] = [:]
    private var identities: [String: AppIdentity] = [:]
    private var processCache: [ProcessKey: StaticProcessInfo] = [:]

    public init() {}

    /// - Parameter includeConnections: 是否生成逐个套接字的连接明细。没有界面查看时只需按应用累计，
    ///   跳过明细以降低后台开销。
    public func sample(runningApps: [RunningAppInfo], includeConnections: Bool = true) -> NetworkActivitySnapshot {
        let now = Date()
        if let lastSnapshot, let previousTime, now.timeIntervalSince(previousTime) < Self.minimumInterval,
           lastIncludedConnections || !includeConnections {
            return lastSnapshot
        }
        let raw = Self.readSockets()
        receiveFactor = ReceiveCounterCalibration.factor(records: raw) ?? receiveFactor
        let records = raw.map { $0.dividingReceived(by: receiveFactor) }
        let deltas = SocketDeltaCalculator.deltas(
            previous: previous?.counters, seen: previous?.seen ?? [], current: records
        )
        let interval = previousTime.map { now.timeIntervalSince($0) } ?? 0
        previous = SocketDeltaCalculator.baseline(for: records)
        previousTime = now

        let classifier = TunnelClassifier(interfaces: VirtualInterfaceReader.read(), records: records)
        var routes: [UInt64: SocketRoute] = [:]
        if classifier.hasVirtualInterfaces {
            for record in records {
                let route = classifier.route(of: record)
                if route != .direct { routes[record.id] = route }
            }
        }

        let groupByPid = groups(for: records, runningApps: runningApps)
        let perPid = TrafficAggregator.perPid(records: records, deltas: deltas, routes: routes)
        let apps = updateApps(perPid: perPid, groupByPid: groupByPid, interval: interval, now: now)
        let connections: [ConnectionInfo] = includeConnections ? records.map { record in
            let delta = deltas[record.id] ?? .zero
            return ConnectionInfo(
                record: record,
                app: groupByPid[record.pid].map(AppIdentity.init),
                rate: TrafficPoint(
                    download: RateCalculator.perSecond(delta.received, interval: interval),
                    upload: RateCalculator.perSecond(delta.sent, interval: interval)
                ),
                process: groupByPid[record.pid]?.processes.first { $0.pid == record.pid },
                route: routes[record.id] ?? .direct
            )
        } : []
        let snapshot = NetworkActivitySnapshot(timestamp: now, apps: apps, connections: connections)
        lastSnapshot = snapshot
        lastIncludedConnections = includeConnections
        return snapshot
    }

    /// 汇总到应用：更新本次累计与历史；已断开但本次有过流量的应用保留在列表中。
    private func updateApps(
        perPid: [Int32: PidTraffic],
        groupByPid: [Int32: ProcessGroup],
        interval: Double,
        now: Date
    ) -> [AppTraffic] {
        var deltaByApp: [String: ByteCounters] = [:]
        var connectionsByApp: [String: Int] = [:]
        var pidsByApp: [String: [Int32]] = [:]
        var tunnelApps: Set<String> = []
        var relayApps: Set<String> = []
        for (pid, traffic) in perPid {
            guard let group = groupByPid[pid] else { continue }
            identities[group.id] = AppIdentity(group: group)
            lastSeen[group.id] = now
            let old = deltaByApp[group.id] ?? .zero
            deltaByApp[group.id] = ByteCounters(
                received: old.received + traffic.delta.received,
                sent: old.sent + traffic.delta.sent
            )
            connectionsByApp[group.id, default: 0] += traffic.connections
            pidsByApp[group.id, default: []].append(pid)
            if traffic.usesTunnel { tunnelApps.insert(group.id) }
            if traffic.relaysTunnel { relayApps.insert(group.id) }
        }

        for id in NetworkRetention.expired(lastSeen: lastSeen, now: now, ttl: Self.retention) {
            lastSeen[id] = nil
            sessions[id] = nil
            histories[id] = nil
            identities[id] = nil
        }

        let ids = Set(deltaByApp.keys).union(sessions.keys)
        let apps = ids.compactMap { id -> AppTraffic? in
            guard let identity = identities[id] else { return nil }
            let delta = deltaByApp[id] ?? .zero
            let session = sessions[id] ?? .zero
            let updated = ByteCounters(received: session.received + delta.received, sent: session.sent + delta.sent)
            if updated != .zero { sessions[id] = updated }
            let point = TrafficPoint(
                download: RateCalculator.perSecond(delta.received, interval: interval),
                upload: RateCalculator.perSecond(delta.sent, interval: interval)
            )
            let history = (histories[id] ?? RingBuffer(capacity: Self.historyLength)).appending(point)
            histories[id] = history
            return AppTraffic(
                identity: identity,
                pids: (pidsByApp[id] ?? []).sorted(),
                current: point,
                session: updated,
                connections: connectionsByApp[id] ?? 0,
                history: history.elements,
                usesTunnel: tunnelApps.contains(id),
                relaysTunnel: relayApps.contains(id)
            )
        }
        return apps.sorted(by: Self.appOrder)
    }

    /// 复用进程页的归组规则；需要同时提供责任进程，归组才能找到所属应用。
    private func groups(for records: [SocketRecord], runningApps: [RunningAppInfo]) -> [Int32: ProcessGroup] {
        var raws: [Int32: RawProcess] = [:]
        func load(_ pid: Int32) -> RawProcess? {
            if let existing = raws[pid] { return existing }
            guard let basic = ProcessIdentity.basicInfo(pid: pid) else { return nil }
            let info = processCache[basic.key] ?? ProcessReader.staticInfo(pid: pid, uid: basic.uid, name: basic.name)
            processCache[basic.key] = info
            let raw = RawProcess(
                key: basic.key, uid: info.uid, name: info.name, path: info.path,
                responsiblePid: info.responsiblePid, cpuTime: nil, memory: nil
            )
            raws[pid] = raw
            return raw
        }
        let socketPids = Set(records.map(\.pid))
        for pid in socketPids {
            if let raw = load(pid), raw.responsiblePid != pid { _ = load(raw.responsiblePid) }
        }
        for app in runningApps where raws[app.pid] == nil && socketPids.isEmpty == false {
            _ = load(app.pid)
        }
        let alive = Set(raws.values.map(\.key))
        processCache = processCache.filter { alive.contains($0.key) }

        let grouped = ProcessGrouper.group(
            Array(raws.values), cpu: [:], runningApps: runningApps, currentUID: currentUID
        )
        var result: [Int32: ProcessGroup] = [:]
        for group in grouped {
            for entry in group.processes { result[entry.pid] = group }
        }
        return result
    }

    static func appOrder(_ lhs: AppTraffic, _ rhs: AppTraffic) -> Bool {
        let left = lhs.current.download + lhs.current.upload
        let right = rhs.current.download + rhs.current.upload
        if left != right { return left > right }
        let leftTotal = lhs.session.received + lhs.session.sent
        let rightTotal = rhs.session.received + rhs.session.sent
        if leftTotal != rightTotal { return leftTotal > rightTotal }
        return lhs.identity.name.localizedStandardCompare(rhs.identity.name) == .orderedAscending
    }

    /// 读取 TCP 与 UDP 套接字，并补上进程名（内核表里只有 pid）。
    static func readSockets() -> [SocketRecord] {
        let records = SocketTableReader.read(.tcp) + SocketTableReader.read(.udp)
        var names: [Int32: String] = [:]
        return records.map { record in
            let name = names[record.pid] ?? processName(pid: record.pid)
            names[record.pid] = name
            return SocketRecord(
                id: record.id, transport: record.transport, isIPv6: record.isIPv6,
                local: record.local, remote: record.remote, state: record.state,
                rxBytes: record.rxBytes, txBytes: record.txBytes, processName: name, pid: record.pid
            )
        }
    }

    private static func processName(pid: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        // root 等进程 proc_name 可能失败，退回内核记录的短名称。
        guard length > 0 else { return ProcessIdentity.basicInfo(pid: pid)?.name ?? "pid \(pid)" }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
