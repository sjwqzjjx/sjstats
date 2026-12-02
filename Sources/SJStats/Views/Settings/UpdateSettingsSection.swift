import SJStatsCore
import SwiftUI

/// 设置中的“更新”分区：自动检查、自动下载安装、上次检查时间、立即检查。
struct UpdateSettingsSection: View {
    @Bindable var updates: UpdateController

    var body: some View {
        Section {
            LabeledContent(L("当前版本"), value: UpdateController.versionText)
            if updates.isAvailable {
                Toggle(L("自动检查更新"), isOn: $updates.automaticallyChecks)
                Toggle(L("自动下载并安装更新"), isOn: $updates.automaticallyDownloads)
                    .disabled(!updates.automaticallyChecks)
                LabeledContent(L("上次检查")) {
                    HStack(spacing: 10) {
                        Text(lastCheckText).foregroundStyle(.secondary)
                        Button(L("立即检查…")) { updates.checkForUpdates() }
                    }
                }
            } else {
                LabeledContent(L("自动更新"), value: updates.startError ?? L("仅在打包后的应用中可用"))
            }
        } header: {
            GlyphLabel(title: L("更新"), glyph: .download)
        } footer: {
            Text(L("每天最多检查一次，从 GitHub 读取版本信息；更新包经过签名校验后才会安装。开启自动安装后，更新会在退出 SJStats 时完成。"))
                .foregroundStyle(.secondary)
        }
    }

    private var lastCheckText: String {
        guard let date = updates.lastCheck else { return L("尚未检查") }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(Localizer.locale))
    }
}
