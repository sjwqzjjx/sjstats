import SJStatsCore
import SwiftUI
import UserNotifications

/// 告警设置：开关、阈值、持续时长与冷却时间。
struct AlertSettingsSection: View {
    let settings: AppSettings
    let notificationStatus: UNAuthorizationStatus
    let onRequestNotifications: () -> Void

    private static let sustainOptions: [TimeInterval] = [10, 30, 60, 120]
    private static let cooldownOptions: [TimeInterval] = [300, 600, 1_800, 3_600]

    var body: some View {
        Section {
            ruleToggle(L("CPU 使用率过高"), \.cpuEnabled)
            if settings.preferences.alerts.cpuEnabled {
                thresholdSlider(\.cpuThreshold, range: 0.5...1, step: 0.05) { Format.percent($0) }
            }
            ruleToggle(L("内存压力升高（警告或严重）"), \.memoryEnabled)
            ruleToggle(L("CPU 温度过高"), \.temperatureEnabled)
            if settings.preferences.alerts.temperatureEnabled {
                thresholdSlider(\.temperatureThreshold, range: 70...105, step: 1) { Format.temperature($0) }
            }
            ruleToggle(L("磁盘空间不足"), \.diskEnabled)
            if settings.preferences.alerts.diskEnabled {
                thresholdSlider(\.diskThreshold, range: 0.7...0.99, step: 0.01) { Format.percent($0) }
            }
            Picker(L("持续多久才提醒"), selection: binding(\.sustain)) {
                ForEach(Self.sustainOptions, id: \.self) { Text(L("%@ 秒", String(Int($0)))).tag($0) }
            }
            Picker(L("同类提醒间隔"), selection: binding(\.cooldown)) {
                ForEach(Self.cooldownOptions, id: \.self) { Text(L("%@ 分钟", String(Int($0) / 60))).tag($0) }
            }
            notificationRow
        } header: {
            GlyphLabel(title: L("告警"), glyph: .alerts)
        } footer: {
            Text(L("条件持续达到设定时长才会提醒，同类提醒在间隔内不重复。")).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var notificationRow: some View {
        switch notificationStatus {
        case .authorized, .provisional, .ephemeral:
            Label(L("已允许系统通知"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .denied:
            Text(L("系统通知已被关闭，请在“系统设置 › 通知 › SJStats”中开启。")).foregroundStyle(.orange)
        default:
            HStack {
                Text(L("告警通过系统通知推送"))
                Spacer()
                Button(L("允许通知"), action: onRequestNotifications)
            }
        }
    }

    private func ruleToggle(_ title: String, _ keyPath: WritableKeyPath<AlertSettings, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { settings.preferences.alerts[keyPath: keyPath] },
            set: { enabled in
                settings.preferences.alerts[keyPath: keyPath] = enabled
                if enabled && notificationStatus == .notDetermined { onRequestNotifications() }
            }
        ))
    }

    private func thresholdSlider(
        _ keyPath: WritableKeyPath<AlertSettings, Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: @escaping (Double) -> String
    ) -> some View {
        HStack {
            Text(L("阈值")).foregroundStyle(.secondary)
            Slider(value: binding(keyPath), in: range, step: step)
            Text(format(settings.preferences.alerts[keyPath: keyPath]))
                .monospacedDigit()
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.leading, 16)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AlertSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settings.preferences.alerts[keyPath: keyPath] },
            set: { settings.preferences.alerts[keyPath: keyPath] = $0 }
        )
    }
}
