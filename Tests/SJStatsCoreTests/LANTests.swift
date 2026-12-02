import Darwin
import Foundation
import Testing
@testable import SJStatsCore

/// 按内核格式拼一条 ARP 路由消息：rt_msghdr + sockaddr_inarp + sockaddr_dl。
private func arpMessage(ip: String, mac: [UInt8]?, index: UInt16 = 4, permanent: Bool = false) -> [UInt8] {
    var sin = sockaddr_inarp()
    sin.sin_len = UInt8(MemoryLayout<sockaddr_inarp>.size)
    sin.sin_family = sa_family_t(AF_INET)
    inet_pton(AF_INET, ip, &sin.sin_addr)

    var sdl = sockaddr_dl()
    sdl.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
    sdl.sdl_family = sa_family_t(AF_LINK)
    sdl.sdl_index = index
    sdl.sdl_nlen = 0
    sdl.sdl_alen = UInt8(mac?.count ?? 0)
    withUnsafeMutableBytes(of: &sdl.sdl_data) { raw in
        for (offset, byte) in (mac ?? []).enumerated() { raw[offset] = UInt8(bitPattern: Int8(bitPattern: byte)) }
    }

    var header = rt_msghdr()
    header.rtm_msglen = UInt16(MemoryLayout<rt_msghdr>.size + 16 + MemoryLayout<sockaddr_dl>.size)
    header.rtm_version = UInt8(RTM_VERSION)
    header.rtm_type = UInt8(RTM_GET)
    header.rtm_flags = RTF_LLINFO
    header.rtm_rmx.rmx_expire = permanent ? 0 : 1_700_000_000
    return withUnsafeBytes(of: header) { Array($0) } + withUnsafeBytes(of: sin) { Array($0) }
        + withUnsafeBytes(of: sdl) { Array($0) }
}

@Suite("ARP 表解析")
struct ARPTableParserTests {
    @Test("解析 IP、MAC 与网卡序号；未解析的项 MAC 为 nil")
    func parse() {
        let bytes = arpMessage(ip: "172.29.159.1", mac: [0xA4, 0x2B, 0xB0, 0x01, 0x02, 0x03])
            + arpMessage(ip: "172.29.159.20", mac: nil)
            + arpMessage(ip: "224.0.0.251", mac: [1, 0, 0x5E, 0, 0, 0xFB], permanent: true)
        let entries = ARPTableParser.parse(bytes)
        #expect(entries.count == 3)
        #expect(entries[0] == ARPEntry(ip: "172.29.159.1", mac: "a4:2b:b0:01:02:03", interfaceIndex: 4, isPermanent: false))
        #expect(entries[1].mac == nil)
        #expect(entries[2].isPermanent)
    }

    @Test("缓冲区截断时不崩溃")
    func truncated() {
        let bytes = arpMessage(ip: "10.0.0.1", mac: [1, 2, 3, 4, 5, 6])
        #expect(ARPTableParser.parse(Array(bytes.prefix(50))).isEmpty)
        #expect(ARPTableParser.parse([]).isEmpty)
    }
}

@Suite("MAC 与子网")
struct AddressingTests {
    @Test("随机（本地管理）MAC：首字节第二位为 2、6、A、E", arguments: [
        ("a6:11:22:33:44:55", true), ("02:00:00:00:00:01", true), ("ae:00:00:00:00:01", true),
        ("a4:2b:b0:01:02:03", false), ("00:1b:63:00:00:00", false),
    ])
    func randomized(mac: String, expected: Bool) {
        #expect(MACAddress.isRandomized(mac) == expected)
    }

    @Test("子网：前缀长度、包含关系、广播地址")
    func subnet() throws {
        let subnet = try #require(IPv4Subnet(address: "172.29.159.175", netmask: "255.255.255.0"))
        #expect(subnet.prefixLength == 24)
        #expect(subnet.contains("172.29.159.1"))
        #expect(!subnet.contains("172.29.160.1"))
        #expect(subnet.isBroadcast("172.29.159.255"))
        #expect(subnet.description == "172.29.159.0/24")
    }

    @Test("扫描地址列表：排除网络号、广播与本机；网段过大时拒绝")
    func scanTargets() throws {
        let small = try #require(IPv4Subnet(address: "192.168.1.10", netmask: "255.255.255.0"))
        let hosts = try #require(small.scanTargets(excluding: "192.168.1.10", limit: 1_024))
        #expect(hosts.count == 253)
        #expect(hosts.first == "192.168.1.1")
        #expect(!hosts.contains("192.168.1.255"))
        let large = try #require(IPv4Subnet(address: "10.0.0.2", netmask: "255.255.0.0"))
        #expect(large.scanTargets(excluding: nil, limit: 1_024) == nil)
        #expect(IPv4Subnet(address: "bad", netmask: "255.255.255.0") == nil)
    }
}

@Suite("局域网设备汇总")
struct LANDeviceBuilderTests {
    private let network = LocalNetworkInfo(
        interfaceName: "en0", address: "192.168.1.10", netmask: "255.255.255.0", router: "192.168.1.1"
    )

    private func connection(to host: String, rx: UInt64, tx: UInt64) -> ConnectionInfo {
        ConnectionInfo(
            record: SocketRecord(
                id: UInt64(host.hashValue.magnitude), transport: .tcp, isIPv6: false,
                local: Endpoint(host: "192.168.1.10", port: 50000), remote: Endpoint(host: host, port: 445),
                state: "ESTABLISHED", rxBytes: rx, txBytes: tx, processName: "x", pid: 1
            ),
            app: nil,
            rate: .zero
        )
    }

