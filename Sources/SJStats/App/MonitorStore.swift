import AppKit
import Foundation
import Observation
import SJStatsCore

/// 界面唯一的数据源：定时向 SystemMonitor 取快照并维护历史曲线。
@MainActor
@Observable
final class MonitorStore {
    static let historyLength = 60
    static let sampleInterval: Duration = .seconds(1)

    private(set) var snapshot: SystemSnapshot = .empty
    private(set) var cpuHistory = RingBuffer<Double>(capacity: historyLength)
    private(set) var downloadHistory = RingBuffer<Double>(capacity: historyLength)
    private(set) var uploadHistory = RingBuffer<Double>(capacity: historyLength)
    private(set) var processSnapshot: ProcessSnapshot = .empty
    private(set) var networkActivity: NetworkActivitySnapshot = .empty
    private(set) var lanSnapshot: LANSnapshot = .empty
    private(set) var networkOverview: NetworkOverview = .empty
    /// 公网出口；检测到代理时还包含绕过代理查到的真实出口。
    private(set) var publicAddress: PublicAddressReport?
    /// 电池详情：只在“电池”页打开时读取；没有内置电池时为 nil。
    private(set) var batteryDetails: BatteryDetails?
    /// 导出模式在没有电池的 Mac 上用演示读数展示界面；设置后不再读取真实数据。
    @ObservationIgnored var batteryOverride: BatteryDetails? {
        didSet { if let batteryOverride { batteryDetails = batteryOverride } }
    }
    @ObservationIgnored private var batteryTask: Task<Void, Never>?
    /// 启动时检查一次是否有内置电池（台式机没有，也不会中途出现）。
    static let batteryInstalled = BatteryDetailsReader.read() != nil
    /// 没有电池的 Mac 不显示“电池”页与菜单栏电量选项。
    var hasBattery: Bool { batteryOverride != nil || Self.batteryInstalled }
    /// 电池读数变化慢，“电池”页打开期间按此间隔刷新。
    static let batteryInterval: Duration = .seconds(5)
    private(set) var isScanningLAN = false
    /// 最近触发的告警，新的在前。
    private(set) var recentAlerts: [AlertEvent] = []
    let info: SystemInfo
    /// 机型市场名称（如 “Mac Studio”），启动后在后台读取。
    private(set) var machineName: String?
    let settings: AppSettings
    let notifier = AlertNotifier()

    static let recentAlertLimit = 20
    @ObservationIgnored private var alertEvaluator = AlertEvaluator()
    /// 每次系统快照更新后调用（菜单栏据此刷新）。
    @ObservationIgnored var onSnapshotUpdate: (() -> Void)?

    @ObservationIgnored private let monitor: SystemMonitor
    @ObservationIgnored private let processMonitor: ProcessMonitor
    @ObservationIgnored private let networkMonitor: NetworkActivityMonitor
    @ObservationIgnored private var samplingTask: Task<Void, Never>?
    @ObservationIgnored private var processTask: Task<Void, Never>?
    @ObservationIgnored private var networkTask: Task<Void, Never>?
    @ObservationIgnored private let lanMonitor = LANMonitor()
    @ObservationIgnored private var lanTask: Task<Void, Never>?
    @ObservationIgnored private var overviewTask: Task<Void, Never>?
    @ObservationIgnored private var publicIPTask: Task<Void, Never>?
    @ObservationIgnored private var publicIPAttemptedAt: Date?
    @ObservationIgnored private var publicIPFailures = 0
    @ObservationIgnored private var lastProxyKind: ProxyKind?
    @ObservationIgnored private var lastSensorDemand: SensorDemand = []

    /// 网卡概况在面板打开期间的刷新间隔。
    static let overviewInterval: Duration = .seconds(5)
    /// 检查代理开关与查询是否到期的间隔；实际查询间隔见 PublicIPRefreshPolicy。
    static let publicIPCheckInterval: Duration = .seconds(5)

    /// 局域网信息变化慢，网络监控窗口打开期间按此间隔刷新。
    static let lanInterval: Duration = .seconds(10)
    /// 需要逐秒刷新网络明细的界面（面板、监控窗口）。
    @ObservationIgnored private var networkDetailReasons: Set<String> = []
    @ObservationIgnored private var processReasons: Set<String> = []

