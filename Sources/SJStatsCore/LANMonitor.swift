import Foundation

/// 局域网设备与主机名。读取 ARP 表、本机网络信息，并反查设备与拓扑中远端主机的名称。
public actor LANMonitor {
    /// 扫描只在网段不大于此数量的地址时进行，避免对大网段造成负担。
    public static let maxScanTargets = 1_024
    /// 拓扑中需要反查名称的远端主机数量上限。
    static let maxResolvedRemoteHosts = 16

    private let resolver = HostNameResolver()

    public init() {}

    public func sample(activity: NetworkActivitySnapshot) async -> LANSnapshot {
        let network = LocalNetworkReader.read()
        let arp = ARPTableReader.read()
        let names = Task.isCancelled ? [:] : await resolveNames(arp: arp, network: network, activity: activity)
        let devices = LANDeviceBuilder.devices(
            arp: arp, network: network, names: names, connections: activity.connections
        )
        return LANSnapshot(timestamp: Date(), network: network, devices: devices, names: names)
    }

    /// 向当前网段发送探测包；网段过大或读不到网络信息时返回 false。
    public func scan() -> Bool {
        guard let network = LocalNetworkReader.read(),
              let targets = network.subnet?.scanTargets(excluding: network.address, limit: Self.maxScanTargets)
        else { return false }
        LANScanner.probe(targets)
        return true
    }

    private func resolveNames(
        arp: [ARPEntry],
        network: LocalNetworkInfo?,
        activity: NetworkActivitySnapshot
    ) async -> [String: String] {
        let lanAddresses = arp.filter { $0.mac != nil }.map(\.ip) + [network?.address].compactMap { $0 }
        var bytesByHost: [String: UInt64] = [:]
        for item in activity.activeConnections where !item.record.isLoopback {
            guard let host = item.record.remote?.host else { continue }
            bytesByHost[host, default: 0] += item.record.rxBytes + item.record.txBytes
        }
        let topRemote = bytesByHost.sorted { $0.value > $1.value }.prefix(Self.maxResolvedRemoteHosts).map(\.key)
        await resolver.resolve(Array(Set(lanAddresses + topRemote)))
        return await resolver.names
    }
}
