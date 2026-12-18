import Charts
import SJStatsCore
import SwiftUI

/// 应用页：左侧应用列表，右侧详情（速率、累计、趋势、目的地）。
struct NetworkAppsPage: View {
    let snapshot: NetworkActivitySnapshot
    @State private var selection: String?
    @State private var query = ""
    @State private var showsSystem = true

    var body: some View {
        let apps = filteredApps
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    TextField(L("搜索应用"), text: $query).textFieldStyle(.roundedBorder)
                    Toggle(L("系统"), isOn: $showsSystem).toggleStyle(.checkbox)
                }
                .padding([.horizontal, .top], 10)
                List(apps, selection: $selection) { app in
                    AppListRow(app: app).tag(app.id)
                }
                .listStyle(.inset)
            }
            .frame(width: 320)
            Divider()
            Group {
                if let app = snapshot.apps.first(where: { $0.id == (selection ?? apps.first?.id) }) {
                    AppDetail(app: app, connections: connections(of: app))
                } else {
                    ContentUnavailableView(L("暂无网络活动"), systemImage: "network.slash")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(L("应用"))
    }

    private var filteredApps: [AppTraffic] {
        snapshot.apps.filter { app in
            (showsSystem || app.identity.category != .system)
                && (query.isEmpty || app.identity.name.localizedCaseInsensitiveContains(query))
        }
    }

    private func connections(of app: AppTraffic) -> [ConnectionInfo] {
        snapshot.activeConnections.filter { $0.app?.id == app.id }
    }
}

private struct AppListRow: View {
    let app: AppTraffic

    var body: some View {
        HStack(spacing: 8) {
            ProcessIcon(path: app.identity.iconPath, appPid: app.identity.appPid, size: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(app.identity.name).lineLimit(1)
                    if app.identity.category == .system { SystemBadge() }
                    TunnelBadge(app: app)
                }
                .font(.system(size: 12))
                Text("↓\(Format.compactRate(app.current.download))  ↑\(Format.compactRate(app.current.upload))")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(Format.bytes(app.session.received + app.session.sent))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// 经代理 / VPN 的应用与代理 / VPN 本身的标记：两者的流量有重叠，合计会多于网卡总量。
struct TunnelBadge: View {
    let app: AppTraffic

    var body: some View {
        if app.relaysTunnel {
            badge(L("代理出口"), help: L("代理或 VPN 进程：经它转发的其他应用流量也计入这里"))
        } else if app.usesTunnel {
            badge(L("经代理"), help: L("经代理或 VPN 转发，这部分流量也计入代理 / VPN 进程"))
        }
    }

    private func badge(_ title: String, help: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.12)))
            .foregroundStyle(Color.accentColor)
            .help(help)
            .fixedSize()
    }
}

struct SystemBadge: View {
    var body: some View {
        Text(L("系统"))
            .font(.system(size: 9, weight: .medium))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.track))
            .foregroundStyle(.secondary)
    }
}

private struct AppDetail: View {
    let app: AppTraffic
    let connections: [ConnectionInfo]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ProcessIcon(path: app.identity.iconPath, appPid: app.identity.appPid, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(app.identity.name).font(.system(size: 18, weight: .semibold))
                            if app.identity.category == .system { SystemBadge() }
                        }
                        Text("PID " + app.pids.map(String.init).joined(separator: ", "))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 10) {
                    StatTile(title: L("下载速率"), value: Format.rate(app.current.download), color: Theme.download)
                    StatTile(title: L("上传速率"), value: Format.rate(app.current.upload), color: Theme.upload)
                    StatTile(title: L("本次下载"), value: Format.bytes(app.session.received))
                    StatTile(title: L("本次上传"), value: Format.bytes(app.session.sent))
                    StatTile(title: L("活跃连接"), value: "\(app.connections)")
                }
                TrafficChart(history: app.history)
                DestinationTable(connections: connections)
            }
            .padding(18)
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// 最近若干次采样的上下行柱状图。
private struct TrafficChart: View {
    let history: [TrafficPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GlyphLabel(title: L("最近 %@ 次采样", String(NetworkActivityMonitor.historyLength)), glyph: .activity)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                LegendDot(color: Theme.download, title: L("下载"))
                LegendDot(color: Theme.upload, title: L("上传"))
            }
            Chart {
                ForEach(Array(history.enumerated()), id: \.offset) { index, point in
                    BarMark(x: .value(L("采样"), index), y: .value(L("速率"), point.download))
                        .foregroundStyle(Theme.download)
                    BarMark(x: .value(L("采样"), index), y: .value(L("速率"), point.upload))
                        .foregroundStyle(Theme.upload)
                }
            }
            .chartXScale(domain: -0.5...(Double(NetworkActivityMonitor.historyLength) - 0.5))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(Format.compactRate(value.as(Double.self) ?? 0)) }
                }
            }
            .frame(height: 160)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}

private struct LegendDot: View {
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

/// 该应用的连接目的地。
private struct DestinationTable: View {
    let connections: [ConnectionInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GlyphLabel(title: L("目的地"), glyph: .destination)
                .font(.system(size: 12, weight: .semibold))
            if connections.isEmpty {
                Text(L("当前没有活跃连接")).font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach([L("远端"), L("服务"), L("范围"), L("状态"), L("已收"), L("已发")], id: \.self) { title in
                            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(connections.sorted { $0.totalReceived > $1.totalReceived }) { item in
                        GridRow {
                            Text(item.remoteText).font(.system(size: 11).monospacedDigit()).lineLimit(1)
                            Text(NetworkText.service(item.record)).font(.system(size: 11))
                            ScopeBadge(scope: item.record.remote?.scope ?? .unspecified)
                            Text(item.stateText).font(.system(size: 10)).foregroundStyle(.secondary)
                            Text(Format.bytes(item.totalReceived)).font(.system(size: 11).monospacedDigit())
                            Text(Format.bytes(item.totalSent)).font(.system(size: 11).monospacedDigit())
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08)))
    }
}
