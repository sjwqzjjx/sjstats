import Foundation

/// 需要管理员密码的操作。只生成固定的命令文本，参数逐个校验，绝不拼接任意字符串。
/// 由界面侧通过 AppleScript 的 `do shell script … with administrator privileges` 执行，系统会弹出密码框。
public enum AdminCommand: Sendable, Equatable {
    /// 清除磁盘文件缓存（`/usr/sbin/purge`）。
    case purge
    /// 删除指定日期的时间机器本地快照。
    case deleteLocalSnapshots([String])

    /// 要执行的 shell 命令；参数不合法时为 nil。
    public var shellCommand: String? {
        switch self {
        case .purge:
            return "/usr/sbin/purge"
        case let .deleteLocalSnapshots(dates):
            guard !dates.isEmpty, dates.allSatisfy(LocalSnapshot.isValidDateString) else { return nil }
            return dates.map { "/usr/bin/tmutil deletelocalsnapshots \($0)" }.joined(separator: "; ")
        }
    }

    public var appleScriptSource: String? {
        guard let command = shellCommand else { return nil }
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }
}

/// 一个时间机器本地快照。
public struct LocalSnapshot: Sendable, Equatable, Identifiable {
    /// 形如 2026-12-01-101530，也是 `tmutil deletelocalsnapshots` 的参数。
    public let dateString: String
    public let date: Date?

    public var id: String { dateString }

    public init(dateString: String) {
        self.dateString = dateString
        date = Self.formatter.date(from: dateString)
    }

    static func isValidDateString(_ value: String) -> Bool {
        value.wholeMatch(of: /\d{4}-\d{2}-\d{2}-\d{6}/) != nil
    }

    private nonisolated(unsafe) static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }()
}

/// 解析 `tmutil listlocalsnapshots /` 的输出。只保留时间机器快照，系统更新等快照无法用 tmutil 删除。
public enum LocalSnapshotParser {
    public static func parse(_ output: String) -> [LocalSnapshot] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let name = line.trimmingCharacters(in: .whitespaces)
            guard let match = name.wholeMatch(of: /com\.apple\.TimeMachine\.(\d{4}-\d{2}-\d{2}-\d{6})\.local/) else {
                return nil
            }
            return LocalSnapshot(dateString: String(match.1))
        }
    }
}
