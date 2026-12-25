import ServiceManagement
import SJStatsCore
import SwiftUI
import UserNotifications

/// 设置：菜单栏、刷新频率、登录时启动、告警。
struct SettingsView: View {
    let store: MonitorStore
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    private var settings: AppSettings { store.settings }

    var body: some View {
        form.id(settings.resolvedLanguage)
    }

    private var form: some View {
        Form {
            appearanceSection
            menuBarSection
            samplingSection
            generalSection
            UpdateSettingsSection(updates: UpdateController.shared)
            CleanupSettingsSection(settings: settings)
            AlertSettingsSection(settings: settings, notificationStatus: notificationStatus) {
                Task { await requestNotifications() }
            }
            recentAlertsSection
        }
        .formStyle(.grouped)
        .task { await refreshNotificationStatus() }
    }

    private var appearanceSection: some View {
        Section {
            Picker(L("语言"), selection: binding(\.language)) {
                ForEach(AppLanguage.allCases) { Text(Self.title(for: $0)).tag($0) }
            }
            Picker(L("主题"), selection: binding(\.appearance)) {
                ForEach(AppAppearance.allCases) { Text(Self.title(for: $0)).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            GlyphLabel(title: L("外观"), glyph: .settings)
        }
    }

    private static func title(for language: AppLanguage) -> String {
        switch language {
        case .system: L("跟随系统")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }

    private static func title(for appearance: AppAppearance) -> String {
        switch appearance {
        case .system: L("跟随系统")
        case .light: L("浅色")
        case .dark: L("深色")
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { settings.preferences[keyPath: keyPath] },
            set: { settings.preferences[keyPath: keyPath] = $0 }
        )
    }

    private var menuBarSection: some View {
        Section {
            ForEach(MenuBarItem.allCases.filter { $0 != .battery || store.hasBattery }) { item in
                Toggle(item.title, isOn: menuBarBinding(item))
                    .disabled(item == .location && !settings.preferences.showPublicIP)
            }
        } header: {
            GlyphLabel(title: L("菜单栏"), glyph: .overview)
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("至少保留一项；全部关闭时会保留 CPU。"))
                Text(settings.preferences.showPublicIP
                    ? L("IP 所在地显示当前公网出口的位置，连接代理时为代理出口的位置；开启后会在后台定期查询。")
                    : L("IP 所在地需要先在“通用”中打开“显示公网 IP”。"))
            }
            .foregroundStyle(.secondary)
        }
    }

    private var samplingSection: some View {
        Section {
            Picker(L("刷新频率"), selection: intervalBinding) {
                ForEach(Preferences.allowedIntervals, id: \.self) { Text(L("%@ 秒", String($0))).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            GlyphLabel(title: L("采样"), glyph: .refresh)
        } footer: {
            Text(L("作用于菜单栏与概览。面板或网络监控窗口打开时，进程与网络明细始终每秒刷新。"))
                .foregroundStyle(.secondary)
        }
    }

    private var generalSection: some View {
        Section {
            Toggle(L("登录时启动 SJStats"), isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            if settings.launchAtLoginStatus == .requiresApproval {
                HStack {
                    Text(L("需要在“系统设置 › 通用 › 登录项”中允许")).foregroundStyle(.orange)
                    Spacer()
                    Button(L("打开系统设置")) { SMAppService.openSystemSettingsLoginItems() }
                }
                .font(.system(size: 11))
            }
            if let error = settings.launchAtLoginError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
            }
            Toggle(L("显示公网 IP"), isOn: binding(\.showPublicIP))
        } header: {
            GlyphLabel(title: L("通用"), glyph: .settings)
        } footer: {
            Text(L("网络面板会向 api.ipify.org 查询本机的公网 IP，并向 api.ip.sb 查询它的大致位置；检测到代理（TUN、VPN 或系统代理）时，还会绕过代理经物理网卡查询真实出口，域名通过阿里公共 DNS（223.5.5.5）的 HTTPS 接口解析。面板打开或菜单栏显示 IP 所在地时每 5 分钟查询一次，代理开关变化时立即刷新，失败时会提前重试。关闭后不会发出任何外部请求。"))
                .foregroundStyle(.secondary)
        }
    }

    private var recentAlertsSection: some View {
        Section {
            if store.recentAlerts.isEmpty {
                Text(L("暂无告警")).foregroundStyle(.secondary)
            } else {
                ForEach(store.recentAlerts) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(event.title).fontWeight(.medium)
                            Spacer()
                            Text(event.date.formatted(date: .omitted, time: .standard))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Text(event.message).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            GlyphLabel(title: L("最近告警"), glyph: .alerts)
        }
    }

    private func menuBarBinding(_ item: MenuBarItem) -> Binding<Bool> {
        Binding(
            get: { settings.preferences.menuBarItems.contains(item) },
            set: { enabled in
                let current = settings.preferences.menuBarItems
                settings.preferences.menuBarItems = Preferences.normalized(
                    enabled ? current + [item] : current.filter { $0 != item }
                )
            }
        )
    }

    private var intervalBinding: Binding<Int> {
        Binding(
            get: { settings.preferences.sampleInterval },
            set: { settings.preferences.sampleInterval = $0 }
        )
    }

    private func requestNotifications() async {
        await store.notifier.requestAuthorization()
        notificationStatus = store.notifier.authorization
    }

    private func refreshNotificationStatus() async {
        await store.notifier.refreshAuthorization()
        notificationStatus = store.notifier.authorization
    }
}
