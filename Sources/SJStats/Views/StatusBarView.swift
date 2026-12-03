import SJStatsCore
import SwiftUI

/// 菜单栏上要显示的内容，用于判断是否需要重新渲染。
struct StatusBarContent: Equatable {
    struct Metric: Equatable, Identifiable {
        let id: String
        let value: String
        let label: String
        /// 使用率与温度合并时需要更宽的格子。
        let isWide: Bool
    }

    let metrics: [Metric]
    /// nil 表示不显示网速段。
    let network: (upload: String, download: String)?

    /// `battery` 默认取快照里的电池读数；导出模式可传入演示读数。没有电池时不显示电池段。
    init(snapshot: SystemSnapshot, items: [MenuBarItem], battery: BatteryReading?? = nil) {
        let sensors = snapshot.sensors
        let chips = [
            Self.chip(
                "CPU",
                usage: items.contains(.cpu) ? Self.percent(snapshot.cpu?.total) : nil,
                temperature: items.contains(.cpuTemperature) ? Self.degrees(sensors.cpuTemperature) : nil
            ),
            Self.chip(
                "GPU",
                usage: items.contains(.gpu) ? Self.percent(sensors.gpuUsage) : nil,
                temperature: items.contains(.gpuTemperature) ? Self.degrees(sensors.gpuTemperature) : nil
            ),
        ]
        let memory = items.contains(.memory)
            ? Metric(id: "MEM", value: snapshot.memory?.usedPercentText ?? "--", label: "MEM", isWide: false)
            : nil
        let disk = items.contains(.disk)
            ? Metric(id: "SSD", value: Self.percent(snapshot.disk?.usedRatio), label: "SSD", isWide: false)
            : nil
        let fans = sensors.fans
        let fan = items.contains(.fan)
            ? Metric(
                id: "FAN",
                value: fans.isEmpty ? "--" : Format.rpm(fans.map(\.rpm).reduce(0, +) / Double(fans.count)),
                label: "FAN",
                isWide: false
            )
            : nil
        let batteryReading = battery ?? sensors.battery
        let batteryMetric = items.contains(.battery)
            ? batteryReading.map {
                Metric(id: "BAT", value: Format.percent($0.level), label: $0.isCharging ? "CHG" : "BAT", isWide: false)
            }
            : nil
        metrics = (chips + [memory, disk, fan, batteryMetric]).compactMap { $0 }
        network = items.contains(.network)
            ? (Format.compactRate(snapshot.network?.uploadPerSecond ?? 0),
               Format.compactRate(snapshot.network?.downloadPerSecond ?? 0))
            : nil
    }

    static func == (lhs: StatusBarContent, rhs: StatusBarContent) -> Bool {
        lhs.metrics == rhs.metrics
            && lhs.network?.upload == rhs.network?.upload
            && lhs.network?.download == rhs.network?.download
    }

    static let placeholder = StatusBarContent(snapshot: .empty, items: Preferences.default.menuBarItems)

    var accessibilityText: String {
        var parts = metrics.map { "\($0.label) \($0.value)" }
        if let network { parts.append(L("上传 %@，下载 %@", network.upload, network.download)) }
        return parts.joined(separator: "，")
    }

    /// 同一芯片的使用率与温度合并为一格，例如 `15% 34°`。
    private static func chip(_ label: String, usage: String?, temperature: String?) -> Metric? {
        let parts = [usage, temperature].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        return Metric(id: label, value: parts.joined(separator: " "), label: label, isWide: parts.count > 1)
    }

    private static func percent(_ ratio: Double?) -> String {
        ratio.map(Format.percent) ?? "--"
    }

    private static func degrees(_ celsius: Double?) -> String {
        celsius.map { "\(Int($0.rounded()))°" } ?? "--"
    }
}

/// 菜单栏条目：CPU｜GPU｜MEM｜SSD｜↑↓网速。
/// 以模板图片渲染，只使用黑色与透明度，由系统按菜单栏外观着色；不画背景，
/// 点击时的高亮由状态栏按钮负责。
struct StatusBarView: View {
    static let height: CGFloat = 22

    let content: StatusBarContent

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(content.metrics.enumerated()), id: \.element.id) { index, metric in
                if index > 0 { SegmentDivider() }
                MetricSegment(metric: metric)
            }
            if let network = content.network {
                if !content.metrics.isEmpty { SegmentDivider() }
                NetworkSegment(upload: network.upload, download: network.download)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: Self.height)
        .foregroundStyle(Color.black)
    }
}

private struct MetricSegment: View {
    let metric: StatusBarContent.Metric

    var body: some View {
        VStack(spacing: -2) {
            Text(metric.value)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
            Text(metric.label)
                .font(.system(size: 7, weight: .medium))
                .opacity(0.75)
        }
        .lineLimit(1)
        // 风扇转速可达 4 位数、电量可达 100%，单独加宽。
        .frame(width: metric.isWide ? 58 : (metric.id == "FAN" || metric.id == "BAT" ? 36 : 32))
    }
}

private struct NetworkSegment: View {
    let upload: String
    let download: String

    var body: some View {
        VStack(alignment: .leading, spacing: -1) {
            Text("↑ " + upload)
            Text("↓ " + download)
        }
        .font(.system(size: 9, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .frame(width: 58, alignment: .leading)
        .padding(.leading, 4)
    }
}

private struct SegmentDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.black.opacity(0.3))
            .frame(width: 1, height: 12)
            .padding(.horizontal, 2)
    }
}
