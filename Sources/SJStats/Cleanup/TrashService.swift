import AppKit
import SJStatsCore

/// 通过访达清空废纸篓。沙盒外读不到 ~/.Trash（受隐私保护），因此交给访达执行；
/// 首次会弹出“自动化”授权，需要 Info.plist 的 NSAppleEventsUsageDescription 与 apple-events 权限。
enum TrashService {
    enum State: Equatable {
        case idle
        case emptying
        case done
        case failed(String)
    }

    /// 用户拒绝自动化授权时 AppleScript 返回的错误码。
    private static let notAuthorized = -1743
    private static let queue = DispatchQueue(label: "SJStats.trash", qos: .userInitiated)

    static func emptyTrash() async -> State {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: run()) }
        }
    }

    private static func run() -> State {
        guard let script = NSAppleScript(source: #"tell application "Finder" to empty trash"#) else {
            return .failed(L("无法创建清空废纸篓的脚本"))
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return .done }
        if (error[NSAppleScript.errorNumber] as? Int) == notAuthorized {
            return .failed(L("需要在“系统设置 › 隐私与安全性 › 自动化”中允许 SJStats 控制“访达”"))
        }
        let message = error[NSAppleScript.errorMessage] as? String ?? L("未知错误")
        return .failed(L("清空废纸篓失败：%@", message))
    }
}
