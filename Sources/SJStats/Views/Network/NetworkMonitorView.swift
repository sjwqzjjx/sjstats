import SJStatsCore
import SwiftUI

enum NetworkPage: String, CaseIterable, Identifiable {
    case apps, connections, ports, lan, topology

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apps: L("应用")
        case .connections: L("连接")
        case .ports: L("端口")
        case .lan: L("局域网")
        case .topology: L("拓扑")
        }
    }

    var glyph: Glyph {
        switch self {
        case .apps: .application
        case .connections: .connections
        case .ports: .ports
        case .lan: .lan
        case .topology: .topology
        }
    }
}

/// 网络监控窗口：侧边栏 + 页面。
struct NetworkMonitorView: View {
    let store: MonitorStore
    @State private var page: NetworkPage?

    init(store: MonitorStore, initialPage: NetworkPage = .apps) {
        self.store = store
        _page = State(initialValue: initialPage)
    }

    var body: some View {
        // 读取语言使视图在切换语言时整体重建。
        splitView.id(store.settings.resolvedLanguage)
    }

    private var splitView: some View {
        NavigationSplitView {
            List(NetworkPage.allCases, selection: $page) { item in
                GlyphLabel(title: item.title, glyph: item.glyph, size: 16).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .safeAreaInset(edge: .bottom) { SidebarStatus(snapshot: store.networkActivity) }
        } detail: {
            switch page ?? .apps {
            case .apps: NetworkAppsPage(snapshot: store.networkActivity)
            case .connections: NetworkConnectionsPage(snapshot: store.networkActivity)
            case .ports: NetworkPortsPage(snapshot: store.networkActivity)
            case .lan: LANPage(store: store)
            case .topology: TopologyPage(store: store)
            }
        }
    }
}

private struct SidebarStatus: View {
    let snapshot: NetworkActivitySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text(L("监控中")).font(.system(size: 11, weight: .medium))
            }
            if snapshot.timestamp != .distantPast {
                Text(L("更新于 %@", snapshot.timestamp.formatted(date: .omitted, time: .standard)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Text(L("%@ 个连接 · %@ 个监听", String(snapshot.activeConnections.count), String(snapshot.listeners.count)))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
}

/// 网络页面共用的文字。
enum NetworkText {
    static func scope(_ scope: AddressScope) -> String {
        switch scope {
        case .loopback: L("本机")
        case .local: L("局域网")
        case .public: L("公网")
        case .unspecified: L("任意")
        }
    }

    static func scopeColor(_ scope: AddressScope) -> Color {
        switch scope {
        case .loopback: .secondary
        case .local: .blue
        case .public: .orange
        case .unspecified: .secondary
        }
    }

    static func service(_ record: SocketRecord) -> String {
        guard let port = record.remote?.port ?? record.local.port else { return "—" }
        return PortService.name(port: port, transport: record.transport) ?? record.transport.rawValue
    }
}

/// 小号的范围标签。
struct ScopeBadge: View {
    let scope: AddressScope

    var body: some View {
        Text(NetworkText.scope(scope))
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(NetworkText.scopeColor(scope))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 4).fill(NetworkText.scopeColor(scope).opacity(0.12)))
    }
}
