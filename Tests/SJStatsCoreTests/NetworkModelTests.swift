import Foundation
import Testing
@testable import SJStatsCore

@Suite("地址范围与服务名")
struct AddressScopeTests {
    @Test("地址分类", arguments: [
        ("127.0.0.1", AddressScope.loopback),
        ("::1", .loopback),
        ("10.1.2.3", .local),
        ("172.16.0.1", .local),
        ("172.31.255.255", .local),
        ("172.32.0.1", .public),
        ("192.168.1.10", .local),
        ("169.254.1.1", .local),
        ("100.64.0.1", .local),
        ("fe80::1%en0", .local),
        ("fd12::1", .local),
        ("8.8.8.8", .public),
        ("2001:db8::1", .public),
        ("*", .unspecified),
    ])
    func classify(host: String, expected: AddressScope) {
        #expect(AddressScope(host: host) == expected)
    }

    @Test("常见端口服务名")
    func services() {
        #expect(PortService.name(port: 443, transport: .tcp) == "https")
        #expect(PortService.name(port: 22, transport: .tcp) == "ssh")
        #expect(PortService.name(port: 5353, transport: .udp) == "mdns")
        #expect(PortService.name(port: 50999, transport: .tcp) == nil)
    }
}

@Suite("套接字增量与按进程汇总")
struct SocketTrafficTests {
    private func record(_ id: UInt64, pid: Int32, rx: UInt64, tx: UInt64, remote: String = "8.8.8.8", state: String? = "ESTABLISHED") -> SocketRecord {
        SocketRecord(
            id: id, transport: .tcp, isIPv6: false,
            local: Endpoint(host: "10.0.0.2", port: 50000),
            remote: Endpoint(host: remote, port: 443),
            state: state, rxBytes: rx, txBytes: tx, processName: "p", pid: pid
        )
    }

    @Test("首轮没有基线时不产生增量")
    func firstRound() {
        #expect(SocketDeltaCalculator.deltas(previous: nil, current: [record(1, pid: 1, rx: 100, tx: 50)]).isEmpty)
    }

    @Test("上一轮出现过但没有可靠基数的编号不计增量，避免把累计值当成增量")
    func seenWithoutBaseline() {
        let deltas = SocketDeltaCalculator.deltas(
            previous: [:], seen: [9], current: [record(9, pid: 1, rx: 800_000, tx: 0)]
        )
        #expect(deltas[9] == nil)
    }

    @Test("基线表：重复编号不写入基数，但记为已出现")
    func baselineSkipsDuplicates() {
        let baseline = SocketDeltaCalculator.baseline(for: [
            record(1, pid: 1, rx: 10, tx: 1), record(2, pid: 1, rx: 5, tx: 0), record(2, pid: 2, rx: 900, tx: 0),
        ])
        #expect(baseline.counters == [1: ByteCounters(received: 10, sent: 1)])
        #expect(baseline.seen == [1, 2])
    }

    @Test("已有套接字取差值，新套接字整体计入，计数回退记 0")
    func deltas() {
        let previous: [UInt64: ByteCounters] = [1: ByteCounters(received: 100, sent: 50), 2: ByteCounters(received: 900, sent: 900)]
        let current = [
            record(1, pid: 1, rx: 160, tx: 80),
            record(2, pid: 1, rx: 10, tx: 950),
            record(3, pid: 2, rx: 30, tx: 5),
        ]
        let deltas = SocketDeltaCalculator.deltas(previous: previous, current: current)
        #expect(deltas[1] == ByteCounters(received: 60, sent: 30))
        #expect(deltas[2] == ByteCounters(received: 0, sent: 50))
        #expect(deltas[3] == ByteCounters(received: 30, sent: 5))
    }

    @Test("未绑定且无远端的 UDP 套接字既不算监听也不算连接")
    func unboundUDPIsNeither() {
        let unbound = SocketRecord(
            id: 1, transport: .udp, isIPv6: false, local: Endpoint(host: "*", port: nil), remote: nil,
            state: nil, rxBytes: 0, txBytes: 0, processName: "p", pid: 3
        )
        #expect(!unbound.isListening)
        #expect(!unbound.isConnection)
        #expect(TrafficAggregator.perPid(records: [unbound], deltas: [:])[3]?.connections == 0)
    }

    @Test("按 pid 汇总时排除回环流量，监听不计入连接数")
    func perPid() {
        let records = [
            record(1, pid: 7, rx: 0, tx: 0),
            record(2, pid: 7, rx: 0, tx: 0, remote: "127.0.0.1"),
            record(3, pid: 7, rx: 0, tx: 0, state: "LISTEN"),
        ]
        let deltas: [UInt64: ByteCounters] = [
            1: ByteCounters(received: 100, sent: 10),
            2: ByteCounters(received: 5_000, sent: 5_000),
        ]
        let traffic = TrafficAggregator.perPid(records: records, deltas: deltas)
        #expect(traffic[7]?.delta == ByteCounters(received: 100, sent: 10))
        #expect(traffic[7]?.connections == 2)
    }
}

@Suite("网络记录淘汰")
struct NetworkPruningTests {
    @Test("独立进程超过保留时长后淘汰，应用组保留")
    func prune() {
        let now = Date(timeIntervalSince1970: 10_000)
        let lastSeen: [String: Date] = [
            "pid:1-1": now.addingTimeInterval(-601),
            "pid:2-2": now.addingTimeInterval(-30),
            "app:/Applications/A.app": now.addingTimeInterval(-9_999),
        ]
        #expect(NetworkRetention.expired(lastSeen: lastSeen, now: now, ttl: 600) == ["pid:1-1"])
    }
}
