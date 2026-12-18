import SJStatsCore
import SwiftUI

enum PopoverTab: String, CaseIterable, Identifiable {
    case overview, processes, network, battery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: L("概览")
        case .processes: L("进程")
        case .network: L("网络")
        case .battery: L("电池")
        }
    }

    /// 面板上显示的页签：没有电池时不显示“电池”。
    static func visible(hasBattery: Bool) -> [PopoverTab] {
        allCases.filter { $0 != .battery || hasBattery }
    }

    var glyph: Glyph {
        switch self {
        case .overview: .overview
        case .processes: .processes
        case .network: .network
        case .battery: .battery
        }
    }
}

/// 弹出面板：头部信息、页签、内容、底部操作。
struct PopoverRootView: View {
    let store: MonitorStore
    @State private var tab: PopoverTab

    init(store: MonitorStore, initialTab: PopoverTab = .overview) {
        self.store = store
        _tab = State(initialValue: initialTab == .battery && !store.hasBattery ? .overview : initialTab)
    }

    var body: some View {
        VStack(spacing: 12) {
            HeaderView(store: store)
            TabBar(tabs: PopoverTab.visible(hasBattery: store.hasBattery), selection: $tab)
            content
            FooterView { SettingsWindow.shared.show(store: store) }
        }
        .padding(16)
        .frame(width: Theme.popoverWidth)
        // 不透明背景：系统弹出面板默认是半透明材质，浅色时会透出桌面的灰色。
        .background(Theme.panelBackground)
        // 面板以鼠标操作为主：不显示键盘焦点环，否则打开时首个按钮会一直带着蓝框。
        .focusEffectDisabled()
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .overview:
            OverviewView(store: store) { tab = .processes }
        case .processes:
            ProcessesView(store: store)
        case .network:
            NetworkAppsView(store: store) { NetworkMonitorWindow.shared.show(store: store) }
        case .battery:
            BatteryView(store: store)
        }
    }
}

private struct HeaderView: View {
    let store: MonitorStore

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.info.chipName)
                    .font(.system(size: 16, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .help(store.info.modelIdentifier)
            }
            Spacer()
            ThermalBadge(level: store.snapshot.thermal)
        }
    }

    private var subtitle: String {
        var parts = [store.info.modelDisplayName(machineName: store.machineName), Format.bytes(store.info.physicalMemory)]
        if let uptime = store.uptime {
            parts.append(L("已运行 ") + Format.uptime(uptime))
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

private struct ThermalBadge: View {
    let level: ThermalLevel

    var body: some View {
        let style = Theme.thermal(level)
        HStack(spacing: 5) {
            Circle().fill(style.color).frame(width: 7, height: 7)
            Text(L("热状态 %@", style.text))
                .font(.system(size: 11, weight: .medium))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(style.color.opacity(0.15)))
        .accessibilityElement(children: .combine)
    }
}

private struct TabBar: View {
    let tabs: [PopoverTab]
    @Binding var selection: PopoverTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                Button {
                    selection = tab
                } label: {
                    GlyphLabel(title: tab.title, glyph: tab.glyph, size: 15)
                        .font(.system(size: 12, weight: selection == tab ? .semibold : .regular))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if selection == tab {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Theme.selectedTab)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.track))
    }
}

private struct FooterView: View {
    let onOpenSettings: () -> Void

    /// 应用包中的版本号；直接运行调试版（没有 Info.plist）时只显示名称。
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "SJStats" }
        let build = info?["CFBundleVersion"] as? String
        return "SJStats \(version)" + (build.map { " (\($0))" } ?? "")
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(versionText)
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let version = UpdateController.shared.pendingVersion {
                Button {
                    UpdateController.shared.checkForUpdates()
                } label: {
                    Text(L("有新版本 %@", version))
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .foregroundStyle(.white)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
                .help(L("查看更新内容并安装"))
            }
            Spacer()
            Button(action: onOpenSettings) {
                GlyphImage(glyph: .settings, size: 15)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.track))
            }
            .buttonStyle(.plain)
            .help(L("设置"))
            .accessibilityLabel(L("设置"))
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                GlyphImage(glyph: .quit, size: 15)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.track))
            }
            .buttonStyle(.plain)
            .help(L("退出 SJStats"))
            .accessibilityLabel(L("退出 SJStats"))
        }
    }
}