    @Test("过滤组播、广播、未解析与网段外的项；网关与本机排前；汇总流量")
    func build() {
        let arp = [
            ARPEntry(ip: "192.168.1.30", mac: "a6:00:00:00:00:30", interfaceIndex: 4, isPermanent: false),
            ARPEntry(ip: "192.168.1.1", mac: "a4:2b:b0:00:00:01", interfaceIndex: 4, isPermanent: false),
            ARPEntry(ip: "192.168.1.20", mac: "00:1b:63:00:00:20", interfaceIndex: 4, isPermanent: false),
            ARPEntry(ip: "192.168.1.40", mac: nil, interfaceIndex: 4, isPermanent: false),
            ARPEntry(ip: "192.168.1.255", mac: "ff:ff:ff:ff:ff:ff", interfaceIndex: 4, isPermanent: true),
            ARPEntry(ip: "224.0.0.251", mac: "01:00:5e:00:00:fb", interfaceIndex: 4, isPermanent: true),
            ARPEntry(ip: "10.9.9.9", mac: "00:00:00:00:00:09", interfaceIndex: 7, isPermanent: false),
        ]
        let devices = LANDeviceBuilder.devices(
            arp: arp, network: network, names: ["192.168.1.20": "nas.local"],
            connections: [connection(to: "192.168.1.20", rx: 900, tx: 100), connection(to: "192.168.1.20", rx: 1, tx: 1)]
        )
        #expect(devices.map(\.ip) == ["192.168.1.1", "192.168.1.10", "192.168.1.20", "192.168.1.30"])
        #expect(devices[0].isGateway)
        #expect(devices[1].isThisMac)
        #expect(devices[2].hostName == "nas.local")
        #expect(devices[2].connections == 2)
        #expect(devices[2].received == 901)
        #expect(devices[3].isRandomMAC)
    }
}

@Suite("拓扑构建")
struct TopologyBuilderTests {
    private func app(_ id: String, session: UInt64) -> AppTraffic {
        AppTraffic(
            identity: AppIdentity(group: ProcessGroup(
                id: id, name: id, bundlePath: nil, category: .app,
                processes: [ProcessEntry(key: ProcessKey(pid: 1, startTime: 0), name: id, path: nil,
                                         cpu: nil, memory: nil, isCurrentUser: true)],
                appPid: nil
            )),
            pids: [1], current: .zero, session: ByteCounters(received: session, sent: 0), connections: 1, history: []
        )
    }

    private func connection(app: String, host: String, bytes: UInt64, loopback: Bool = false) -> ConnectionInfo {
        let identity = AppIdentity(group: ProcessGroup(id: app, name: app, bundlePath: nil, category: .app,
                                                        processes: [], appPid: nil))
        return ConnectionInfo(
            record: SocketRecord(
                id: UInt64.random(in: 1...UInt64.max), transport: .tcp, isIPv6: false,
                local: Endpoint(host: loopback ? "127.0.0.1" : "192.168.1.10", port: 50000),
                remote: Endpoint(host: loopback ? "127.0.0.1" : host, port: 443),
                state: "ESTABLISHED", rxBytes: bytes, txBytes: 0, processName: app, pid: 1
            ),
            app: identity,
            rate: .zero
        )
    }

    @Test("按目的地主机聚合流量，区分网关、局域网与互联网；超出上限的合并为“其他”")
    func build() throws {
        let activity = NetworkActivitySnapshot(
            timestamp: .distantPast,
            apps: [app("Chrome", session: 500), app("WeChat", session: 300), app("Idle", session: 0)],
            connections: [
                connection(app: "Chrome", host: "8.8.8.8", bytes: 400),
                connection(app: "Chrome", host: "8.8.8.8", bytes: 100),
                connection(app: "WeChat", host: "1.1.1.1", bytes: 300),
                connection(app: "WeChat", host: "192.168.1.1", bytes: 50),
                connection(app: "WeChat", host: "192.168.1.20", bytes: 20),
                connection(app: "Chrome", host: "9.9.9.9", bytes: 5),
                connection(app: "Chrome", host: "127.0.0.1", bytes: 9_999, loopback: true),
            ]
        )
        let graph = TopologyBuilder.build(
            activity: activity, router: "192.168.1.1", names: ["8.8.8.8": "dns.google"], limit: 4
        )
        #expect(graph.apps.map(\.title) == ["Chrome", "WeChat"], "没有连接的应用不显示")
        #expect(graph.destinations.map(\.title) == ["dns.google", "1.1.1.1", "192.168.1.1", "其他 2 个"])
        #expect(graph.destinations.map(\.kind) == [.internetHost, .internetHost, .gateway, .others])
        let others = try #require(graph.destinations.last)
        #expect(others.weight == 25)
        #expect(graph.edges.contains(TopologyEdge(from: "Chrome", to: TopologyGraph.centerID, weight: 505)))
        #expect(graph.edges.contains(TopologyEdge(from: TopologyGraph.centerID, to: "dest:8.8.8.8", weight: 500)))
    }

    @Test("没有任何连接时只有中心节点")
    func empty() {
        let graph = TopologyBuilder.build(activity: .empty, router: nil, names: [:], limit: 8)
        #expect(graph.apps.isEmpty)
        #expect(graph.destinations.isEmpty)
        #expect(graph.edges.isEmpty)
    }
}
