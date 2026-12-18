import AppKit
import SJStatsCore
import SwiftUI

/// 应用组或独立进程的一行。
struct ProcessGroupRow: View {
    let group: ProcessGroup
    let showsGPU: Bool
    let isExpanded: Bool
    let onToggle: () -> Void
    let onTerminate: (ProcessTerminator.Mode) -> Void

    var body: some View {
        HStack(spacing: 0) {
            disclosure
            ProcessIcon(path: group.iconPath, appPid: group.appPid, size: 24).padding(.trailing, 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                if group.processes.count > 1 {
                    Text(L("%@ 个进程", String(group.processes.count)))
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if !group.canTerminate {
                GlyphImage(glyph: .lock, size: 11)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 4)
                    .help(L("属于其他用户，需要管理员权限才能结束"))
            }
            Spacer(minLength: 4)
            ValueColumns(cpu: group.cpu, gpu: showsGPU ? .some(group.gpu) : nil, memory: group.memory)
            ActionMenu(
                canTerminate: group.canTerminate,
                path: group.bundlePath ?? group.processes.first?.path,
                pid: group.processes.count == 1 ? group.processes.first?.pid : group.appPid,
                onTerminate: onTerminate
            )
        }
        .padding(.horizontal, ProcessColumns.horizontalPadding)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { if group.processes.count > 1 { onToggle() } }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var disclosure: some View {
        if group.processes.count > 1 {
            Button(action: onToggle) {
                GlyphImage(glyph: .chevronRight, size: 12)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isExpanded ? L("收起") : L("展开"))
        } else {
            Spacer().frame(width: 14)
        }
    }
}

/// 展开后的子进程行。
struct ProcessEntryRow: View {
    let entry: ProcessEntry
    let showsGPU: Bool
    let onTerminate: (ProcessTerminator.Mode) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: 46)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                Text("PID \(entry.pid)").font(.system(size: 9)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 4)
            ValueColumns(cpu: entry.cpu, gpu: showsGPU ? .some(entry.gpu) : nil, memory: entry.memory, fontSize: 11)
            ActionMenu(canTerminate: entry.isCurrentUser, path: entry.path, pid: entry.pid, onTerminate: onTerminate)
        }
        .padding(.horizontal, ProcessColumns.horizontalPadding)
        .padding(.vertical, 3)
        .background(Theme.track.opacity(0.5))
        .accessibilityElement(children: .combine)
    }
}

private struct ValueColumns: View {
    let cpu: Double?
    /// 外层 nil 表示不显示 GPU 列；内层 nil 表示数值未知。
    let gpu: Double??
    let memory: UInt64?
    var fontSize: CGFloat = 13

    var body: some View {
        Group {
            Text(cpu.map(Format.precisePercent) ?? "—")
                .foregroundStyle(Theme.cpu)
                .frame(width: ProcessColumns.cpu, alignment: .trailing)
            if let gpu {
                // 低于 0.05% 显示为 0.0%，用次要色，避免整列彩色干扰阅读。
                Text(gpu.map(Format.precisePercent) ?? "—")
                    .foregroundStyle((gpu ?? 0) >= 0.0005 ? AnyShapeStyle(Theme.gpu) : AnyShapeStyle(.secondary))
                    .frame(width: ProcessColumns.gpu, alignment: .trailing)
            }
            Text(memory.map(Format.bytes) ?? "—")
                .foregroundStyle(.secondary)
                .frame(width: ProcessColumns.memory, alignment: .trailing)
        }
        .font(.system(size: fontSize).monospacedDigit())
    }
}

private struct ActionMenu: View {
    let canTerminate: Bool
    let path: String?
    let pid: Int32?
    let onTerminate: (ProcessTerminator.Mode) -> Void

    var body: some View {
        Menu {
            Button(L("结束")) { onTerminate(.graceful) }.disabled(!canTerminate)
            Button(L("强制结束")) { onTerminate(.force) }.disabled(!canTerminate)
            Divider()
            if let path {
                Button(L("在访达中显示")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                Button(L("拷贝路径")) { copy(path) }
            }
            if let pid {
                Button(L("拷贝 PID")) { copy(String(pid)) }
            }
        } label: {
            GlyphImage(glyph: .more, size: 16)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: ProcessColumns.menu)
        .accessibilityLabel(L("更多操作"))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
