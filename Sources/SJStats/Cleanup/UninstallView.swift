import SJStatsCore
import SwiftUI

/// 卸载页：左侧是已安装应用，右侧是选中应用的组成与残留，确认后一并移到废纸篓。
struct UninstallView: View {
    @Bindable var model: UninstallModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                appList.frame(width: 250)
                Divider()
                UninstallDetailView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // 打开即列出应用：只读取“应用程序”文件夹，不需要额外授权。
        .onAppear { model.loadIfNeeded() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("卸载应用")).font(.system(size: 17, weight: .semibold))
                Text(L("把应用连同它的偏好设置、缓存与支持文件一起移到废纸篓。不包括 Apple 自带的应用。"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("刷新")) { model.reload() }
                .disabled(model.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var appList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField(L("搜索应用"), text: $model.searchText)
                    .textFieldStyle(.roundedBorder)
                Picker(L("排序"), selection: $model.sortOrder) {
                    ForEach(UninstallModel.SortOrder.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(10)
            Divider()
            if model.phase == .loadingApps, model.apps.isEmpty {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("正在读取应用…")).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(model.visibleApps, selection: selectionBinding) { app in
                    AppRow(app: app, usage: model.usage[app.path]).tag(app.path)
                }
                .listStyle(.inset)
            }
            Divider()
            Text(L("%@ 个应用", String(model.apps.count)))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        }
    }

    private var selectionBinding: Binding<String?> {
        Binding(
            get: { model.selectedApp?.path },
            set: { path in
                if let app = model.apps.first(where: { $0.path == path }) { model.select(app) }
            }
        )
    }
}

private struct AppRow: View {
    let app: InstalledApp
    let usage: AppUsage?

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: IconCache.shared.icon(for: app.path))
                .resizable()
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                Text(lastUsedText).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(usage.map { Format.decimalBytes($0.size) } ?? "…")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 1)
    }

    private var lastUsedText: String {
        guard let usage else { return " " }
        guard let date = usage.lastUsed else { return L("没有使用记录") }
        return L("最近使用：%@", date.formatted(Date.FormatStyle(date: .numeric).locale(Localizer.locale)))
    }
}
