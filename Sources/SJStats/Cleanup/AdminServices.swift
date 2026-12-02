import AppKit
import SJStatsCore

/// 以管理员身份执行固定命令。系统会弹出密码框；命令文本只来自 `AdminCommand`。
enum AdminRunner {
    enum Outcome: Equatable {
        case succeeded
        case cancelled
        case failed(String)
    }

    /// 用户在密码框中点“取消”时的错误码。
    private static let userCancelled = -128
    private static let queue = DispatchQueue(label: "SJStats.admin", qos: .userInitiated)

    static func run(_ command: AdminCommand) async -> Outcome {
        guard let source = command.appleScriptSource else { return .failed(L("命令参数不合法")) }
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: execute(source)) }
        }
    }

    private static func execute(_ source: String) -> Outcome {
        guard let script = NSAppleScript(source: source) else { return .failed(L("无法创建脚本")) }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return .succeeded }
        if (error[NSAppleScript.errorNumber] as? Int) == userCancelled { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? L("未知错误"))
    }
}

/// 读取时间机器本地快照列表（不需要管理员权限）。
enum LocalSnapshotService {
    private static let queue = DispatchQueue(label: "SJStats.snapshots", qos: .userInitiated)

    static func list() async -> Result<[LocalSnapshot], SnapshotListError> {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: runList()) }
        }
    }

    struct SnapshotListError: Error, Equatable {
        let message: String
    }

    private static func runList() -> Result<[LocalSnapshot], SnapshotListError> {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = ["listlocalsnapshots", "/"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return .failure(SnapshotListError(message: error.localizedDescription))
        }
        // 先读完输出再等待退出，避免输出填满管道时互相等待。
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return .failure(SnapshotListError(message: L("tmutil 返回错误（%@）", String(process.terminationStatus))))
        }
        return .success(LocalSnapshotParser.parse(String(decoding: data, as: UTF8.self)))
    }
}
