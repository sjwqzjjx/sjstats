import SJStatsCore
import SwiftUI

/// 设置中的“清理”分区：日志与安装包天数、直接删除、排除列表。
struct CleanupSettingsSection: View {
    let settings: AppSettings

    private var cleanup: CleanupSettings { settings.preferences.cleanup }

    var body: some View {
        Section {
            Picker(L("日志保留天数"), selection: binding(\.logRetentionDays)) {
                ForEach(CleanupSettings.logRetentionChoices, id: \.self) { Text(L("%@ 天", String($0))).tag($0) }
            }
            Picker(L("安装包保留天数"), selection: binding(\.installerAgeDays)) {
                ForEach(CleanupSettings.installerAgeChoices, id: \.self) { Text(L("%@ 天", String($0))).tag($0) }
            }
            Toggle(L("安全级项目直接删除（不放入废纸篓）"), isOn: binding(\.deleteSafeItemsDirectly))
            Toggle(L("显示高级操作（清除文件缓存、删除本地快照）"), isOn: binding(\.showAdvancedActions))
            if cleanup.excludedPaths.isEmpty {
                LabeledContent(L("不再显示的项目"), value: L("无"))
            } else {
                DisclosureGroup(L("不再显示的项目（%@）", String(cleanup.excludedPaths.count))) {
                    ForEach(cleanup.excludedPaths, id: \.self) { path in
                        HStack {
                            Text((path as NSString).abbreviatingWithTildeInPath)
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button(L("恢复显示")) { restore(path) }.buttonStyle(.link)
                        }
                    }
                }
            }
        } header: {
            GlyphLabel(title: L("清理"), glyph: .disk)
        } footer: {
            Text(L("直接删除无法恢复，只作用于“安全”级别的缓存与日志；“需确认”的项目始终移到废纸篓。在清理列表中右键可选择“不再显示此项”。高级操作需要管理员密码，出现在清理窗口的“高级”页。"))
                .foregroundStyle(.secondary)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CleanupSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings.preferences.cleanup[keyPath: keyPath] },
            set: { settings.preferences.cleanup[keyPath: keyPath] = $0 }
        )
    }

    private func restore(_ path: String) {
        settings.preferences.cleanup.excludedPaths.removeAll { $0 == path }
    }
}
