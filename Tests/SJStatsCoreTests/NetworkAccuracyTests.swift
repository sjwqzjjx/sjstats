import Foundation
import Testing
@testable import SJStatsCore

private func socket(
    _ id: UInt64, _ local: String, _ localPort: UInt16?, _ remote: String?, _ remotePort: UInt16?,
    state: String? = "ESTABLISHED", rx: UInt64 = 0, tx: UInt64 = 0, pid: Int32 = 1,
    transport: TransportProtocol = .tcp
) -> SocketRecord {
    SocketRecord(
        id: id, transport: transport, isIPv6: false,
        local: Endpoint(host: local, port: localPort),
        remote: remote.map { Endpoint(host: $0, port: remotePort) },
        state: transport == .tcp ? state : nil,
        rxBytes: rx, txBytes: tx, processName: "p\(pid)", pid: pid
    )
}

@Suite("代理 / VPN 连接识别")
struct TunnelClassifierTests {
    /// Clash TUN 模式：虚拟网卡 198.18.0.1/30。
    static let tun = [VirtualInterfaceAddress(name: "utun1024", address: "198.18.0.1", netmask: "255.255.255.252")]
    static let proxyPid: Int32 = 100
    static let appPid: Int32 = 200

    static var records: [SocketRecord] { [
        socket(1, "198.18.0.1", 49547, nil, nil, state: "LISTEN", pid: proxyPid),
        // 代理接受的被转发连接（远端同网段）
        socket(2, "198.18.0.1", 49547, "198.18.0.2", 23155, rx: 100, tx: 4_000, pid: proxyPid),
        // 代理经以太网的上游连接
        socket(3, "172.29.159.175", 53587, "47.239.14.176", 18500, rx: 4_000, tx: 100, pid: proxyPid),
        // 应用经 TUN 的连接（远端是虚拟地址）
        socket(4, "198.18.0.1", 53330, "198.18.1.68", 443, rx: 4_000, tx: 100, pid: appPid),
    ] }

    @Test("区分直连、经代理与代理内部转发")
    func classifies() {
        let classifier = TunnelClassifier(interfaces: Self.tun, records: Self.records)
        let routes = Self.records.map(classifier.route(of:))
        #expect(routes == [.tunnel, .relay, .direct, .tunnel])
    }

    @Test("经 VPN 进来的连接远端不在虚拟网段，不算内部转发")
    func vpnInbound() {
        let vpn = [VirtualInterfaceAddress(name: "utun4", address: "100.64.0.5", netmask: "255.255.255.255")]
        let records = [
            socket(1, "*", 22, nil, nil, state: "LISTEN", pid: 9),
            socket(2, "100.64.0.5", 22, "100.64.0.9", 51000, rx: 10, tx: 10, pid: 9),
        ]
        let classifier = TunnelClassifier(interfaces: vpn, records: records)
        #expect(classifier.route(of: records[1]) == .tunnel)
    }

    @Test("没有虚拟网卡时全部直连")
    func noTunnel() {
        let classifier = TunnelClassifier(interfaces: [], records: Self.records)
        #expect(!classifier.hasVirtualInterfaces)
        #expect(Self.records.allSatisfy { classifier.route(of: $0) == .direct })
    }

    @Test("按进程汇总时不计内部转发，并标记经代理与代理本身")
    func aggregates() {
        let records = Self.records
        let classifier = TunnelClassifier(interfaces: Self.tun, records: records)
        var routes: [UInt64: SocketRoute] = [:]
        for record in records { routes[record.id] = classifier.route(of: record) }
        let deltas = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.counters) })
        let perPid = TrafficAggregator.perPid(records: records, deltas: deltas, routes: routes)
        let proxy = perPid[Self.proxyPid]
        let app = perPid[Self.appPid]
        #expect(proxy?.delta == ByteCounters(received: 4_000, sent: 100))
        #expect(proxy?.connections == 1)
        #expect(proxy?.relaysTunnel == true && proxy?.usesTunnel == false)
        #expect(app?.delta == ByteCounters(received: 4_000, sent: 100))
        #expect(app?.usesTunnel == true && app?.relaysTunnel == false)
    }

    @Test("地址规范化：IPv4 映射与作用域后缀")
    func normalizes() {
        #expect(TunnelClassifier.normalized("::ffff:198.18.0.1") == "198.18.0.1")
        #expect(TunnelClassifier.normalized("FE80::1%utun3") == "fe80::1")
    }
}

@Suite("套接字接收字节校准")
struct ReceiveCalibrationTests {
    @Test("回环两端接收为发送的 2 倍时倍数为 2")
    func doubled() {
        let records = [
            socket(1, "127.0.0.1", 18765, "127.0.0.1", 56463, rx: 222, tx: 22_208_148),
            socket(2, "127.0.0.1", 56463, "127.0.0.1", 18765, rx: 43_390_328, tx: 85),
        ]
        #expect(ReceiveCounterCalibration.factor(records: records) == 2)
        #expect(records[1].dividingReceived(by: 2).rxBytes == 21_695_164)
        #expect(records[1].dividingReceived(by: 2).txBytes == 85)
    }

    @Test("计数正常时倍数为 1；UDP 同样适用")
    func normal() {
        let records = [
            socket(1, "127.0.0.1", 18767, "127.0.0.1", 18766, rx: 0, tx: 20_800_000, transport: .udp),
            socket(2, "127.0.0.1", 18766, "127.0.0.1", 18767, rx: 20_750_000, tx: 0, transport: .udp),
        ]
        #expect(ReceiveCounterCalibration.factor(records: records) == 1)
    }

    @Test("样本太少或没有成对的回环连接时不下结论")
    func insufficient() {
        let small = [
            socket(1, "127.0.0.1", 1000, "127.0.0.1", 2000, rx: 20, tx: 10),
            socket(2, "127.0.0.1", 2000, "127.0.0.1", 1000, rx: 20, tx: 10),
        ]
        #expect(ReceiveCounterCalibration.factor(records: small) == nil)
        let unpaired = [socket(1, "127.0.0.1", 1000, "127.0.0.1", 2000, rx: 9_000_000, tx: 9_000_000)]
        #expect(ReceiveCounterCalibration.factor(records: unpaired) == nil)
    }
}

@Suite("其他计量口径")
struct MeasurementScopeTests {
    @Test("磁盘映像等虚拟块设备不计入磁盘读写")
    func virtualDisk() {
        #expect(DiskDeviceFilter.isVirtual(protocolCharacteristics: ["Physical Interconnect": "Virtual Interface"]))
        #expect(!DiskDeviceFilter.isVirtual(protocolCharacteristics: ["Physical Interconnect": "Apple Fabric"]))
        #expect(!DiskDeviceFilter.isVirtual(protocolCharacteristics: nil))
    }

    @Test("菜单栏只请求显示项需要的传感器")
    func sensorDemand() {
        #expect(SensorDemand.forMenuBar([.cpu, .memory, .disk, .network]).isEmpty)
        #expect(SensorDemand.forMenuBar([.cpuTemperature, .fan]) == [.temperatures, .fans])
        #expect(SensorDemand.forMenuBar(MenuBarItem.allCases)
            == [.temperatures, .gpuUsage, .gpuTemperature, .fans, .battery])
    }

    @Test("直接从链路层地址读出的网卡名与 if_indextoname 一致")
    func interfaceNames() {
        let pairs = NetworkSampler.interfaceNamePairs()
        #expect(!pairs.isEmpty)
        for pair in pairs where pair.index != nil {
            #expect(pair.link == pair.index)
        }
    }
}
