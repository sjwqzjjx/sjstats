import CSocketTable
import Darwin
import Foundation

/// 解析内核套接字表（`net.inet.{tcp,udp}.pcblist_n`），与 netstat 使用同一数据源。
///
/// 缓冲区以 xinpgen 开头；随后每个套接字依次是 SOCKET、RCVBUF、SNDBUF、STATS、INPCB
///（TCP 再加 TCPCB）若干条记录，每条按 8 字节对齐；末尾再跟一个 xinpgen。
public enum SocketTableParser {
    public static func parse(_ bytes: [UInt8], transport: TransportProtocol) -> [SocketRecord] {
        bytes.withUnsafeBytes { parse($0, transport: transport) }
    }

    static func parse(_ raw: UnsafeRawBufferPointer, transport: TransportProtocol) -> [SocketRecord] {
        let generationSize = MemoryLayout<sj_xinpgen>.size
        guard raw.count >= generationSize else { return [] }
        let first = raw.loadUnaligned(as: sj_xinpgen.self)
        var offset = roundUp(Int(first.xig_len))
        var pending = PendingSocket()
        var records: [SocketRecord] = []

        while offset + MemoryLayout<sj_xgen_n>.size <= raw.count {
            let head = raw.loadUnaligned(fromByteOffset: offset, as: sj_xgen_n.self)
            let length = Int(head.xgn_len)
            // 末尾的 xinpgen 表示结束；越界说明缓冲区被截断。
            guard length > generationSize, offset + length <= raw.count else { break }
            pending.absorb(kind: Int32(head.xgn_kind), raw: raw, offset: offset, length: length)
            if let record = pending.complete(transport: transport) {
                records.append(record)
                pending = PendingSocket()
            }
            offset += roundUp(length)
        }
        return records
    }

    /// 与 netstat 的 ROUNDUP64 一致。
    static func roundUp(_ value: Int) -> Int {
        value > 0 ? (value + 7) & ~7 : 8
    }

    private static let tcpStates = [
        "CLOSED", "LISTEN", "SYN_SENT", "SYN_RECEIVED", "ESTABLISHED", "CLOSE_WAIT",
        "FIN_WAIT_1", "CLOSING", "LAST_ACK", "FIN_WAIT_2", "TIME_WAIT",
    ]

    public static func tcpStateName(_ value: Int32) -> String {
        tcpStates.indices.contains(Int(value)) ? tcpStates[Int(value)] : "UNKNOWN"
    }
}

/// 正在拼装的一个套接字。
///
/// 与 netstat 相同：集齐该协议需要的全部记录类型才算一个完整套接字，不依赖记录到达的顺序。
private struct PendingSocket {
    private static let udpKinds = SJ_XSO_SOCKET | SJ_XSO_RCVBUF | SJ_XSO_SNDBUF | SJ_XSO_STATS | SJ_XSO_INPCB
    private static let tcpKinds = udpKinds | SJ_XSO_TCPCB

    var socket: sj_xsocket_n?
    var stats: sj_xsockstat_n?
    var inpcb: sj_xinpcb_n?
    var tcpState: Int32?
    private var found: Int32 = 0

    mutating func absorb(kind: Int32, raw: UnsafeRawBufferPointer, offset: Int, length: Int) {
        func load<T>(_ type: T.Type) -> T? {
            length >= MemoryLayout<T>.size ? raw.loadUnaligned(fromByteOffset: offset, as: type) : nil
        }
        switch kind {
        case SJ_XSO_SOCKET: socket = load(sj_xsocket_n.self)
        case SJ_XSO_STATS: stats = load(sj_xsockstat_n.self)
        case SJ_XSO_INPCB: inpcb = load(sj_xinpcb_n.self)
        case SJ_XSO_TCPCB: tcpState = load(sj_xtcpcb_n_head.self)?.t_state
        case SJ_XSO_RCVBUF, SJ_XSO_SNDBUF: break
        default: return
        }
        found |= kind
    }