    @ObservationIgnored private var runningAppsCache: [RunningAppInfo]?
    @ObservationIgnored private var runningAppsReadAt: Date?
    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    static let runningAppsMaxAge: TimeInterval = 30

    /// 无界面查看时的网络采样间隔：保持“本次”累计，同时降低开销。
    static let networkIdleInterval: Duration = .seconds(3)

    init(
        monitor: SystemMonitor = SystemMonitor(),
        processMonitor: ProcessMonitor = ProcessMonitor(),
        networkMonitor: NetworkActivityMonitor = NetworkActivityMonitor(),
        info: SystemInfo = SystemInfoReader.read(),
        settings: AppSettings
    ) {
        self.settings = settings
        self.monitor = monitor
        self.processMonitor = processMonitor
        self.networkMonitor = networkMonitor
        self.info = info
    }

    func start() {
        guard samplingTask == nil else { return }
        loadMachineName()
        restartNetworkLoop()
        updatePublicIPMonitoring()
        samplingTask = Task { [weak self, monitor] in
            while !Task.isCancelled {
                guard let demand = self?.sensorDemand else { break }
                let next = await monitor.sample(sensorDemand: demand)
                guard let self else { break }
                self.apply(next)
                try? await Task.sleep(for: .seconds(self.settings.preferences.sampleInterval))
            }
        }
    }

    func stop() {
        samplingTask?.cancel()
        samplingTask = nil
        networkTask?.cancel()
        networkTask = nil
        publicIPTask?.cancel()
        publicIPTask = nil
        processReasons.removeAll()
        processTask?.cancel()
        processTask = nil
    }

    /// 机型名称只随硬件变化：按型号标识符缓存，缓存命中时不再调用 system_profiler。
    private func loadMachineName() {
        let key = "machineName." + info.modelIdentifier
        if let cached = UserDefaults.standard.string(forKey: key) {
            machineName = cached
            return
        }
        Task { [weak self] in
            let name = await Task.detached(priority: .utility) { HardwareInfoParser.readMachineName() }.value
            guard let self, let name else { return }
            self.machineName = name
            UserDefaults.standard.set(name, forKey: key)
        }
    }

