import SJStatsCore
import SwiftUI

/// 清理历史：每次磁盘清理与退出应用的记录。
struct CleanupHistoryView: View {
    let model: CleanupHistoryModel
    @State private var confirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.history.entries.isEmpty {
                VStack(spacing: 8) {
                    GlyphImage(glyph: .uptime, size: 36).foregroundStyle(.secondary)
                    Text(L("还没有清理记录")).font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.history.entries) { entry in
                    HistoryRow(entry: entry)
                }
                .listStyle(.inset)
            }
            if let error = model.saveError {
                Divider()
                Text(error).font(.system(size: 11)).foregroundStyle(.red).padding(10)
            }
        }
        .confirmationDialog(L("清除全部清理记录？"), isPresented: $confirmingClear) {
            Button(L("清除记录"), role: .destructive) { model.clear() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("只清除记录，不影响已经清理的文件。"))
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("清理历史")).font(.system(size: 17, weight: .semibold))
                Text(L("共 %@ 次，磁盘累计清理 %@", String(model.history.entries.count),
                       Format.decimalBytes(model.history.diskFreedBytes)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("清除记录…")) { confirmingClear = true }
                .disabled(model.history.entries.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}

private struct HistoryRow: View {
    let entry: CleanupHistoryEntry

    var body: some View {
        HStack(spacing: 10) {
            GlyphImage(glyph: glyph, size: 18)
                .foregroundStyle(entry.kind == .memory ? Theme.memoryApp : Theme.disk)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12))
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            Text(freed)
                .font(.system(size: 12).monospacedDigit())
        }
        .padding(.vertical, 3)
    }

    private var glyph: Glyph {
        switch entry.kind {
        case .disk: .disk
        case .memory: .memory
        case .uninstall: .application
        }
    }

    /// 磁盘用十进制（与系统设置一致），内存用二进制（与活动监视器一致）。
    private var freed: String {
        guard entry.freedBytes > 0 else { return "—" }
        return entry.kind != .memory ? Format.decimalBytes(entry.freedBytes) : L("内存 -%@", Format.bytes(entry.freedBytes))
    }

    private var title: String {
        switch entry.kind {
        case .disk: L("磁盘清理 %@ 项", String(entry.itemCount))
        case .memory: L("退出 %@ 个应用", String(entry.itemCount))
        case .uninstall: L("卸载 %@", entry.apps.first ?? "")
        }
    }

    private var detail: String {
        var parts = [entry.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.locale))]
        if entry.kind == .uninstall { parts.append(L("移走 %@ 项", String(entry.itemCount))) }
        if entry.kind == .memory, !entry.apps.isEmpty { parts.append(entry.apps.joined(separator: L("、"))) }
        if entry.deletedBytes > 0 { parts.append(L("直接删除 %@", Format.decimalBytes(entry.deletedBytes))) }
        if entry.problemCount > 0 { parts.append(L("%@ 项未处理", String(entry.problemCount))) }
        return parts.joined(separator: " · ")
    }
}
