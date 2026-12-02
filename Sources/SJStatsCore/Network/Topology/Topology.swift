import Foundation

public struct TopologyNode: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case app
        case thisMac
        case gateway
        case lanDevice
        case internetHost
        case others
    }

    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String?
    /// 累计字节（不含回环），用于连线粗细。
    public let weight: UInt64
    public let iconPath: String?
    public let appPid: Int32?
}

public struct TopologyEdge: Sendable, Equatable {
    public let from: String
    public let to: String
    public let weight: UInt64

    public init(from: String, to: String, weight: UInt64) {
        self.from = from
        self.to = to
        self.weight = weight
    }
}

/// 三列拓扑：左列应用 → 中间本机 → 右列目的地（网关、局域网设备、互联网主机）。
public struct TopologyGraph: Sendable, Equatable {
    public static let centerID = "this-mac"

    public let apps: [TopologyNode]
    public let destinations: [TopologyNode]
    public let edges: [TopologyEdge]

    public var maxWeight: UInt64 { edges.map(\.weight).max() ?? 0 }
}

public enum TopologyBuilder {
    /// 按套接字累计字节聚合（不含回环）。应用与目的地各取前 limit 个，
    /// 目的地超出时把其余合并为“其他 N 个”。
    public static func build(
        activity: NetworkActivitySnapshot,
        router: String?,
        names: [String: String],
        limit: Int
    ) -> TopologyGraph {
        let connections = activity.activeConnections.filter { !$0.record.isLoopback }
        var appWeights: [String: UInt64] = [:]
        var hostWeights: [String: UInt64] = [:]
        var hostConnections: [String: Int] = [:]
        var hostScopes: [String: AddressScope] = [:]
        for item in connections {
            let bytes = item.record.rxBytes + item.record.txBytes
            if let app = item.app { appWeights[app.id, default: 0] += bytes }
            guard let remote = item.record.remote else { continue }
            hostWeights[remote.host, default: 0] += bytes
            hostConnections[remote.host, default: 0] += 1
            hostScopes[remote.host] = remote.scope
        }

        let apps = activity.apps
            .filter { appWeights[$0.id] != nil }
            .sorted { (appWeights[$0.id] ?? 0, $1.identity.name) > (appWeights[$1.id] ?? 0, $0.identity.name) }
            .prefix(max(0, limit))
            .map { app in
                TopologyNode(
                    id: app.id, kind: .app, title: app.identity.name,
                    subtitle: L("%@ 个连接", String(app.connections)), weight: appWeights[app.id] ?? 0,
                    iconPath: app.identity.iconPath, appPid: app.identity.appPid
                )
            }

        let hosts = hostWeights.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        let shownCount = hosts.count > limit ? max(0, limit - 1) : hosts.count
        var destinations = hosts.prefix(shownCount).map { host, weight in
            TopologyNode(
                id: "dest:" + host,
                kind: host == router ? .gateway : (hostScopes[host] == .local ? .lanDevice : .internetHost),
                title: names[host] ?? host,
                subtitle: names[host] == nil ? nil : host,
                weight: weight, iconPath: nil, appPid: nil
            )
        }
        let rest = hosts.dropFirst(shownCount)
        if !rest.isEmpty {
            destinations.append(TopologyNode(
                id: "dest:others", kind: .others, title: L("其他 %@ 个", String(rest.count)),
                subtitle: nil, weight: rest.reduce(0) { $0 + $1.value }, iconPath: nil, appPid: nil
            ))
        }

        let edges = apps.map { TopologyEdge(from: $0.id, to: TopologyGraph.centerID, weight: $0.weight) }
            + destinations.map { TopologyEdge(from: TopologyGraph.centerID, to: $0.id, weight: $0.weight) }
        return TopologyGraph(apps: apps, destinations: destinations, edges: edges)
    }
}
