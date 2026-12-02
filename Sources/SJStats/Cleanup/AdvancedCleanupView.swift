import SJStatsCore
import SwiftUI

/// 高级页：需要管理员密码的操作。只在设置中开启“显示高级操作”后出现。
struct AdvancedCleanupView: View {
    let model: AdvancedCleanupModel
    @State private var confirmingPurge = false
    @State private var confirmingDelete = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    purgeCard
                    snapshotCard
                }
                .padding(20)
            }
        }
        .onAppear { if model.snapshotState == .idle { model.loadSnapshots() } }
        .confirmationDialog(L("清除文件缓存？"), isPresented: $confirmingPurge) {
            Button(L("清除（需要管理员密码）")) { model.purge() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("清除后“文件缓存”会短暂下降，但应用随后要重新从磁盘读取文件，期间可能变慢。只建议在测量或排查问题时使用。"))
        }
        .confirmationDialog(
            L("删除 %@ 个本地快照？", String(model.selection.count)), isPresented: $confirmingDelete
        ) {
            Button(L("删除（需要管理员密码）"), role: .destructive) { model.deleteSelectedSnapshots() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("删除后无法再从这些时间点恢复文件。系统在空间不足时也会自动清理本地快照。"))
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(L("高级")).font(.system(size: 17, weight: .semibold))
            Text(L("以下操作需要管理员密码，系统会弹出授权窗口。SJStats 只执行固定的系统命令。"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var purgeCard: some View {
        AdvancedCard(
            title: L("清除文件缓存"),
            detail: L("运行 /usr/sbin/purge，清空磁盘文件缓存。通常没有必要：系统会在需要时自动回收这部分内存。")
        ) {
            HStack {
                if let cache = model.store.snapshot.memory?.fileCache {
                    Text(L("当前文件缓存：%@", Format.bytes(cache))).font(.system(size: 12).monospacedDigit())
                }
                Spacer()
                if model.purgeState == .running { ProgressView().controlSize(.small) }
                Button(L("清除文件缓存…")) { confirmingPurge = true }
                    .disabled(model.purgeState == .running)
            }
            if let message = purgeMessage {
                StatusLine(text: message.text, isError: message.isError, onClose: model.dismissPurge)
            }
        }
    }

    private var purgeMessage: (text: String, isError: Bool)? {
        switch model.purgeState {
        case .idle, .running:
            return nil
        case let .done(before, after):
            guard let before, let after else { return (L("已清除文件缓存。"), false) }
            return (L("文件缓存 %@ → %@", Format.bytes(before), Format.bytes(after)), false)
        case let .failed(message):
            return (L("清除失败：%@", message), true)
        }
    }

    private var snapshotCard: some View {
        AdvancedCard(
            title: L("时间机器本地快照"),
            detail: L("开启时间机器后，系统会在启动磁盘上保留本地快照，它们占用的空间显示为“可清除”。")
        ) {
            snapshotList
            HStack {
                if let message = model.snapshotMessage {
                    Text(message).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer()
                if model.isSnapshotBusy { ProgressView().controlSize(.small) }
                Button(L("刷新")) { model.loadSnapshots() }.disabled(model.isSnapshotBusy)
                Button(L("删除所选…")) { confirmingDelete = true }
                    .disabled(model.isSnapshotBusy || model.selection.isEmpty)
            }
        }
    }

    @ViewBuilder
    private var snapshotList: some View {
        switch model.snapshotState {
        case let .failed(message):
            Text(L("读取快照失败：%@", message)).font(.system(size: 12)).foregroundStyle(.orange)
        case .loaded where model.snapshots.isEmpty:
            Text(L("没有本地快照")).font(.system(size: 12)).foregroundStyle(.secondary)
        default:
            VStack(spacing: 0) {
                ForEach(model.snapshots) { snapshot in
                    SnapshotRow(snapshot: snapshot, isSelected: model.isSelected(snapshot)) { model.toggle(snapshot) }
                    if snapshot.id != model.snapshots.last?.id { Divider().padding(.leading, 30) }
                }
            }
        }
    }
}

private struct AdvancedCard<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius).strokeBorder(Theme.cardBorder))
    }
}

private struct SnapshotRow: View {
    let snapshot: LocalSnapshot
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            Text(snapshot.date?.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.locale)) ?? snapshot.dateString)
                .font(.system(size: 12).monospacedDigit())
            Spacer()
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
    }
}

private struct StatusLine: View {
    let text: String
    let isError: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(text).font(.system(size: 12).monospacedDigit())
            Spacer()
            Button(L("关闭"), action: onClose).buttonStyle(.link)
        }
    }
}
