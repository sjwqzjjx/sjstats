import Foundation
import os
import SJStatsCore
import UserNotifications

/// 通过系统通知推送告警。没有 bundle 标识（直接运行命令行调试版）时不可用。
/// 点击内存或磁盘告警时打开清理窗口的对应页面（由 `onOpen` 处理）。
@MainActor
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    private nonisolated static let logger = Logger(subsystem: "com.sjstats.app", category: "Alerts")
    private nonisolated static let kindKey = "kind"

    /// 用户点击通知时回调。
    var onOpen: ((AlertKind) -> Void)?
    /// 用户点击“有新版本”通知时回调。
    var onOpenUpdate: (() -> Void)?
    private nonisolated static let updateKind = "update"

    override init() {
        super.init()
        center?.delegate = self
    }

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
        content.userInfo = [Self.kindKey: event.kind.rawValue]
        let request = UNNotificationRequest(identifier: event.id.uuidString, content: content, trigger: nil)
        center.add(request) { error in
            if let error {
                Self.logger.error("发送通知失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 后台发现新版本时提醒一次（同一版本使用固定标识，重复发送只会替换）。
    func postUpdate(version: String) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = L("SJStats 有新版本")
        content.body = L("%@ 已可更新，点击查看更新内容并安装。", version)
        content.userInfo = [Self.kindKey: Self.updateKind]
        let request = UNNotificationRequest(identifier: "update-\(version)", content: content, trigger: nil)
        center.add(request) { error in
            if let error {
                Self.logger.error("发送更新通知失败：\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let raw = response.notification.request.content.userInfo[Self.kindKey] as? String else { return }
        if raw == Self.updateKind {
            await MainActor.run { self.onOpenUpdate?() }
            return
        }
        guard let kind = AlertKind(rawValue: raw) else { return }
        await MainActor.run { self.onOpen?(kind) }
    }
}
