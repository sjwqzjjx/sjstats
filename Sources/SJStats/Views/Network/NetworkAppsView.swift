import SJStatsCore
import SwiftUI

/// 面板“网络”页：按应用的实时网速。
struct NetworkAppsView: View {
    /// 网络页内容的总高度（概况区块 + 列表），与进程页保持一致。
    static let contentHeight: CGFloat = 520
    static let minimumListHeight: CGFloat = 240

    let store: MonitorStore
    let onOpenMonitor: () -> Void

    var body: some View {
        let snapshot = store.networkActivity
        let address = store.settings.preferences.showPublicIP ? store.publicAddress : nil
        let overviewHeight = NetworkOverviewSection.height(
            cardCount: store.networkOverview.interfaces.count,
            showsRealExit: address?.isProxied == true && address?.direct != nil
        )
        VStack(spacing: 10) {
            NetworkOverviewSection(store: store)
            HStack {
                Text(L("按应用（不含本机内部连接）")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(action: onOpenMonitor) {
                    GlyphLabel(title: L("网络监控"), glyph: .activity, size: 13)
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            VStack(spacing: 0) {
                header
                Divider()
                if snapshot.timestamp == .distantPast {
                    ProgressView().controlSize(.small).frame(maxHeight: .infinity)
                } else if snapshot.apps.isEmpty {
                    Text(L("暂无网络活动")).font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(snapshot.apps) { app in
                                NetworkAppRow(app: app)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(height: max(Self.minimumListHeight, Self.contentHeight - overviewHeight - 20))
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius)
                    .fill(Theme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.cardBorder)
            )
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(L("应用")).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 34)
            Text(L("下载")).frame(width: NetworkColumns.rate, alignment: .trailing)
            Text(L("上传")).frame(width: NetworkColumns.rate, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }
}

enum NetworkColumns {
    static let rate: CGFloat = 82
}

private struct NetworkAppRow: View {
    let app: AppTraffic

    var body: some View {
        HStack(spacing: 0) {
            ProcessIcon(path: app.identity.iconPath, appPid: app.identity.appPid, size: 24).padding(.trailing, 10)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(app.identity.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                    TunnelBadge(app: app)
                }
                Text(L("%@ 个连接 · 本次 %@", String(app.connections), Format.bytes(app.session.received + app.session.sent)))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(Format.rate(app.current.download))
                .foregroundStyle(app.current.download > 0 ? Theme.download : .secondary)
                .frame(width: NetworkColumns.rate, alignment: .trailing)
            Text(Format.rate(app.current.upload))
                .foregroundStyle(app.current.upload > 0 ? Theme.upload : .secondary)
                .frame(width: NetworkColumns.rate, alignment: .trailing)
        }
        .font(.system(size: 12).monospacedDigit())
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
