import Foundation

/// `ps -axo pid=,cputime=,rss=` 的一行。
public struct PsRecord: Sendable, Equatable {
    public let cpuTime: Double
    public let rssBytes: UInt64
}

public enum PsParser {
    /// 解析 `[[dd-]hh:]mm:ss.cc` 格式的累计 CPU 时间。
    public static func parseCPUTime(_ text: String) -> Double? {
        var remainder = Substring(text)
        var days = 0.0
        if let dash = remainder.firstIndex(of: "-") {
            guard let value = Double(remainder[..<dash]) else { return nil }
            days = value
            remainder = remainder[remainder.index(after: dash)...]
        }
        let parts = remainder.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap { Double($0) }
        guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        let seconds = numbers.reversed().enumerated().reduce(0.0) { sum, item in
            sum + item.element * pow(60, Double(item.offset))
        }
        return days * 86_400 + seconds
    }

    public static func parse(_ output: String) -> [Int32: PsRecord] {
        var records: [Int32: PsRecord] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 3,
                  let pid = Int32(fields[0]),
                  let cpuTime = parseCPUTime(String(fields[1])),
                  let rss = UInt64(fields[2])
            else { continue }
            records[pid] = PsRecord(cpuTime: cpuTime, rssBytes: rss * 1_024)
        }
        return records
    }
}

public enum ProcessCPUCalculator {
    /// 返回单核比例；缺少数据时为 nil，计数回退时为 0。
    public static func usage(previous: Double?, current: Double?, interval: Double) -> Double? {
        guard let previous, let current, interval > 0 else { return nil }
        return max(0, current - previous) / interval
    }
}

public enum BundlePath {
    private static let bundleMarkers = [".app/", ".xpc/", ".appex/", ".bundle/", ".framework/"]

    /// 路径中最外层 `.app` 的位置，例如 `/Applications/Google Chrome.app`。
    public static func outermostApp(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    public static func isBundled(_ path: String) -> Bool {
        bundleMarkers.contains { path.contains($0) }
    }
}

public enum ProcessNaming {
    /// 版本化安装目录中常见、没有辨识度的目录名。
    private static let genericDirectories: Set<String> = ["versions", "bin", "libexec", "current"]

    /// 一般取可执行文件名；文件名只是版本号（如 `2.1.312`）时改用内核进程名，
    /// 内核进程名也是版本号时，沿路径向上取第一个有意义的目录名。
    public static func displayName(path: String?, kernelName: String) -> String {
        guard let path else { return kernelName }
        let components = URL(fileURLWithPath: path).pathComponents.filter { $0 != "/" }
        guard let fileName = components.last, !fileName.isEmpty else { return kernelName }
        guard isVersion(fileName) else { return fileName }
        if !kernelName.isEmpty && !isVersion(kernelName) { return kernelName }
        let meaningful = components.dropLast().reversed().first { component in
            !isVersion(component) && !genericDirectories.contains(component.lowercased())
        }
        return meaningful ?? fileName
    }

    private static func isVersion(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isNumber || $0 == "." }
    }
}
