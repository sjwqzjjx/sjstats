import SJStatsCore
import SwiftUI

struct CPUCard: View {
    let store: MonitorStore

    var body: some View {
        let cpu = store.snapshot.cpu
        Card(title: "CPU", glyph: .cpu, tint: Theme.cpu) {
            if let load = store.snapshot.loadAverage {
                Text(String(format: L("负载 %.2f  %.2f  %.2f"), load.one, load.five, load.fifteen))
                    .monospacedDigit()
            }
        } content: {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    BigValue(value: cpu.map { Format.percent($0.total) } ?? "--", color: Theme.cpu)
                    LegendRow(color: Theme.cpu, title: L("用户"), value: percent(cpu?.user))
                    LegendRow(color: Theme.cpuSystem, title: L("系统"), value: percent(cpu?.system))
                }
                .frame(width: 110)
                Sparkline(
                    series: [.init(id: "cpu", values: store.cpuHistory.elements, color: Theme.cpu)],
                    upperBound: 1
                )
                .frame(height: 60)
            }
            CoreBars(cores: cpu?.cores ?? [])
            Divider()
            TemperatureRow(temperature: store.snapshot.sensors.cpuTemperature)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("CPU 使用率 %@", percent(cpu?.total)))
    }

    private func percent(_ value: Double?) -> String {
        value.map(Format.percent) ?? "--"
    }
}

/// 每个逻辑核心一根竖条，下方按类别给出图例。
private struct CoreBars: View {
    let cores: [CoreLoad]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(cores) { core in
                    CoreBar(usage: core.usage, color: Theme.coreColor(core.kind))
                }
            }
            .frame(height: 32)
            HStack(spacing: 12) {
                ForEach(groups, id: \.kind) { group in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Theme.coreColor(group.kind))
                            .frame(width: 8, height: 8)
                        Text("\(Theme.coreName(group.kind)) ×\(group.count)")
                    }
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
    }

    /// 按出现顺序合并同类核心。
    private var groups: [(kind: CoreKind, count: Int)] {
        cores.reduce(into: [(kind: CoreKind, count: Int)]()) { result, core in
            if let index = result.firstIndex(where: { $0.kind == core.kind }) {
                result[index].count += 1
            } else {
                result.append((core.kind, 1))
            }
        }
    }
}

private struct CoreBar: View {
    let usage: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(Theme.track)
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(height: max(2, proxy.size.height * min(max(usage, 0), 1)))
            }
        }
        .animation(.easeOut(duration: 0.3), value: usage)
    }
}
