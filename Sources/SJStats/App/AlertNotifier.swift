import Foundation
import os
import SJStatsCore
import UserNotifications

/// 通过系统通知推送告警。没有 bundle 标识（直接运行命令行调试版）时不可用。
@MainActor
final class AlertNotifier {
    private nonisolated static let logger = Logger(subsystem: "com.sjstats.app", category: "Alerts")

    private(set) var authorization: UNAuthorizationStatus = .notDetermined

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    var isAvailable: Bool { center != nil }

    /// 首次开启告警时请求授权。
    func requestAuthorization() async {
        guard let center else { return }
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            Self.logger.error("请求通知权限失败：\(error.localizedDescription, privacy: .public)")
        }
        await refreshAuthorization()
    }

    func refreshAuthorization() async {
        guard let center else { return }
        authorization = await center.notificationSettings().authorizationStatus
    }

    func post(_ event: AlertEvent) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.message
        content.sound = .default
        let request = UNNotificationRequest(identifier: event.id.uuidString, content: content, trigger: nil)
        center.add(request) { error in
            if let error {
                Self.logger.error("发送通知失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
