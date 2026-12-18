import SJStatsCore
import SwiftUI

/// 面板“网络”页顶部：已连接网卡卡片，以及“本机 → 路由器 → 公网”路径。
struct NetworkOverviewSection: View {
    static let cardHeight: CGFloat = 52
    static let pathHeight: CGFloat = 68
    static let realExitHeight: CGFloat = 30
    static let spacing: CGFloat = 8

    let store: MonitorStore

    /// 该区块占用的高度，供下方列表扣减，使面板总高度保持不变。
    static func height(cardCount: Int, showsRealExit: Bool) -> CGFloat {
        CGFloat(cardCount) * (cardHeight + spacing) + pathHeight + spacing
            + (showsRealExit ? realExitHeight + spacing : 0)
    }

    var body: some View {
        let overview = store.networkOverview
        let rates = Dictionary(
            (store.snapshot.network?.interfaces ?? []).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        VStack(spacing: Self.spacing) {
            ForEach(overview.interfaces) { interface in
                InterfaceCard(interface: interface, rate: rates[interface.bsdName])
                    .frame(height: Self.cardHeight)
            }
            let address = store.settings.preferences.showPublicIP ? store.publicAddress : nil
            PathRow(
                internalIP: overview.internalIP,
                router: overview.router,
                publicAddress: address,
                publicIPEnabled: store.settings.preferences.showPublicIP
            )
            .frame(height: Self.pathHeight)
            if let address, address.isProxied, let direct = address.direct {
                RealExitRow(location: direct, proxy: address.proxy)
                    .frame(height: Self.realExitHeight)
            }
        }
    }
}

private struct InterfaceCard: View {
    let interface: NetworkInterfaceInfo
    let rate: InterfaceRate?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: interface.kind == .wifi ? "wifi" : "cable.connector.horizontal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(interface.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if let speed = linkSpeedText {
                    Text(speed)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.track))
                }
            }
            HStack(spacing: 10) {
                RateText(glyph: .download, value: rate?.downloadPerSecond ?? 0, color: Theme.download)
                RateText(glyph: .upload, value: rate?.uploadPerSecond ?? 0, color: Theme.upload)
                Spacer(minLength: 4)
                Text(detailText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.cardBorder))
        .help("\(interface.bsdName) · \(interface.ipv4)")
        .accessibilityElement(children: .combine)
    }

    /// Wi-Fi 用发送速率，有线网卡用链路速率。
    private var linkSpeedText: String? {
        if let wifiRate = interface.wifiRate { return Format.linkSpeed(UInt64(wifiRate * 1_000_000)) }
        return rate?.linkSpeed.map(Format.linkSpeed)
    }

    private var detailText: String {
        switch interface.kind {
        case .wifi: interface.wifiBand ?? "Wi-Fi"
        case .ethernet: L("以太网")
        case .cellular: L("蜂窝网络")
        case .other: interface.bsdName
        }
    }
}

private struct RateText: View {
    let glyph: Glyph
    let value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 3) {
            GlyphImage(glyph: glyph, size: 11).foregroundStyle(color)
            Text(Format.rate(value)).font(.system(size: 11).monospacedDigit())
        }
    }
}

/// 本机 → 路由器 → 公网。
private struct PathRow: View {
    let internalIP: String?
    let router: String?
    let publicAddress: PublicAddressReport?
    let publicIPEnabled: Bool

    var body: some View {
        HStack(spacing: 4) {
            PathNode(symbol: "desktopcomputer", title: L("本机"), value: internalIP ?? "—", tint: .blue)
            Chevron()
            PathNode(symbol: "wifi.router", title: L("路由器"), value: router ?? "—", tint: .gray)
            Chevron()
            PathNode(
                symbol: "globe",
                title: publicAddress?.isProxied == true ? L("代理出口") : L("公网"),
                value: publicIPEnabled ? (publicAddress?.visible.ip ?? L("查询中…")) : L("已关闭"),
                detail: publicAddress?.visible.shortSummary(),
                tint: .teal
            )
            .help(publicAddress?.visible.detailText() ?? "")
        }
    }
}

private struct PathNode: View {
    let symbol: String
    let title: String
    let value: String
    var detail: String?
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(tint)
            Text(title).font(.system(size: 10, weight: .semibold))
            Text(value)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .textSelection(.enabled)
            if let detail {
                Text(detail)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 9).fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
    }
}

/// 开启代理时绕过代理查到的真实出口。
private struct RealExitRow: View {
    let location: IPLocation
    let proxy: ProxyKind?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "house").font(.system(size: 11)).foregroundStyle(.green)
            Text(L("真实出口")).font(.system(size: 10, weight: .semibold))
            Text(location.ip)
                .font(.system(size: 10).monospacedDigit())
                .textSelection(.enabled)
            Text(location.shortSummary() ?? "")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if let proxy {
                Text(proxy == .tunnel ? "TUN / VPN" : L("系统代理"))
                    .font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Theme.track))
            }
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.green.opacity(0.1)))
        .help(location.detailText() + "\n" + L("绕过代理直连查询"))
        .accessibilityElement(children: .combine)
    }
}

private struct Chevron: View {
    var body: some View {
        GlyphImage(glyph: .chevronRight, size: 10).foregroundStyle(.tertiary)
    }
}
