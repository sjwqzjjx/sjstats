import SJStatsCore
import SwiftUI

struct MemoryCard: View {
    let memory: MemoryUsage?
    let onOptimize: () -> Void

    var body: some View {
        Card(title: L("内存"), glyph: .memory, tint: Theme.memoryApp, fillsHeight: true) {
            if let memory { Text(Format.bytes(memory.total)) }
        } content: {
            if let memory {
                BigValue(value: Format.bytes(memory.used), suffix: memory.usedPercentText)
                SegmentedBar(segments: [
                    .init(id: "app", ratio: ratio(memory.app, memory), color: Theme.memoryApp),
                    .init(id: "wired", ratio: ratio(memory.wired, memory), color: Theme.memoryWired),
                    .init(id: "compressed", ratio: ratio(memory.compressed, memory), color: Theme.memoryCompressed),
                ])
                VStack(spacing: 3) {
                    LegendRow(color: Theme.memoryApp, title: "App", value: Format.bytes(memory.app))
                    LegendRow(color: Theme.memoryWired, title: L("联动"), value: Format.bytes(memory.wired))
                    LegendRow(color: Theme.memoryCompressed, title: L("已压缩"), value: Format.bytes(memory.compressed))
                    LegendRow(color: nil, title: L("可用"), value: Format.bytes(memory.available))
                    LegendRow(color: nil, title: L("已使用交换"), value: Format.bytes(memory.swapUsed))
                }
                Divider()
                PressureRow(memory: memory)
                CardLinkButton(title: L("优化内存…"), action: onOptimize)
            } else {
                PlaceholderText()
            }
        }
    }

    private func ratio(_ part: UInt64, _ memory: MemoryUsage) -> Double {
        memory.total == 0 ? 0 : Double(part) / Double(memory.total)
    }
}

private struct PressureRow: View {
    let memory: MemoryUsage

    var body: some View {
        let style = Theme.pressure(memory.pressureLevel)
        HStack {
            Text(L("内存压力")).foregroundStyle(.secondary)
            Spacer()
            Text(style.text).foregroundStyle(style.color).fontWeight(.medium)
            Text(Format.percent(memory.pressure)).monospacedDigit()
        }
        .font(.system(size: 11))
    }
}

struct NetworkCard: View {
    let store: MonitorStore

    var body: some View {
        let network = store.snapshot.network ?? .zero
        Card(title: L("网络"), glyph: .network, tint: Theme.download, fillsHeight: true) {
            VStack(alignment: .leading, spacing: 2) {
                RateLine(glyph: .download, value: network.downloadPerSecond, color: Theme.download)
                RateLine(glyph: .upload, value: network.uploadPerSecond, color: Theme.upload)
            }
            Sparkline(
                series: [
                    .init(id: "down", values: store.downloadHistory.elements, color: Theme.download),
                    .init(id: "up", values: store.uploadHistory.elements, color: Theme.upload),
                ],
                upperBound: nil
            )
            .frame(height: 44)
            Divider()
            Text(L("本次启动")).font(.system(size: 10)).foregroundStyle(.secondary)
            LegendRow(color: Theme.download, title: L("下载"), value: Format.bytes(network.sessionDownloaded))
            LegendRow(color: Theme.upload, title: L("上传"), value: Format.bytes(network.sessionUploaded))
        }
    }
}

private struct RateLine: View {
    let glyph: Glyph
    let value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            GlyphImage(glyph: glyph, size: 14)
                .foregroundStyle(color)
            Text(Format.rate(value))
                .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

struct DiskCard: View {
    let disk: DiskUsage?
    let onClean: () -> Void

    var body: some View {
        Card(title: L("磁盘"), glyph: .disk, tint: Theme.disk, fillsHeight: true) {
            if let disk { Text(Format.decimalBytes(disk.total)) }
        } content: {
            if let disk {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.percent(disk.usedRatio))
                        .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(L("已用 %@", Format.decimalBytes(disk.used)))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                SegmentedBar(segments: [.init(id: "used", ratio: disk.usedRatio, color: Theme.disk)])
                LegendRow(color: Theme.download, title: L("读取"), value: Format.rate(disk.readPerSecond))
                LegendRow(color: Theme.upload, title: L("写入"), value: Format.rate(disk.writePerSecond))
                Spacer(minLength: 0)
                CardLinkButton(title: L("清理磁盘…"), action: onClean)
            } else {
                PlaceholderText()
            }
        }
    }
}

private struct PlaceholderText: View {
    var body: some View {
        Text(L("读取中…"))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }
}

/// 卡片底部的文字链接按钮。
private struct CardLinkButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
    }
}
