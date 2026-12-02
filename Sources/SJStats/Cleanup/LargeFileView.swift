import SJStatsCore
import SwiftUI

/// 大文件页：在个人文件夹中找出占用空间大的文件，逐个确认后移到废纸篓。
struct LargeFileView: View {
    @Bindable var model: LargeFileModel
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            if case let .finished(report) = model.phase {
                Divider()
                CleanupReportBanner(report: report) { model.dismissReport() }
            }
            Divider()
            footer
        }
        .confirmationDialog(
            L("将 %@ 个文件（%@）移到废纸篓？", String(model.selectedItems.count), Format.decimalBytes(model.selectedBytes)),
            isPresented: $confirming
        ) {
            Button(L("移到废纸篓")) { model.trashSelected() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("这些是你自己的文件，请确认不再需要。可从废纸篓恢复，清空废纸篓后才会释放空间。"))
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("大文件")).font(.system(size: 17, weight: .semibold))
                Text(L("查找个人文件夹中的大文件，不包括资源库、应用程序、隐藏文件夹与照片图库等软件包。"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker(L("不小于"), selection: $model.minimumMB) {
                ForEach(CleanupSettings.largeFileChoices, id: \.self) { mb in
                    Text(Format.decimalBytes(UInt64(mb) * 1_000_000)).tag(mb)
                }
            }
            .fixedSize()
            .disabled(model.isBusy)
            Button(model.lastScan == nil ? L("开始查找") : L("重新查找")) { model.find() }
                .disabled(model.isBusy)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case let .scanning(name):
            VStack(spacing: 10) {
                ProgressView().controlSize(.regular)
                Text(name.map { L("正在查找：%@", $0) } ?? L("正在查找…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .idle:
            CleanupEmptyState(
                title: L("查找大文件"),
                message: L("首次查找“桌面”“文稿”“下载”时，系统会询问是否允许访问。查找只读取，不会删除任何文件。"),
                glyph: .search
            )
        default:
            if model.items.isEmpty {
                CleanupEmptyState(title: L("没有找到大文件"), message: L("可以调低大小阈值后重新查找。"), glyph: .search)
            } else {
                List {
                    ForEach(model.items) { item in
                        CleanupItemRow(item: item, isSelected: model.isSelected(item)) { model.toggle(item) }
                            .contextMenu {
                                Button(L("在访达中显示")) { model.reveal(item) }
                                Button(L("不再显示此项")) { model.exclude(item) }
                            }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("已选 %@ 项 · %@", String(model.selectedItems.count), Format.decimalBytes(model.selectedBytes)))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                Text(L("共 %@ 个文件 · %@；默认都不勾选", String(model.items.count), Format.decimalBytes(model.totalBytes)))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.phase == .cleaning { ProgressView().controlSize(.small) }
            Button(L("移到废纸篓")) { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy || model.selectedItems.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
