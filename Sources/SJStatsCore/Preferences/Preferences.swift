import Foundation

/// 菜单栏可显示的指标，声明顺序即显示顺序。
/// 同一芯片的使用率与温度在菜单栏上合并为一格。
public enum MenuBarItem: String, Sendable, Equatable, CaseIterable, Codable, Identifiable {
    case cpu
    case cpuTemperature
    case gpu
    case gpuTemperature
    case memory
    case disk
    case fan
    case network
    /// 当前公网出口的所在地（经代理时为代理出口），紧跟在网速之后。
    case location
    case battery

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: L("CPU 使用率")
        case .cpuTemperature: L("CPU 温度")
        case .gpu: L("GPU 使用率")
        case .gpuTemperature: L("GPU 温度")
        case .memory: L("内存使用率")
        case .disk: L("SSD 使用率")
        case .fan: L("风扇转速")
        case .network: L("上下行网速")
        case .location: L("IP 所在地")
        case .battery: L("电池电量")
        }
    }

    /// 兼容旧版设置：`temperature` 即 CPU 温度；无法识别的值返回 nil。
    public init?(storedValue: String) {
        if storedValue == "temperature" {
            self = .cpuTemperature
        } else {
            self.init(rawValue: storedValue)
        }
    }
}

/// 用户偏好。解码时缺失或非法的字段回落到默认值，便于以后增加字段。
public struct Preferences: Sendable, Equatable, Codable {
    public static let allowedIntervals = [1, 2, 5]

    public var language: AppLanguage
    public var appearance: AppAppearance
    /// 网络面板是否查询并显示公网 IP（需要访问外部服务）。
    public var showPublicIP: Bool
    public var menuBarItems: [MenuBarItem]
    /// 秒，取值见 allowedIntervals；写入非法值时回落到 1 秒，避免采样循环忙等。
    public var sampleInterval: Int {
        didSet {
            if !Self.allowedIntervals.contains(sampleInterval) { sampleInterval = 1 }
        }
    }
    public var alerts: AlertSettings
    public var cleanup: CleanupSettings

    public init(
        menuBarItems: [MenuBarItem],
        sampleInterval: Int,
        alerts: AlertSettings,
        language: AppLanguage = .system,
        appearance: AppAppearance = .system,
        showPublicIP: Bool = true,
        cleanup: CleanupSettings = .default
    ) {
        self.language = language
        self.appearance = appearance
        self.showPublicIP = showPublicIP
        self.menuBarItems = Self.normalized(menuBarItems)
        self.sampleInterval = Self.allowedIntervals.contains(sampleInterval) ? sampleInterval : 1
        self.alerts = alerts
        self.cleanup = cleanup
    }

    public static let `default` = Preferences(
        menuBarItems: [.cpu, .memory, .disk, .network], sampleInterval: 1, alerts: .default
    )

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.default
        let storedItems = try container.decodeIfPresent([String].self, forKey: .menuBarItems)
        self.init(
            menuBarItems: storedItems.map { $0.compactMap(MenuBarItem.init(storedValue:)) } ?? fallback.menuBarItems,
            sampleInterval: try container.decodeIfPresent(Int.self, forKey: .sampleInterval) ?? fallback.sampleInterval,
            alerts: try container.decodeIfPresent(AlertSettings.self, forKey: .alerts) ?? fallback.alerts,
            language: (try? container.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? fallback.language,
            appearance: (try? container.decodeIfPresent(AppAppearance.self, forKey: .appearance)) ?? fallback.appearance,
            showPublicIP: (try? container.decodeIfPresent(Bool.self, forKey: .showPublicIP)) ?? fallback.showPublicIP,
            cleanup: (try? container.decodeIfPresent(CleanupSettings.self, forKey: .cleanup)) ?? fallback.cleanup
        )
    }

    /// 去重、按固定顺序排列；全部关闭时保留 CPU，避免菜单栏条目消失。
    public static func normalized(_ items: [MenuBarItem]) -> [MenuBarItem] {
        let chosen = MenuBarItem.allCases.filter(items.contains)
        return chosen.isEmpty ? [.cpu] : chosen
    }

    /// 菜单栏是否显示 IP 所在地：它依赖公网 IP 查询，查询关闭时不显示。
    public var showsLocationInMenuBar: Bool {
        showPublicIP && menuBarItems.contains(.location)
    }

    /// 菜单栏实际显示的项目；保留用户的选择，只在显示时去掉不可用的项。
    public var visibleMenuBarItems: [MenuBarItem] {
        showPublicIP ? menuBarItems : Self.normalized(menuBarItems.filter { $0 != .location })
    }
}

/// 界面主题。
public enum AppAppearance: String, Sendable, Equatable, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

public extension SensorDemand {
    /// 菜单栏各项需要的传感器。
    static func forMenuBar(_ items: [MenuBarItem]) -> SensorDemand {
        var demand: SensorDemand = []
        for item in items {
            switch item {
            case .cpuTemperature: demand.insert(.temperatures)
            case .gpu: demand.insert(.gpuUsage)
            case .gpuTemperature: demand.insert(.gpuTemperature)
            case .fan: demand.insert(.fans)
            case .battery: demand.insert(.battery)
            case .cpu, .memory, .disk, .network, .location: break
            }
        }
        return demand
    }
}