    /// “电池”页打开期间读取电池详情，关闭时停止。
    func setBatteryMonitoring(_ active: Bool) {
        batteryTask?.cancel()
        batteryTask = nil
        guard active, batteryOverride == nil else { return }
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                let details = await Task.detached(priority: .utility) { BatteryDetailsReader.read() }.value
                guard !Task.isCancelled, let self else { break }
                self.batteryDetails = details
                try? await Task.sleep(for: Self.batteryInterval)
            }
        }
    }

    /// 需要读取的传感器：面板打开时全部读取；否则只读菜单栏显示的项与温度告警用到的项。
    var sensorDemand: SensorDemand {
        if overviewTask != nil { return .all }
        let preferences = settings.preferences
        var demand = SensorDemand.forMenuBar(preferences.menuBarItems)
        if preferences.alerts.temperatureEnabled { demand.insert(.temperatures) }
        return demand
    }

    /// 需求变多时（面板打开、菜单栏新增项）立即补读传感器，避免等下一轮采样时显示空白。
    func refreshSensorsIfNeeded() {
        let demand = sensorDemand
        guard !lastSensorDemand.isSuperset(of: demand) else {
            lastSensorDemand = demand
            return
        }
        lastSensorDemand = demand
        Task { [weak self, monitor] in
            let sensors = await monitor.refreshSensors(demand: demand)
            guard let self, self.snapshot.timestamp != .distantPast else { return }
            self.snapshot = self.snapshot.replacingSensors(sensors)
            self.onSnapshotUpdate?()
        }
    }

    /// 面板打开期间刷新网卡概况与公网 IP。
    func setOverviewMonitoring(_ active: Bool) {
        overviewTask?.cancel()
        overviewTask = nil
        defer {
            refreshSensorsIfNeeded()
            updatePublicIPMonitoring()
        }
        guard active else { return }
        overviewTask = Task { [weak self] in
            while !Task.isCancelled {
                let overview = await Task.detached(priority: .utility) { NetworkOverviewReader.read() }.value
                guard !Task.isCancelled, let self else { break }
                self.networkOverview = overview
                try? await Task.sleep(for: Self.overviewInterval)
            }
        }
    }

    /// 面板打开或菜单栏显示所在地时持续刷新公网出口，否则停止；设置变化后调用。
    func updatePublicIPMonitoring() {
        let preferences = settings.preferences
        guard preferences.showPublicIP, overviewTask != nil || preferences.showsLocationInMenuBar else {
            publicIPTask?.cancel()
            publicIPTask = nil
            if !preferences.showPublicIP {
                publicAddress = nil
                publicIPAttemptedAt = nil
                publicIPFailures = 0
            }
            return
        }
        guard publicIPTask == nil else { return }
        publicIPTask = Task { [weak self] in
            while !Task.isCancelled {
                let proxy = await Task.detached(priority: .utility) { ProxyDetector.current() }.value
                guard !Task.isCancelled, let self else { break }
                await self.refreshPublicIPIfNeeded(proxy: proxy)
                try? await Task.sleep(for: Self.publicIPCheckInterval)
            }
        }
    }

    /// 代理开关变化时立即重新查询，其余时间按 PublicIPRefreshPolicy 的节奏。
    private func refreshPublicIPIfNeeded(proxy: ProxyKind?) async {
        let proxyChanged = proxy != lastProxyKind
        guard PublicIPRefreshPolicy.isDue(
            lastAttempt: publicIPAttemptedAt, failures: publicIPFailures, proxyChanged: proxyChanged, now: Date()
        ) else { return }
        publicIPAttemptedAt = Date()
        lastProxyKind = proxy
        let report = await PublicAddressFetcher.fetch(proxy: proxy)
        guard !Task.isCancelled else {
            // 查询被中途取消（面板关闭），不算失败，下次立即重查。
            publicIPAttemptedAt = nil
            return
        }
        defer { onSnapshotUpdate?() }
        guard let report else {
            publicIPFailures = proxyChanged ? 1 : publicIPFailures + 1
            // 代理开关变化后旧出口已不可信，宁可显示为空。
            if proxyChanged { publicAddress = nil }
            return
        }
        // 单项失败时沿用上一次的结果（例如位置或真实出口暂时查不到）。
        let previous = publicAddress
        let visible = report.visible.summary() == nil && previous?.visible.ip == report.visible.ip
            ? previous!.visible : report.visible
        publicIPFailures = visible.summary() == nil ? (proxyChanged ? 1 : publicIPFailures + 1) : 0
        let direct = proxy == nil ? nil : (report.direct ?? previous?.direct)
        publicAddress = PublicAddressReport(visible: visible, direct: direct, proxy: proxy)
    }

    /// 网络监控窗口打开期间刷新局域网设备与主机名。
    func setLANMonitoring(_ active: Bool) {
        lanTask?.cancel()
        lanTask = nil
        guard active else { return }
        lanTask = Task { [weak self, lanMonitor] in
            while !Task.isCancelled {
                guard let activity = self?.networkActivity else { break }
                let next = await lanMonitor.sample(activity: activity)
                guard !Task.isCancelled, let self else { break }
                self.lanSnapshot = next
                try? await Task.sleep(for: Self.lanInterval)
            }
        }
    }

    /// 扫描局域网：发送探测包，稍候再读 ARP 表。返回 false 表示网段过大或网络不可用。
    func scanLAN() async -> Bool {
        guard !isScanningLAN else { return true }
        isScanningLAN = true
        defer { isScanningLAN = false }
        guard await lanMonitor.scan() else { return false }
        try? await Task.sleep(for: .seconds(2))
        lanSnapshot = await lanMonitor.sample(activity: networkActivity)
        return true
    }

    /// 某个界面开始或停止查看网络明细；有任一界面在看时逐秒采样。
    func setNetworkDetail(_ reason: String, visible: Bool) {
        let changed = visible ? networkDetailReasons.insert(reason).inserted : networkDetailReasons.remove(reason) != nil
        if changed || networkTask == nil { restartNetworkLoop() }
    }

    /// 重新启动网络采样循环，使新的间隔立即生效（变为逐秒时马上采一次）。
    private func restartNetworkLoop() {
        networkTask?.cancel()
        let detail = !networkDetailReasons.isEmpty
        let interval = detail ? Self.sampleInterval : Self.networkIdleInterval
        networkTask = Task { [weak self, networkMonitor] in
            while !Task.isCancelled {
                guard let apps = self?.runningApps() else { break }
                let next = await networkMonitor.sample(runningApps: apps, includeConnections: detail)
                guard !Task.isCancelled, let self else { break }
                self.networkActivity = next
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// 进程采样较重（约 20–30 ms/次），只在有界面查看时进行（面板、内存优化页）。
    func setProcessSampling(_ active: Bool, reason: String = "popover") {
        let changed = active ? processReasons.insert(reason).inserted : processReasons.remove(reason) != nil
        guard changed || !active else { return }
        guard !processReasons.isEmpty else {
            processTask?.cancel()
            processTask = nil
            return
        }
        guard processTask == nil else { return }
        processTask = Task { [weak self, processMonitor] in
            // 关闭期间的旧基线会让首轮 CPU 变成长时间平均值，先丢弃。
            await processMonitor.resetBaseline()
            var delay = Self.firstProcessDelay
            while !Task.isCancelled {
                guard let apps = self?.runningApps() else { break }
                let next = await processMonitor.sample(runningApps: apps)
                guard !Task.isCancelled, let self else { break }
                self.processSnapshot = next
                try? await Task.sleep(for: delay)
                delay = Self.sampleInterval
            }
        }
    }

    /// 首轮只建立 CPU 基线，缩短第二轮的等待让数值尽快出现。
    private static let firstProcessDelay: Duration = .milliseconds(500)

    /// 运行中的应用列表在主线程读取较慢（逐个取 bundleURL、名称），网络与进程采样每秒都要用，
    /// 因此缓存起来：应用启动或退出时作废，另设最长有效期兜底（激活策略变化没有通知）。
    private func runningApps() -> [RunningAppInfo] {
        let now = Date()
        if let runningAppsCache, let runningAppsReadAt,
           now.timeIntervalSince(runningAppsReadAt) < Self.runningAppsMaxAge {
            return runningAppsCache
        }
        observeWorkspaceIfNeeded()
        let fresh = Self.readRunningApps()
        runningAppsCache = fresh
        runningAppsReadAt = now
        return fresh
    }

    private func observeWorkspaceIfNeeded() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
            .map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.runningAppsCache = nil }
                }
            }
    }

    private static func readRunningApps() -> [RunningAppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy != .prohibited, let bundle = app.bundleURL else { return nil }
            let name = app.localizedName ?? bundle.deletingPathExtension().lastPathComponent
            return RunningAppInfo(pid: app.processIdentifier, name: name, bundlePath: bundle.path)
        }
    }

    /// 运行时长随每次采样刷新。
    var uptime: TimeInterval? {
        guard let boot = info.bootDate else { return nil }
        let now = snapshot.timestamp == .distantPast ? Date() : snapshot.timestamp
        return now.timeIntervalSince(boot)
    }

    private func apply(_ next: SystemSnapshot) {
        snapshot = next
        onSnapshotUpdate?()
        let events = alertEvaluator.evaluate(next, settings: settings.preferences.alerts, now: next.timestamp)
        for event in events {
            notifier.post(event)
        }
        if !events.isEmpty {
            recentAlerts = Array((events.reversed() + recentAlerts).prefix(Self.recentAlertLimit))
        }
        if let cpu = next.cpu {
            cpuHistory = cpuHistory.appending(cpu.total)
        }
        if let network = next.network {
            downloadHistory = downloadHistory.appending(network.downloadPerSecond)
            uploadHistory = uploadHistory.appending(network.uploadPerSecond)
        }
    }
}
