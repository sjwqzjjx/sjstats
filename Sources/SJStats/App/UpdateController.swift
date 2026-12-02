import AppKit
import Observation
import SJStatsCore
import Sparkle

/// 自动更新（Sparkle 2）。更新源与公钥在 Info.plist（SUFeedURL、SUPublicEDKey）。
///
/// 菜单栏应用没有程序坞图标，后台检查到更新时不直接弹窗，而是“温和提醒”：
/// 面板底部显示“有新版本”，并发一条系统通知；用户点击后才打开 Sparkle 的更新窗口。
@MainActor
@Observable
final class UpdateController: NSObject {
    static let shared = UpdateController()

    /// 测试模式：后台检查并立即安装更新，事件写入该目录的 update-test.log。
    /// 只用于 `scripts/test-update.sh` 的端到端测试。
    nonisolated static let testDirectory = ProcessInfo.processInfo.environment["SJSTATS_UPDATE_TEST_DIR"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    }
    /// 测试用的更新源，只接受本机地址。
    private nonisolated static let feedOverride = UpdateFeed.validatedOverride(
        ProcessInfo.processInfo.environment["SJSTATS_FEED_URL"]
    )

    /// 后台发现、尚未处理的新版本（显示版本号）。
    private(set) var pendingVersion: String?
    private(set) var isStarted = false
    private(set) var startError: String?

    /// 后台发现新版本时回调（用于发系统通知）。
    @ObservationIgnored var onUpdateFound: ((String) -> Void)?
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    /// 设置变化后递增，让依赖 Sparkle 属性的视图刷新。
    private var revision = 0

    private var updater: SPUUpdater? { controller?.updater }

    /// 只有打包成 .app 且配置了更新源时才可用；直接运行调试版时不启动。
    var isAvailable: Bool { isStarted }

    var automaticallyChecks: Bool {
        get { _ = revision; return updater?.automaticallyChecksForUpdates ?? false }
        set { updater?.automaticallyChecksForUpdates = newValue; revision += 1 }
    }

    var automaticallyDownloads: Bool {
        get { _ = revision; return updater?.automaticallyDownloadsUpdates ?? false }
        set { updater?.automaticallyDownloadsUpdates = newValue; revision += 1 }
    }

    var lastCheck: Date? {
        _ = revision
        return updater?.lastUpdateCheckDate
    }

    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    func start() {
        guard controller == nil, Bundle.main.bundleIdentifier != nil,
              Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil || Self.feedOverride != nil
        else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        if Self.testDirectory != nil { controller.updater.automaticallyDownloadsUpdates = true }
        do {
            try controller.updater.start()
            isStarted = true
            Self.log("started \(Self.versionText)")
            if Self.testDirectory != nil { controller.updater.checkForUpdatesInBackground() }
        } catch {
            startError = error.localizedDescription
            Self.log("start-failed \(error.localizedDescription)")
        }
    }

    /// 用户主动检查更新（或查看已发现的更新）：先激活应用，Sparkle 的窗口才会出现在最前面。
    func checkForUpdates() {
        guard let controller else { return }
        NSApplication.shared.activate()
        controller.checkForUpdates(nil)
        revision += 1
    }

    private func updateFoundInBackground(_ version: String) {
        guard pendingVersion != version else { return }
        pendingVersion = version
        onUpdateFound?(version)
    }

    private func clearPending() {
        pendingVersion = nil
        revision += 1
    }

    /// 测试模式下把事件追加到 update-test.log。
    nonisolated static func log(_ line: String) {
        guard let directory = testDirectory else { return }
        let file = directory.appendingPathComponent("update-test.log")
        let data = Data("\(Date().ISO8601Format()) \(line)\n".utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: file)
        }
    }
}

// MARK: - SPUUpdaterDelegate

extension UpdateController: SPUUpdaterDelegate {
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        Self.feedOverride
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Self.log("found \(item.displayVersionString)")
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Self.log("no-update")
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        Self.log("abort \((error as NSError).description)")
    }

    nonisolated func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        Self.log("ready-to-install \(item.displayVersionString)")
        // 测试模式立即安装并重启；正常情况下按 Sparkle 默认行为在退出时安装。
        guard Self.testDirectory != nil else { return false }
        immediateInstallHandler()
        return true
    }
}

// MARK: - SPUStandardUserDriverDelegate（温和提醒）

extension UpdateController: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// 后台定时检查发现更新时：应用刚启动、处于前台（immediateFocus）才直接弹窗，否则交给我们提醒。
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        let version = update.displayVersionString
        Task { @MainActor in self.updateFoundInBackground(version) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        Task { @MainActor in self.clearPending() }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        Task { @MainActor in self.clearPending() }
    }
}
