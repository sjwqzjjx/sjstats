import SJStatsCore
import Charts
import SwiftUI

/// 统一的卡片容器。
struct Card<Accessory: View, Content: View>: View {
    let title: String
    let glyph: Glyph
    let tint: Color
    var fillsHeight = false
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GlyphLabel(title: title, glyph: glyph)
                    .labelStyle(TintedIconLabelStyle(tint: tint))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                accessory()
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            content()
        }
        .padding(Theme.cardPadding)
        // fillsHeight 仅用于并排卡片：在定高的行内撑满，实现等高。
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .fill(Theme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cardRadius)
                .strokeBorder(Theme.cardBorder)
        )
    }
}

extension Card where Accessory == EmptyView {
    init(
        title: String,
        glyph: Glyph,
        tint: Color,
        fillsHeight: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title, glyph: glyph, tint: tint, fillsHeight: fillsHeight,
            accessory: { EmptyView() }, content: content
        )
    }
}

private struct TintedIconLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

/// 带圆点的“名称 — 数值”行。
struct LegendRow: View {
    let color: Color?
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            if let color {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).monospacedDigit()
        }
        .font(.system(size: 11))
    }
}

/// 一条或多条折线的迷你趋势图。
struct Sparkline: View {
    struct Series: Identifiable {
        let id: String
        let values: [Double]
        let color: Color
    }

    let series: [Series]
    /// 为 nil 时自动按数据最大值缩放。
    let upperBound: Double?

    var body: some View {
        Chart {
            ForEach(series) { line in
                // 最新数据贴右侧，历史不足时曲线从右向左延伸。
                let offset = MonitorStore.historyLength - line.values.count
                ForEach(Array(line.values.enumerated()), id: \.offset) { index, value in
                    LineMark(
                        x: .value(L("时间"), index + offset),
                        y: .value(L("数值"), value),
                        series: .value(L("序列"), line.id)
                    )
                    .foregroundStyle(line.color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                    .interpolationMethod(.monotone)
                }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXScale(domain: 0...(MonitorStore.historyLength - 1))
        .chartYScale(domain: 0...yMax)
        .accessibilityHidden(true)
    }

    private var yMax: Double {
        if let upperBound { return upperBound }
        let peak = series.flatMap(\.values).max() ?? 0
        return max(peak * 1.15, 1_024)
    }
}

/// 按比例分段的横条。
struct SegmentedBar: View {
    struct Segment: Identifiable {
        let id: String
        let ratio: Double
        let color: Color
    }

    let segments: [Segment]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 1) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: max(0, proxy.size.width * min(segment.ratio, 1)))
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.track)
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