    func complete(transport: TransportProtocol) -> SocketRecord? {
        let required = transport == .tcp ? Self.tcpKinds : Self.udpKinds
        guard found & required == required, let socket, let inpcb, let stats else { return nil }
        if transport == .tcp && tcpState == nil { return nil }

        let isIPv4 = Int32(inpcb.inp_vflag) & SJ_INP_IPV4 != 0
        let local = Self.endpoint(inpcb: inpcb, local: true, ipv4: isIPv4)
        let remote = Self.endpoint(inpcb: inpcb, local: false, ipv4: isIPv4)
        let (rx, tx) = Self.totals(stats)
        let effective = socket.so_e_pid > 0 ? socket.so_e_pid : socket.so_last_pid
        return SocketRecord(
            id: Self.identifier(socket: socket, inpcb: inpcb),
            transport: transport,
            isIPv6: Int32(inpcb.inp_vflag) & SJ_INP_IPV6 != 0,
            local: local,
            remote: remote.host == "*" && remote.port == nil ? nil : remote,
            state: transport == .tcp ? tcpState.map(SocketTableParser.tcpStateName) : nil,
            rxBytes: rx,
            txBytes: tx,
            processName: "",
            pid: effective
        )
    }

    /// 优先用 so_gencnt（与 netstat 一致）。少数套接字的 so_gencnt 为 0，
    /// 此时改用 inpcb 代号（置最高位以免与正常编号冲突）；仍为 0 时退回内核对象句柄，
    /// 并混入两端端口，降低句柄被新连接复用后错配的概率。
    private static func identifier(socket: sj_xsocket_n, inpcb: sj_xinpcb_n) -> UInt64 {
        if socket.so_gencnt != 0 { return socket.so_gencnt }
        if inpcb.inp_gencnt != 0 { return inpcb.inp_gencnt | (1 << 63) }
        let ports = UInt64(inpcb.inp_lport) << 16 | UInt64(inpcb.inp_fport)
        return (socket.xso_so ^ (ports << 32)) | (1 << 62)
    }

    /// 各流量类别之和。
    private static func totals(_ stats: sj_xsockstat_n) -> (UInt64, UInt64) {
        var stats = stats
        return withUnsafeBytes(of: &stats.xst_tc_stats) { raw in
            raw.bindMemory(to: sj_data_stats.self).reduce((UInt64(0), UInt64(0))) { sum, item in
                (sum.0 &+ item.rxbytes, sum.1 &+ item.txbytes)
            }
        }
    }

    private static func endpoint(inpcb: sj_xinpcb_n, local: Bool, ipv4: Bool) -> Endpoint {
        var copy = inpcb
        let port = UInt16(bigEndian: local ? copy.inp_lport : copy.inp_fport)
        let host: String = if ipv4 {
            local
                ? format(&copy.inp_dependladdr.inp46_local.ia46_addr4, family: AF_INET)
                : format(&copy.inp_dependfaddr.inp46_foreign.ia46_addr4, family: AF_INET)
        } else {
            local
                ? format(&copy.inp_dependladdr.inp6_local, family: AF_INET6)
                : format(&copy.inp_dependfaddr.inp6_foreign, family: AF_INET6)
        }
        return Endpoint(host: host, port: port == 0 ? nil : port)
    }

    /// inet_ntop 格式化；全零地址返回 `*`。
    private static func format<T>(_ address: inout T, family: Int32) -> String {
        let isZero = withUnsafeBytes(of: &address) { $0.allSatisfy { $0 == 0 } }
        if isZero { return "*" }
        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let text = withUnsafePointer(to: &address) { pointer in
            inet_ntop(family, pointer, &buffer, socklen_t(buffer.count))
        }
        guard text != nil else { return "?" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// 进程内读取套接字表。
enum SocketTableReader {
    static func read(_ transport: TransportProtocol) -> [SocketRecord] {
        let name = transport == .tcp ? "net.inet.tcp.pcblist_n" : "net.inet.udp.pcblist_n"
        for _ in 0..<3 {
            var size = 0
            guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return [] }
            // 两次调用之间可能新增套接字，预留余量。
            size += size / 4
            var buffer = [UInt8](repeating: 0, count: size)
            guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { continue }
            return SocketTableParser.parse(Array(buffer.prefix(size)), transport: transport)
        }
        return []
    }
}
