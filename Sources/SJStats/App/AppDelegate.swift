import SJStatsCore
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: MonitorStore?
    private var statusBar: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.mainMenu = MainMenu.make()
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
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }
}
