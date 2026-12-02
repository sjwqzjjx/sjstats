import SJStatsCore
import SwiftUI

/// 传感器卡片：GPU、功耗、风扇、电池（读不到的项不显示）。
struct SensorsCard: View {
    let sensors: SensorReadings

    var body: some View {
        Card(title: L("传感器"), glyph: .activity, tint: .teal, fillsHeight: true) {
            if let hottest = sensors.hottestTemperature {
                Text(L("最高 %@", Format.temperature(hottest)))
            }
        } content: {
            if rows.isEmpty {
                Text(L("读取中…")).font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 5) {
                    ForEach(rows, id: \.title) { row in
                        SensorRow(glyph: row.glyph, title: row.title, value: row.value)
                    }
                }
            }
        }
    }

    private struct RowModel {
        let glyph: Glyph
        let title: String
        let value: String
    }

    private var rows: [RowModel] {
        var result: [RowModel] = []
        if sensors.gpuUsage != nil || sensors.gpuTemperature != nil {
            let parts = [sensors.gpuUsage.map(Format.percent), sensors.gpuTemperature.map(Format.temperature)]
            result.append(RowModel(glyph: .gpu, title: "GPU", value: parts.compactMap { $0 }.joined(separator: " · ")))
        }
        if let power = sensors.systemPower {
            result.append(RowModel(glyph: .power, title: L("功耗"), value: Format.watts(power)))
        }
        if !sensors.fans.isEmpty {
            let average = sensors.fans.map(\.rpm).reduce(0, +) / Double(sensors.fans.count)
            let title = sensors.fans.count > 1 ? L("风扇 ×%@", String(sensors.fans.count)) : L("风扇")
            result.append(RowModel(glyph: .fan, title: title, value: "\(Int(average.rounded())) rpm"))
        }
        if let battery = sensors.battery {
            let state = battery.isCharging ? L("充电 ") : ""
            result.append(RowModel(glyph: .battery, title: L("电池"), value: state + Format.percent(battery.level)))
        }
        return result
    }
}

private struct SensorRow: View {
    let glyph: Glyph
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 5) {
            GlyphImage(glyph: glyph, size: 13).foregroundStyle(.secondary)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}

/// CPU 卡片底部的温度行。
struct TemperatureRow: View {
    let temperature: Double?

    var body: some View {
        HStack(spacing: 5) {
            GlyphImage(glyph: .temperature, size: 13).foregroundStyle(Theme.temperatureColor(temperature))
            Text(L("CPU 温度")).foregroundStyle(.secondary)
            Spacer()
            Text(temperature.map(Format.temperature) ?? L("读取中…"))
                .fontWeight(.medium)
                .foregroundStyle(temperature == nil ? .secondary : Theme.temperatureColor(temperature))
                .monospacedDigit()
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}
