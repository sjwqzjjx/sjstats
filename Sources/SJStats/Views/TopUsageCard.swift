import SJStatsCore
import SwiftUI

/// 概览页“占用最高”：CPU 与内存各取前三。
struct TopUsageCard: View {
    static let limit = 3

    let snapshot: ProcessSnapshot
    let onShowAll: () -> Void

    var body: some View {
        Card(title: L("占用最高"), glyph: .allProcesses, tint: .orange) {
            Button(action: onShowAll) {
                HStack(spacing: 2) {
                    Text(L("全部进程"))
                    GlyphImage(glyph: .chevronRight, size: 10)
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        } content: {
            if snapshot.timestamp == .distantPast {
                Text(L("读取中…")).font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 14) {
                    column(title: "CPU", groups: ProcessListQuery.top(snapshot.groups, by: .cpu, limit: Self.limit)) {
                        $0.cpu.map(Format.precisePercent) ?? "—"
                    }
                    column(title: L("内存"), groups: ProcessListQuery.top(snapshot.groups, by: .memory, limit: Self.limit)) {
                        $0.memory.map(Format.bytes) ?? "—"
                    }
                }
            }
        }
    }

    private func column(
        title: String,
        groups: [ProcessGroup],
        value: @escaping (ProcessGroup) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10)).foregroundStyle(.secondary)
            if groups.isEmpty {
                Text("—").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(groups) { group in
                HStack(spacing: 5) {
                    ProcessIcon(path: group.iconPath, appPid: group.appPid, size: 16)
                    Text(group.name).font(.system(size: 11)).lineLimit(1).truncationMode(.tail)
                    if group.category == .system {
                        Text(L("系统"))
                            .font(.system(size: 8, weight: .medium))
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.track))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 2)
                    Text(value(group))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(title == "CPU" ? Theme.cpu : .primary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
