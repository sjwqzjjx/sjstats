import Foundation

public enum SystemInfoReader {
    public static func read() -> SystemInfo {
        SystemInfo(
            chipName: Sysctl.string("machdep.cpu.brand_string") ?? "Mac",
            modelIdentifier: Sysctl.string("hw.model") ?? "",
            physicalMemory: UInt64(max(0, Sysctl.integer("hw.memsize") ?? 0)),
            bootDate: Sysctl.date("kern.boottime")
        )
    }
}

/// 解析 `system_profiler SPHardwareDataType -json` 的输出。
public enum HardwareInfoParser {
    public static func machineName(fromJSON data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["SPHardwareDataType"] as? [[String: Any]],
              let name = items.first?["machine_name"] as? String
        else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 读取机型名（如 “Mac Studio”），约 0.1 秒，应在后台调用。
    public static func readMachineName() -> String? {
        CommandRunner.run("/usr/sbin/system_profiler", arguments: ["SPHardwareDataType", "-json"], timeout: 10)
            .flatMap { machineName(fromJSON: Data($0.utf8)) }
    }
}

extension SystemInfo {
    /// 面板头部显示的机型：有市场名称时用它，否则退回型号标识符。
    public func modelDisplayName(machineName: String?) -> String {
        machineName ?? modelIdentifier
    }
}
