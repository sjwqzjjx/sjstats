import SJStatsCore
import SwiftUI

/// 磁盘清理页：扫描白名单位置，勾选后移到废纸篓。
struct DiskCleanupView: View {
    let model: DiskCleanupModel
    @State private var confirming = false
    @State private var confirmingEmptyTrash = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if case let .finished(report) = model.phase {
                Divider()
                CleanupReportBanner(report: report) { model.dismissReport() }
            }
            if let message = trashMessage {
                Divider()
                TrashStatusBanner(message: message.text, isError: message.isError) { model.dismissTrashState() }
            }
            Divider()
            footer
        }
        // 打开即扫描：进入磁盘页就是为了看结果。
        .onAppear { if model.phase == .idle { model.scan() } }
        .confirmationDialog(
            model.deletesSafeItemsDirectly
                ? L("清理 %@ 项（%@）？", String(model.selectedItems.count), Format.decimalBytes(model.selectedBytes))
                : L("将 %@ 项（%@）移到废纸篓？", String(model.selectedItems.count), Format.decimalBytes(model.selectedBytes)),
            isPresented: $confirming
        ) {
            Button(cleanTitle) { model.clean() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(model.deletesSafeItemsDirectly
                ? L("已开启“安全级项目直接删除”：安全级项目将被永久删除，无法恢复；“需确认”的项目仍移到废纸篓。")
                : L("移走前会逐项复核；可从废纸篓恢复，清空废纸篓后才会释放空间。"))
        }
        .confirmationDialog(L("清空废纸篓？"), isPresented: $confirmingEmptyTrash) {
            Button(L("清空废纸篓"), role: .destructive) { model.emptyTrash() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("废纸篓中的所有项目都会被永久删除，包括之前手动放入的文件。此操作由“访达”执行，首次需要授权。"))
        }
    }

    private var cleanTitle: String {
        model.deletesSafeItemsDirectly ? L("清理所选") : L("移到废纸篓")
    }

    private var trashMessage: (text: String, isError: Bool)? {
        switch model.trashState {
        case .idle, .emptying: nil
        case .done: (L("废纸篓已清空。"), false)
        case let .failed(message): (message, true)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("磁盘清理")).font(.system(size: 17, weight: .semibold))
                Text(L("只扫描可重建的缓存与过期日志，不会触碰文档与系统文件。"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let lastScan = model.lastScan, !model.isBusy {
                Text(L("扫描于 %@", lastScan.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(Localizer.locale))))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Button(model.lastScan == nil ? L("开始扫描") : L("重新扫描")) { model.scan() }
                .disabled(model.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case let .scanning(rule):
            VStack(spacing: 10) {
                ProgressView().controlSize(.regular)
                Text(rule.map { id in L("正在扫描：%@", CleanupRule.builtIn.first { $0.id == id }?.title ?? "") }
                    ?? L("正在扫描…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .idle:
            CleanupEmptyState(
                title: L("扫描可清理的内容"),
                message: L("应用缓存、过期日志、包管理器与开发工具缓存、下载中的旧安装包。扫描只读取，不会删除任何文件。")
            )
        default:
            if model.items.isEmpty {
                CleanupEmptyState(title: L("没有可清理的内容"), message: L("白名单位置都很干净。"))
            } else {
                CleanupItemList(model: model)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("已选 %@ 项 · %@", String(model.selectedItems.count), Format.decimalBytes(model.selectedBytes)))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(L("共找到 %@；带“需确认”或“运行中”标记的默认不勾选", Format.decimalBytes(model.totalBytes)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.phase == .cleaning || model.trashState == .emptying {
                ProgressView().controlSize(.small)
            }
            Button(L("清空废纸篓…")) { confirmingEmptyTrash = true }
                .disabled(model.trashState == .emptying)
            Button(cleanTitle) { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy || model.selectedItems.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private struct CleanupItemList: View {
    let model: DiskCleanupModel

    var body: some View {
        List {
            ForEach(model.groups, id: \.category) { group in
                Section {
                    ForEach(group.items) { item in
                        CleanupItemRow(item: item, isSelected: model.isSelected(item)) { model.toggle(item) }
                            .contextMenu {
                                Button(L("在访达中显示")) { model.reveal(item) }
                                Button(L("不再显示此项")) { model.exclude(item) }
                            }
                    }
                } header: {
                    CategoryHeader(category: group.category, items: group.items, model: model)
                }
            }
        }
        .listStyle(.inset)
    }
}

private struct CategoryHeader: View {
    let category: CleanupCategory
    let items: [CleanupItem]
    let model: DiskCleanupModel

    var body: some View {
        let state = model.categoryState(category)
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { state != false }, set: { model.setCategory(category, selected: $0) })) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(model.isBusy)
            VStack(alignment: .leading, spacing: 1) {
                Text(category.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary)
                Text(category.detail).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            Text(L("%@ 项 · %@", String(items.count), Format.decimalBytes(items.reduce(0) { $0 + $1.size })))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct CleanupItemRow: View {
    let item: CleanupItem
    let isSelected: Bool
    /// 代替大小显示的文字（例如没有统计大小时显示“—”）。
    var sizeText: String?
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in onToggle() })) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
            Image(nsImage: IconCache.shared.icon(for: item.path))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 12)).lineLimit(1).truncationMode(.middle)
                Text((item.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if let owner = item.inUseBy {
                CleanupBadge(text: L("运行中：%@", owner), color: .orange)
            }
            if item.safety == .review {
                CleanupBadge(text: item.safety.title, color: .yellow)
            }
            Text(sizeText ?? Format.decimalBytes(item.size))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(sizeText == nil ? .primary : .secondary)
                .frame(width: 76, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
    }
}

struct CleanupBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

struct CleanupEmptyState: View {
    let title: String
    let message: String
    var glyph: Glyph = .disk

    var body: some View {
        VStack(spacing: 10) {
            GlyphImage(glyph: glyph, size: 40).foregroundStyle(Theme.disk)
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
    }
}

/// 执行结果：释放量、提示清空废纸篓、列出未处理项及原因。
struct CleanupReportBanner: View {
    let report: CleanupReport
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: report.problems.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report.problems.isEmpty ? .green : .orange)
                Text(summary).font(.system(size: 12, weight: .medium))
                Spacer()
                Button(L("关闭"), action: onClose).buttonStyle(.link)
            }
            if !report.problems.isEmpty {
                Text(L("%@ 项未处理：", String(report.problems.count)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                ForEach(report.problems.prefix(6)) { outcome in
                    Text(L("· %@：%@", outcome.item.name, Self.reason(outcome.result)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.06))
    }

    private var summary: String {
        let count = String(report.removedCount)
        if report.deletedBytes == 0 {
            return L("已移到废纸篓 %@ 项，共 %@。清空废纸篓后才会释放空间。", count, Format.decimalBytes(report.trashedBytes))
        }
        if report.trashedBytes == 0 {
            return L("已清理 %@ 项，释放 %@。", count, Format.decimalBytes(report.deletedBytes))
        }
        return L("已清理 %@ 项：直接删除 %@，移到废纸篓 %@（清空废纸篓后释放）。",
                 count, Format.decimalBytes(report.deletedBytes), Format.decimalBytes(report.trashedBytes))
    }

    private static func reason(_ result: CleanupOutcome.Result) -> String {
        switch result {
        case .trashed, .deleted: ""
        case let .skipped(reason): reason.title
        case let .failed(message): message
        }
    }
}

/// 清空废纸篓的结果。
private struct TrashStatusBanner: View {
    let message: String
    let isError: Bool
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? .orange : .green)
            Text(message).font(.system(size: 12))
            Spacer()
            if isError {
                Button(L("打开系统设置")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link)
            }
            Button(L("关闭"), action: onClose).buttonStyle(.link)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.06))
    }
}
