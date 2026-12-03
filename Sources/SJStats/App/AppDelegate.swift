import SJStatsCore
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: MonitorStore?
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.mainMenu = MainMenu.make()
        if UpdateController.testDirectory != nil {
            // 更新测试模式：不显示菜单栏条目，只跑更新流程。
            UpdateController.shared.start()
            return
        }
        let store = MonitorStore(settings: AppSettings())
        store.start()
        self.store = store
        if let directory = SnapshotExporter.exportDirectory {
            if ProcessInfo.processInfo.environment["SJSTATS_EXPORT_LANGUAGE"] == "en" {
                Localizer.language = .english
            }
            store.setProcessSampling(true)
            store.setNetworkDetail("export", visible: true)
            store.setLANMonitoring(true)
            store.setOverviewMonitoring(true)
            // 没有电池的 Mac 可设置 SJSTATS_EXPORT_BATTERY_DEMO=1，用演示读数截取“电池”页与菜单栏电量。
            if MonitorStore.batteryInstalled {
                store.setBatteryMonitoring(true)
            } else if ProcessInfo.processInfo.environment["SJSTATS_EXPORT_BATTERY_DEMO"] == "1" {
                store.batteryOverride = .sample
            }
            // 等两轮采样，保证有差值数据和一段曲线。
            Task {
                try? await Task.sleep(for: .seconds(4))
                SnapshotExporter.export(store: store, to: directory)
                await SnapshotExporter.exportWindows(store: store, to: directory)
                await SnapshotExporter.exportRealPopover(store: store, to: directory)
                try? SnapshotExporter.networkReport(store.networkActivity)
                    .write(to: directory.appendingPathComponent("network-after.txt"), atomically: true, encoding: .utf8)
                NSApplication.shared.terminate(nil)
            }
            return
        }
        statusBar = StatusBarController(store: store)
        startUpdates(notifier: store.notifier)
        store.notifier.onOpen = { [weak store] kind in
            guard let store else { return }
            switch kind {
            case .memory: CleanupWindow.shared.show(store: store, page: .memory)
            case .disk: CleanupWindow.shared.show(store: store, page: .disk)
            case .cpu, .temperature: break
            }
        }
    }

    /// 启动自动更新；后台发现新版本时发系统通知，点击通知打开更新窗口。
    private func startUpdates(notifier: AlertNotifier) {
        let updates = UpdateController.shared
        updates.onUpdateFound = { [weak notifier] version in notifier?.postUpdate(version: version) }
        notifier.onOpenUpdate = { updates.checkForUpdates() }
        updates.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }
}
