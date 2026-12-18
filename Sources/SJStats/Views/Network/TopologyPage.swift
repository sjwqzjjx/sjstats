import AppKit
import SJStatsCore
import SwiftUI

/// 拓扑页：应用 → 本机 → 目的地，线宽表示流量。
struct TopologyPage: View {
    static let nodeLimit = 10

    let store: MonitorStore

    var body: some View {
        let graph = TopologyBuilder.build(
            activity: store.networkActivity,
            router: store.lanSnapshot.network?.router,
            names: store.lanSnapshot.names,
            limit: Self.nodeLimit
        )
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Text(L("按连接累计流量（不含本机内部连接）")).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                LegendDot(color: TopologyStyle.color(.gateway), title: L("网关"))
                LegendDot(color: TopologyStyle.color(.lanDevice), title: L("局域网"))
                LegendDot(color: TopologyStyle.color(.internetHost), title: L("互联网"))
            }
            .padding(14)
            Divider()
            if graph.apps.isEmpty && graph.destinations.isEmpty {
                ContentUnavailableView(L("暂无网络活动"), systemImage: "point.3.connected.trianglepath.dotted")
            } else {
                TopologyCanvas(graph: graph).padding(20)
            }
        }
        .navigationTitle(L("拓扑"))
    }
}

enum TopologyStyle {
    static let nodeSize = CGSize(width: 200, height: 46)
    static let centerWidth: CGFloat = 150

    static func color(_ kind: TopologyNode.Kind) -> Color {
        switch kind {
        case .app: .accentColor
        case .thisMac: .primary
        case .gateway: .blue
        case .lanDevice: .teal
        case .internetHost: .orange
        case .others: .secondary
        }
    }

    static func glyph(_ kind: TopologyNode.Kind) -> Glyph {
        switch kind {
        case .gateway, .lanDevice: .lan
        case .internetHost: .network
        case .others: .more
        case .app, .thisMac: .application
        }
    }
}

private struct TopologyCanvas: View {
    let graph: TopologyGraph

    var body: some View {
        GeometryReader { proxy in
            let layout = Layout(graph: graph, size: proxy.size)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for edge in graph.edges {
                        guard let from = layout.positions[edge.from], let to = layout.positions[edge.to] else { continue }
                        // 连线接到节点边缘：中心节点比两侧节点窄。
                        let start = CGPoint(x: from.x + layout.halfWidth(edge.from), y: from.y)
                        let end = CGPoint(x: to.x - layout.halfWidth(edge.to), y: to.y)
                        var path = Path()
                        path.move(to: start)
                        let control = (end.x - start.x) / 2
                        path.addCurve(
                            to: end,
                            control1: CGPoint(x: start.x + control, y: start.y),
                            control2: CGPoint(x: end.x - control, y: end.y)
                        )
                        let kind = layout.kinds[edge.to == TopologyGraph.centerID ? edge.from : edge.to] ?? .others
                        context.stroke(
                            path,
                            with: .color(TopologyStyle.color(kind).opacity(0.45)),
                            style: StrokeStyle(lineWidth: layout.lineWidth(edge.weight), lineCap: .round)
                        )
                    }
                }
                ForEach(graph.apps + graph.destinations) { node in
                    if let point = layout.positions[node.id] {
                        NodeView(node: node, height: layout.nodeHeight).position(point)
                    }
                }
                if let center = layout.positions[TopologyGraph.centerID] {
                    CenterNode().position(center)
                }
            }
        }
    }

    /// 三列布局：左列应用、中间本机、右列目的地，各列纵向均分。
    private struct Layout {
        let positions: [String: CGPoint]
        let kinds: [String: TopologyNode.Kind]
        let maxWeight: UInt64
        /// 节点高度随纵向间距收缩，节点多或窗口矮时不重叠。
        let nodeHeight: CGFloat

        init(graph: TopologyGraph, size: CGSize) {
            func column(_ nodes: [TopologyNode], x: CGFloat) -> [(String, CGPoint)] {
                let spacing = size.height / CGFloat(nodes.count + 1)
                return nodes.enumerated().map { index, node in
                    (node.id, CGPoint(x: x, y: spacing * CGFloat(index + 1)))
                }
            }
            let half = TopologyStyle.nodeSize.width / 2
            var positions = Dictionary(uniqueKeysWithValues:
                column(graph.apps, x: half) + column(graph.destinations, x: size.width - half))
            positions[TopologyGraph.centerID] = CGPoint(x: size.width / 2, y: size.height / 2)
            self.positions = positions
            kinds = Dictionary(uniqueKeysWithValues: (graph.apps + graph.destinations).map { ($0.id, $0.kind) })
            maxWeight = graph.maxWeight
            let crowded = max(graph.apps.count, graph.destinations.count)
            let spacing = size.height / CGFloat(crowded + 1)
            nodeHeight = min(TopologyStyle.nodeSize.height, max(22, spacing - 4))
        }

        func halfWidth(_ id: String) -> CGFloat {
            (id == TopologyGraph.centerID ? TopologyStyle.centerWidth : TopologyStyle.nodeSize.width) / 2
        }

        /// 对数缩放：1–8 点。
        func lineWidth(_ weight: UInt64) -> CGFloat {
            guard maxWeight > 0 else { return 1 }
            return 1 + 7 * CGFloat(log(1 + Double(weight)) / log(1 + Double(maxWeight)))
        }
    }
}

private struct NodeView: View {
    static let minimumHeightForSubtitle: CGFloat = 38

    let node: TopologyNode
    let height: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            if node.kind == .app {
                ProcessIcon(path: node.iconPath, appPid: node.appPid, size: 24)
            } else {
                GlyphImage(glyph: TopologyStyle.glyph(node.kind), size: 18)
                    .foregroundStyle(TopologyStyle.color(node.kind))
                    .frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(node.title).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                if height >= Self.minimumHeightForSubtitle {
                    Text([node.subtitle, Format.bytes(node.weight)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(width: TopologyStyle.nodeSize.width, height: height)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(TopologyStyle.color(node.kind).opacity(0.35)))
        .help(node.subtitle.map { "\(node.title)\n\($0)" } ?? node.title)
    }
}

private struct CenterNode: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSImage(named: NSImage.computerName) ?? NSImage())
                .resizable()
                .frame(width: 56, height: 56)
            Text(Host.current().localizedName ?? L("本机"))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .padding(12)
        .frame(width: TopologyStyle.centerWidth)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1.5))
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
