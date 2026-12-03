import SJStatsCore
import SwiftUI

/// 面板“电池”页（只在带电池的 Mac 上显示）：电量与充电状态、健康度、实时读数。
struct BatteryView: View {
    let store: MonitorStore

    var body: some View {
        Group {
            if let battery = store.batteryDetails {
                VStack(spacing: 10) {
                    BatteryStatusCard(battery: battery)
                    BatteryHealthCard(battery: battery)
                    BatteryLiveCard(battery: battery)
                }
            } else {
                // 只有带电池的 Mac 才显示这一页，这里只是首次读取前的占位。
                Card(title: L("电池"), glyph: .battery, tint: .green) {
                    Text(L("读取中…")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { store.setBatteryMonitoring(true) }
        .onDisappear { store.setBatteryMonitoring(false) }
    }
}

private enum BatteryText {
    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? L("%@ 小时 %@ 分钟", String(minutes / 60), String(minutes % 60)) : L("%@ 分钟", String(minutes))
    }

    static func levelColor(_ level: Double) -> Color {
        level <= 0.1 ? .red : (level <= 0.2 ? .orange : .green)
    }
}

private struct BatteryStatusCard: View {
    let battery: BatteryDetails

    var body: some View {
        Card(title: L("电量"), glyph: .battery, tint: .green) {
            Text(stateText)
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Format.percent(battery.level))
                    .font(.system(size: 30, weight: .semibold).monospacedDigit())
                VStack(alignment: .leading, spacing: 2) {
                    Text(timeText).font(.system(size: 12, weight: .medium))
                    Text(sourceText).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            SegmentedBar(segments: [.init(id: "level", ratio: battery.level, color: BatteryText.levelColor(battery.level))])
        }
    }

    private var stateText: String {
        if battery.isCharging { return L("正在充电") }
        if battery.isFullyCharged { return L("已充满") }
        return battery.isOnAC ? L("已接电源，未充电") : L("使用电池")
    }

    private var timeText: String {
        if battery.isCharging {
            return battery.minutesToFull.map { L("约 %@ 后充满", BatteryText.duration($0)) } ?? L("正在估算充满时间…")
        }
        if battery.isOnAC { return L("由电源适配器供电") }
        return battery.minutesToEmpty.map { L("剩余约 %@", BatteryText.duration($0)) } ?? L("正在估算剩余时间…")
    }

    private var sourceText: String {
        guard battery.isOnAC else { return L("未连接电源适配器") }
        if let name = battery.adapterName { return name }
        return battery.adapterWatts.map { L("%@ W 电源适配器", String($0)) } ?? L("已连接电源适配器")
    }
}

private struct BatteryHealthCard: View {
    let battery: BatteryDetails

    var body: some View {
        Card(title: L("健康"), glyph: .health, tint: .pink) {
            Text(conditionText).foregroundStyle(battery.condition == .service ? .orange : .secondary)
        } content: {
            HStack(spacing: 8) {
                StatTile(title: L("健康度"), value: battery.health.map(Format.percent) ?? "--")
                StatTile(title: L("循环次数"), value: cycleText)
                StatTile(title: L("最大容量"), value: capacityText)
            }
        }
    }

    private var conditionText: String {
        switch battery.condition {
        case .normal: L("正常")
        case .service: L("建议维修")
        case .unknown: L("未知")
        }
    }

    private var cycleText: String {
        guard let cycles = battery.cycleCount else { return "--" }
        return battery.designCycleCount.map { "\(cycles) / \($0)" } ?? "\(cycles)"
    }

    private var capacityText: String {
        guard let max = battery.maxCapacity else { return "--" }
        return battery.designCapacity.map { "\(max) / \($0) mAh" } ?? "\(max) mAh"
    }
}

private struct BatteryLiveCard: View {
    let battery: BatteryDetails

    var body: some View {
        Card(title: L("实时读数"), glyph: .power, tint: .orange) {
            HStack(spacing: 8) {
                StatTile(title: L("温度"), value: battery.temperature.map(Format.temperature) ?? "--")
                StatTile(title: L("电压"), value: battery.voltage.map { String(format: "%.2f V", $0) } ?? "--")
                StatTile(title: L("电流"), value: battery.amperage.map { String(format: "%+.2f A", $0) } ?? "--")
                StatTile(title: L("功率"), value: battery.power.map { String(format: "%+.1f W", $0) } ?? "--")
            }
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
