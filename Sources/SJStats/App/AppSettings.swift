import AppKit
import Foundation
import Observation
import os
import ServiceManagement
import SJStatsCore

/// 用户偏好（UserDefaults 持久化）与登录时启动。
@MainActor
@Observable
final class AppSettings {
    private static let storageKey = "preferences.v1"
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "Settings")

    var preferences: Preferences {
        didSet {
            save()
            if preferences.language != oldValue.language || preferences.appearance != oldValue.appearance {
                applyLanguageAndAppearance()
            }
        }
    }

    private(set) var launchAtLoginStatus: SMAppService.Status
    private(set) var launchAtLoginError: String?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = Self.load(from: defaults)
        launchAtLoginStatus = SMAppService.mainApp.status
        applyLanguageAndAppearance()
    }

    /// 实际生效的界面语言（“跟随系统”已解析）。
    var resolvedLanguage: ResolvedLanguage { Localizer.resolve(preferences.language) }

    /// 立即切换界面语言与主题；主题作用于整个应用（面板、窗口），菜单栏仍跟随系统。
    private func applyLanguageAndAppearance() {
        Localizer.language = Localizer.resolve(preferences.language)
        NSApplication.shared.appearance = switch preferences.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    var launchAtLogin: Bool {
        launchAtLoginStatus == .enabled || launchAtLoginStatus == .requiresApproval
    }

    /// register/unregister 经 XPC 与系统服务通信，放到后台执行，完成后回主线程更新状态。
    func setLaunchAtLogin(_ enabled: Bool) {
        Task {
            let message = await Task.detached { () -> String? in
                do {
                    if enabled {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let message {
                Self.logger.error("设置登录时启动失败：\(message, privacy: .public)")
                launchAtLoginError = L("设置失败：%@", message)
            } else {
                launchAtLoginError = nil
            }
            launchAtLoginStatus = SMAppService.mainApp.status
        }
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = SMAppService.mainApp.status
    }

    private func save() {
        do {
            defaults.set(try JSONEncoder().encode(preferences), forKey: Self.storageKey)
        } catch {
            Self.logger.error("保存设置失败：\(error.localizedDescription, privacy: .public)")
        }
    }

    private static func load(from defaults: UserDefaults) -> Preferences {
        guard let data = defaults.data(forKey: storageKey) else { return .default }
        do {
            return try JSONDecoder().decode(Preferences.self, from: data)
        } catch {
            logger.error("读取设置失败，使用默认值：\(error.localizedDescription, privacy: .public)")
            return .default
        }
    }
}
