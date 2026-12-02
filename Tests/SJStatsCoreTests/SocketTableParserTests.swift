import CSocketTable
import Darwin
import Testing
@testable import SJStatsCore

/// 按内核格式拼装 pcblist_n 缓冲区：xinpgen 开头，各记录按 8 字节对齐，末尾再跟一个 xinpgen。
private struct PcbListBuilder {
    private(set) var bytes: [UInt8] = []

    init() { append(Self.generation()) }

    mutating func append<T>(_ value: T) {
        var copy = value
        let raw = withUnsafeBytes(of: &copy) { Array($0) }
        bytes += raw
        let padded = (raw.count + 7) & ~7
        bytes += [UInt8](repeating: 0, count: padded - raw.count)
    }

    mutating func finish() -> [UInt8] {
        append(Self.generation())
        return bytes
    }

    static func generation() -> sj_xinpgen {
        var gen = sj_xinpgen()
        gen.xig_len = UInt32(MemoryLayout<sj_xinpgen>.size)
        return gen
    }

    /// 一组完整的套接字记录。inpcbFirst 模拟内核先给 INPCB 再给其他记录的顺序。
    mutating func socket(
        gencnt: UInt64, ipv6: Bool = false, local: (String, UInt16), remote: (String, UInt16)?,
        pid: Int32, effectivePid: Int32 = 0, rx: [UInt64], tx: [UInt64], tcpState: Int32?,
        inpcbFirst: Bool = false, socketGencnt: UInt64? = nil, handle: UInt64 = 0
    ) {
        var inp = sj_xinpcb_n()
        inp.xi_len = UInt32(MemoryLayout<sj_xinpcb_n>.size)
        inp.xi_kind = UInt32(SJ_XSO_INPCB)
        inp.inp_gencnt = gencnt &+ 0x1000
        inp.inp_vflag = UInt8(ipv6 ? SJ_INP_IPV6 : SJ_INP_IPV4)
        inp.inp_lport = local.1.bigEndian
        inp.inp_fport = (remote?.1 ?? 0).bigEndian
        if ipv6 {
            inet_pton(AF_INET6, local.0, &inp.inp_dependladdr.inp6_local)
            if let remote { inet_pton(AF_INET6, remote.0, &inp.inp_dependfaddr.inp6_foreign) }
        } else {
            inet_pton(AF_INET, local.0, &inp.inp_dependladdr.inp46_local.ia46_addr4)
            if let remote { inet_pton(AF_INET, remote.0, &inp.inp_dependfaddr.inp46_foreign.ia46_addr4) }
        }
        if inpcbFirst { append(inp) }

        var so = sj_xsocket_n()
        so.xso_len = UInt32(MemoryLayout<sj_xsocket_n>.size)
        so.xso_kind = UInt32(SJ_XSO_SOCKET)
        so.so_gencnt = socketGencnt ?? gencnt
        so.xso_so = handle
        so.so_last_pid = pid
        so.so_e_pid = effectivePid
        append(so)

        var stats = sj_xsockstat_n()
        stats.xst_len = UInt32(MemoryLayout<sj_xsockstat_n>.size)
        stats.xst_kind = UInt32(SJ_XSO_STATS)
        withUnsafeMutableBytes(of: &stats.xst_tc_stats) { raw in
            let classes = raw.bindMemory(to: sj_data_stats.self)
            for index in 0..<min(rx.count, classes.count) {
                classes[index].rxbytes = rx[index]
                classes[index].txbytes = tx[index]
            }
        }
        for kind in [SJ_XSO_RCVBUF, SJ_XSO_SNDBUF] {
            var header = sj_xgen_n()
            header.xgn_len = 32
            header.xgn_kind = UInt32(kind)
            append(header)
            bytes += [UInt8](repeating: 0, count: 24)
        }

        append(stats)
        if !inpcbFirst { append(inp) }

        if let tcpState {
            var tcp = sj_xtcpcb_n_head()
            tcp.xt_len = UInt32(MemoryLayout<sj_xtcpcb_n_head>.size)
            tcp.xt_kind = UInt32(SJ_XSO_TCPCB)
            tcp.t_state = tcpState
            append(tcp)
        }
    }
}

@Suite("内核套接字表解析")
struct SocketTableParserTests {
    @Test("TCP 连接：地址、端口、状态、按流量类别求和的字节数")
    func tcpConnection() throws {
        var builder = PcbListBuilder()
        builder.socket(
            gencnt: 0x5837c9, local: ("172.29.159.175", 50999), remote: ("47.238.92.206", 443),
            pid: 2081, rx: [100, 20, 0, 3], tx: [50, 0, 7, 0], tcpState: 4
        )
        let records = SocketTableParser.parse(builder.finish(), transport: .tcp)
        let record = try #require(records.first)
        #expect(records.count == 1)
        #expect(record.id == 0x5837c9)
        #expect(record.local == Endpoint(host: "172.29.159.175", port: 50999))
        #expect(record.remote == Endpoint(host: "47.238.92.206", port: 443))
        #expect(record.state == "ESTABLISHED")
        #expect(record.rxBytes == 123)
        #expect(record.txBytes == 57)
        #expect(record.pid == 2081)
        #expect(!record.isIPv6)
    }

    @Test("TCP 监听：通配地址与远端为空")
    func tcpListen() throws {
        var builder = PcbListBuilder()
        builder.socket(gencnt: 1, ipv6: true, local: ("::", 51107), remote: nil, pid: 808, rx: [], tx: [], tcpState: 1)
        let record = try #require(SocketTableParser.parse(builder.finish(), transport: .tcp).first)
        #expect(record.isIPv6)
        #expect(record.local == Endpoint(host: "*", port: 51107))
        #expect(record.remote == nil)
        #expect(record.isListening)
    }

