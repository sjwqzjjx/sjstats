import SJStatsCore
import SwiftUI

/// 卸载页右侧：选中应用的信息、要移走的项目、确认与结果。
struct UninstallDetailView: View {
    let model: UninstallModel
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            if let app = model.selectedApp {
                appHeader(app)
                Divider()
                components(app).frame(maxWidth: .infinity, maxHeight: .infinity)
                if case let .finished(report) = model.phase {
                    Divider()
                    UninstallReportBanner(report: report) { model.dismissReport() }
                }
                Divider()
                footer(app)
            } else {
                CleanupEmptyState(
                    title: L("选择要卸载的应用"),
                    message: L("会列出应用本身以及它在资源库中留下的偏好设置、缓存、容器等文件，确认后一并移到废纸篓，可以恢复。"),
                    glyph: .application
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirming) {
            Button(model.isSelectedAppRunning ? L("退出并卸载") : L("卸载"), role: .destructive) { model.uninstall() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmTitle: String {
        L("卸载“%@”？", model.selectedApp?.name ?? "")
    }

    private var confirmMessage: String {
        var lines = [L("将应用和 %@ 项残留（共 %@）移到废纸篓，可以恢复。",
                       String(model.selectedLeftovers.count), Format.decimalBytes(model.plannedBytes))]
        if model.isSelectedAppRunning { lines.append(L("应用正在运行，会先请求它退出；有未保存的文档时它会提示你保存。")) }
        if model.selectedApp?.isAppStore == true { lines.append(L("从 App Store 安装的应用可能需要输入管理员密码。")) }
        if model.selectedLeftovers.contains(where: \.kind.isProtectedContainer) {
            lines.append(L("移走沙盒容器时，系统可能询问是否允许 SJStats 访问其他 App 的数据。"))
        }
        return lines.joined(separator: "\n")
    }

    private func appHeader(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: IconCache.shared.icon(for: app.path))
                .resizable()
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let version = app.version { Text(version).font(.system(size: 11)).foregroundStyle(.secondary) }
                    if app.isAppStore { CleanupBadge(text: L("App Store"), color: .blue) }
                    if model.isSelectedAppRunning { CleanupBadge(text: L("运行中"), color: .orange) }
                }
                Text(app.bundleID).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                Text((app.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func components(_ app: InstalledApp) -> some View {
        List {
            Section(L("应用本身")) {
                HStack(spacing: 10) {
                    Toggle(isOn: .constant(true)) { EmptyView() }
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .disabled(true)
                    Image(nsImage: IconCache.shared.icon(for: app.path)).resizable().frame(width: 20, height: 20)
                    Text(app.name + ".app").font(.system(size: 12)).lineLimit(1)
                    Spacer()
                    Text(model.usage[app.path].map { Format.decimalBytes($0.size) } ?? "…")
                        .font(.system(size: 12).monospacedDigit())
                }
                .contextMenu { Button(L("在访达中显示")) { model.reveal(app.path) } }
            }
            if model.phase == .findingLeftovers {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("正在查找残留文件…")).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            } else if model.leftovers.isEmpty {
                Text(L("没有找到残留文件。")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(model.groupedLeftovers, id: \.kind) { group in
                Section(group.kind.title) {
                    ForEach(group.items) { leftover in
                        CleanupItemRow(
                            item: leftover.item, isSelected: model.isSelected(leftover),
                            sizeText: leftover.isSizeKnown ? nil : "—"
                        ) { model.toggle(leftover) }
                            .help(leftover.isSizeKnown ? "" : L("沙盒容器属于其他应用，读取大小需要额外授权，因此不统计"))
                            .contextMenu { Button(L("在访达中显示")) { model.reveal(leftover.item.path) } }
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    private func footer(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("应用 + %@ 项残留 · %@", String(model.selectedLeftovers.count), Format.decimalBytes(model.plannedBytes)))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(footnote)
                    .font(.system(size: 11))
                    .foregroundStyle(model.quitFailed ? .orange : .secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if model.phase == .quitting || model.phase == .uninstalling { ProgressView().controlSize(.small) }
            Button(L("卸载…")) { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy || isFinishedForApp(app))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var footnote: String {
        if model.quitFailed { return L("应用没有退出，已取消卸载。请先保存并退出它，再重试。") }
        switch model.phase {
        case .quitting: return L("正在等待应用退出…")
        case .uninstalling: return L("正在移到废纸篓…")
        default: return L("带“需确认”标记的项目按名称匹配，可能属于其他软件，默认不勾选。")
        }
    }

    private func isFinishedForApp(_ app: InstalledApp) -> Bool {
        if case let .finished(report) = model.phase { return report.appRemoved && report.app.path == app.path }
        return false
    }
}

/// 卸载结果：成功时显示移走的大小，失败时给出原因。
struct UninstallReportBanner: View {
    let report: UninstallReport
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: report.appRemoved && report.leftovers.problems.isEmpty
                ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(report.appRemoved ? .green : .orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold))
                ForEach(details, id: \.self) { line in
                    Text(line).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Button(L("关闭"), action: onClose).controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var title: String {
        if report.appRemoved {
            return L("已卸载“%@”，%@ 已移到废纸篓", report.app.name, Format.decimalBytes(report.removedBytes))
        }
        return L("未能卸载“%@”：%@", report.app.name, reason(report.appResult))
    }

    private var details: [String] {
        guard report.appRemoved else { return [] }
        var lines = [L("清空废纸篓后才会释放空间。")]
        let problems = report.leftovers.problems
        if !problems.isEmpty {
            lines.append(L("%@ 项残留未处理：%@", String(problems.count),
                           problems.prefix(3).map { "\($0.item.name)（\(reason($0.result))）" }.joined(separator: L("、"))))
        }
        return lines
    }

    private func reason(_ result: CleanupOutcome.Result) -> String {
        switch result {
        case .trashed, .deleted: ""
        case let .skipped(reason): reason.title
        case let .failed(message): message
        }
    }
}
