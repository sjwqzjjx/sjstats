import Foundation

/// 核心类别，对应 `hw.perflevelN.name`。
public enum CoreKind: String, Sendable, Equatable, CaseIterable {
    case superCore
    case performance
    case efficiency
    case unknown

    /// 根据 sysctl 返回的名称映射核心类别。
    public init(perfLevelName: String) {
        switch perfLevelName.lowercased() {
        case "super": self = .superCore
        case "performance": self = .performance
        case "efficiency": self = .efficiency
        default: self = .unknown
        }
    }
}

/// 单个逻辑核心的负载。
public struct CoreLoad: Sendable, Equatable, Identifiable {
    public let id: Int
    public let kind: CoreKind
    /// 0...1
    public let usage: Double

    public init(id: Int, kind: CoreKind, usage: Double) {
        self.id = id
        self.kind = kind
        self.usage = usage
    }
}

/// CPU 使用情况，所有比例都在 0...1。
public struct CPUUsage: Sendable, Equatable {
    public let total: Double
    public let user: Double
    public let system: Double
    public let cores: [CoreLoad]

    public init(total: Double, user: Double, system: Double, cores: [CoreLoad]) {
        self.total = total
        self.user = user
        self.system = system
        self.cores = cores
    }

    public static let zero = CPUUsage(total: 0, user: 0, system: 0, cores: [])
}

/// 1、5、15 分钟平均负载。
public struct LoadAverage: Sendable, Equatable {
    public let one: Double
    public let five: Double
    public let fifteen: Double

    public init(one: Double, five: Double, fifteen: Double) {
        self.one = one
        self.five = five
        self.fifteen = fifteen
    }
}

/// 内存压力等级，对应 `kern.memorystatus_vm_pressure_level`。
public enum MemoryPressureLevel: Sendable, Equatable {
    case normal
    case warning
    case critical

    public init(rawLevel: Int64) {
        switch rawLevel {
        case 4: self = .critical
        case 2: self = .warning
        default: self = .normal
        }
    }
}

/// 内存使用情况（单位：字节），口径与“活动监视器”一致。
public struct MemoryUsage: Sendable, Equatable {
    public let total: UInt64
    public let app: UInt64
    public let wired: UInt64
    public let compressed: UInt64
    public let pressureLevel: MemoryPressureLevel
    /// 0...1，取 100 - memorystatus_level。
    public let pressure: Double
    /// 交换文件已用与总量（字节）。
    public let swapUsed: UInt64
    public let swapTotal: UInt64
    /// 文件缓存（文件页）：内存紧张时系统可直接回收。
    public let fileCache: UInt64
    /// 应用标记为可清除的内存。
    public let purgeable: UInt64

    public init(
        total: UInt64,
        app: UInt64,
        wired: UInt64,
        compressed: UInt64,
        pressureLevel: MemoryPressureLevel,
        pressure: Double,
        swapUsed: UInt64 = 0,
        swapTotal: UInt64 = 0,
        fileCache: UInt64 = 0,
        purgeable: UInt64 = 0
    ) {
        self.total = total
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.pressureLevel = pressureLevel
        self.pressure = pressure
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
        self.fileCache = fileCache
        self.purgeable = purgeable
    }

    public var used: UInt64 { min(total, app + wired + compressed) }
    public var available: UInt64 { total - used }
    public var usedRatio: Double { total == 0 ? 0 : Double(used) / Double(total) }

    /// 内存使用率的显示文字。菜单栏与概览面板共用，保证两处一致。
    public var usedPercentText: String { Format.percent(usedRatio) }
}

/// 启动卷容量与全部块设备的读写速率。
public struct DiskUsage: Sendable, Equatable {
    public let total: UInt64
    public let available: UInt64
    public let readPerSecond: Double
    public let writePerSecond: Double

    public init(total: UInt64, available: UInt64, readPerSecond: Double, writePerSecond: Double) {
        self.total = total
        self.available = available
        self.readPerSecond = readPerSecond
        self.writePerSecond = writePerSecond
    }

    public var used: UInt64 { total > available ? total - available : 0 }
    public var usedRatio: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

/// 网络速率与本次启动累计量。
public struct NetworkUsage: Sendable, Equatable {
    public let downloadPerSecond: Double
    public let uploadPerSecond: Double
    public let sessionDownloaded: UInt64
    public let sessionUploaded: UInt64
    /// 各物理网卡的速率。
    public let interfaces: [InterfaceRate]

    public init(
        downloadPerSecond: Double,
        uploadPerSecond: Double,
        sessionDownloaded: UInt64,
        sessionUploaded: UInt64,
        interfaces: [InterfaceRate] = []
    ) {
        self.downloadPerSecond = downloadPerSecond
        self.uploadPerSecond = uploadPerSecond
        self.sessionDownloaded = sessionDownloaded
        self.sessionUploaded = sessionUploaded
        self.interfaces = interfaces
    }

    public static let zero = NetworkUsage(
        downloadPerSecond: 0, uploadPerSecond: 0, sessionDownloaded: 0, sessionUploaded: 0
    )
}

/// 系统热状态，对应 `ProcessInfo.ThermalState`。
public enum ThermalLevel: Sendable, Equatable {
    case nominal
    case fair
    case serious
    case critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

/// 一次采样的全部结果。某项采样失败时对应字段为 nil。
public struct SystemSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let cpu: CPUUsage?
    public let loadAverage: LoadAverage?
    public let memory: MemoryUsage?
    public let disk: DiskUsage?
    public let network: NetworkUsage?
    public let thermal: ThermalLevel
    public let sensors: SensorReadings

    public init(
        timestamp: Date,
        cpu: CPUUsage?,
        loadAverage: LoadAverage?,
        memory: MemoryUsage?,
        disk: DiskUsage?,
        network: NetworkUsage?,
        thermal: ThermalLevel,
        sensors: SensorReadings = .empty
    ) {
        self.timestamp = timestamp
        self.cpu = cpu
        self.loadAverage = loadAverage
        self.memory = memory
        self.disk = disk
        self.network = network
        self.thermal = thermal
        self.sensors = sensors
    }

    /// 换上新的传感器读数，其余不变。
    public func replacingSensors(_ sensors: SensorReadings) -> SystemSnapshot {
        SystemSnapshot(
            timestamp: timestamp, cpu: cpu, loadAverage: loadAverage, memory: memory,
            disk: disk, network: network, thermal: thermal, sensors: sensors
        )
    }

    public static let empty = SystemSnapshot(
        timestamp: .distantPast,
        cpu: nil,
        loadAverage: nil,
        memory: nil,
        disk: nil,
        network: nil,
        thermal: .nominal
    )
}

/// 静态的机器信息。
public struct SystemInfo: Sendable, Equatable {
    public let chipName: String
    public let modelIdentifier: String
    public let physicalMemory: UInt64
    public let bootDate: Date?

    public init(chipName: String, modelIdentifier: String, physicalMemory: UInt64, bootDate: Date?) {
        self.chipName = chipName
        self.modelIdentifier = modelIdentifier
        self.physicalMemory = physicalMemory
        self.bootDate = bootDate
    }
}