    @Test("完整的 IPv6 地址与委托进程（so_e_pid 优先）")
    func ipv6AndDelegatedPid() throws {
        var builder = PcbListBuilder()
        builder.socket(
            gencnt: 2, ipv6: true, local: ("fe80::8587:100b:1234:5678", 1026),
            remote: ("2001:db8::1", 443), pid: 300, effectivePid: 834, rx: [1], tx: [2], tcpState: 4
        )
        let record = try #require(SocketTableParser.parse(builder.finish(), transport: .tcp).first)
        #expect(record.local.host == "fe80::8587:100b:1234:5678")
        #expect(record.remote?.host == "2001:db8::1")
        #expect(record.pid == 834)
    }

    @Test("UDP 记录没有 TCPCB；多条记录依次解析")
    func udpRecords() {
        var builder = PcbListBuilder()
        builder.socket(gencnt: 10, local: ("0.0.0.0", 5353), remote: nil, pid: 248, rx: [400], tx: [70], tcpState: nil)
        builder.socket(gencnt: 11, local: ("172.29.159.175", 54150), remote: ("113.105.162.240", 443),
                       pid: 834, rx: [52854], tx: [4139], tcpState: nil)
        let records = SocketTableParser.parse(builder.finish(), transport: .udp)
        #expect(records.map(\.id) == [10, 11])
        #expect(records[0].isListening)
        #expect(records[0].state == nil)
        #expect(records[1].remote?.port == 443)
        #expect(!records[1].isListening)
    }

    @Test("记录顺序不同（INPCB 在前）时，统计不会串到相邻套接字")
    func orderIndependent() {
        var builder = PcbListBuilder()
        builder.socket(gencnt: 20, local: ("10.0.0.2", 1000), remote: ("8.8.8.8", 53),
                       pid: 1, rx: [111], tx: [11], tcpState: nil, inpcbFirst: true)
        builder.socket(gencnt: 21, local: ("10.0.0.2", 1001), remote: ("8.8.4.4", 53),
                       pid: 2, rx: [222], tx: [22], tcpState: nil, inpcbFirst: true)
        let records = SocketTableParser.parse(builder.finish(), transport: .udp)
        #expect(records.map(\.id) == [20, 21])
        #expect(records.map(\.rxBytes) == [111, 222])
        #expect(records.map(\.pid) == [1, 2])
        #expect(records.map { $0.local.port } == [1000, 1001])
    }

    @Test("so_gencnt 为 0 的多个套接字仍得到互不相同的编号")
    func zeroGencntStaysUnique() {
        var builder = PcbListBuilder()
        for (index, port) in [54457, 54455, 52537].enumerated() {
            builder.socket(
                gencnt: UInt64(index + 1), local: ("172.29.159.175", UInt16(port)), remote: ("17.57.145.137", 5223),
                pid: Int32(100 + index), rx: [UInt64(index)], tx: [0], tcpState: 4,
                socketGencnt: 0, handle: UInt64(0xA000 + index)
            )
        }
        let ids = SocketTableParser.parse(builder.finish(), transport: .tcp).map(\.id)
        #expect(ids.count == 3)
        #expect(ids.allSatisfy { $0 & (1 << 63) != 0 }, "回退到 inpcb 代号时置最高位")
        #expect(Set(ids).count == 3)
        #expect(!ids.contains(0))
    }

    @Test("增量计算遇到重复编号时不会互相串用基数")
    func duplicateIdsIgnoredInDeltas() {
        let records = [
            SocketRecord(id: 7, transport: .tcp, isIPv6: false, local: Endpoint(host: "a", port: 1), remote: nil,
                         state: nil, rxBytes: 900, txBytes: 0, processName: "x", pid: 1),
            SocketRecord(id: 7, transport: .tcp, isIPv6: false, local: Endpoint(host: "b", port: 2), remote: nil,
                         state: nil, rxBytes: 5, txBytes: 0, processName: "y", pid: 2),
        ]
        let deltas = SocketDeltaCalculator.deltas(previous: [7: ByteCounters(received: 5, sent: 0)], current: records)
        #expect(deltas[7] == nil, "编号不唯一时无法可靠比对，不计增量")
    }

    @Test("未绑定端口（端口 0）的 UDP 套接字不算监听")
    func unboundUDPIsNotListening() throws {
        var builder = PcbListBuilder()
        builder.socket(gencnt: 30, local: ("0.0.0.0", 0), remote: nil, pid: 1, rx: [0], tx: [0], tcpState: nil)
        let record = try #require(SocketTableParser.parse(builder.finish(), transport: .udp).first)
        #expect(record.local.port == nil)
        #expect(!record.isListening)
    }

    @Test("缓冲区过短或被截断时不崩溃")
    func truncated() {
        #expect(SocketTableParser.parse([], transport: .tcp).isEmpty)
        var builder = PcbListBuilder()
        builder.socket(gencnt: 1, local: ("1.2.3.4", 1), remote: ("5.6.7.8", 2), pid: 1, rx: [1], tx: [1], tcpState: 4)
        let bytes = builder.finish()
        #expect(SocketTableParser.parse(Array(bytes.prefix(bytes.count / 2)), transport: .tcp).isEmpty)
    }

    @Test("TCP 状态名称", arguments: [(0, "CLOSED"), (1, "LISTEN"), (4, "ESTABLISHED"), (10, "TIME_WAIT"), (99, "UNKNOWN")])
    func stateNames(value: Int32, name: String) {
        #expect(SocketTableParser.tcpStateName(value) == name)
    }
}
