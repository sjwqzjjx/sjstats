import AppKit
import SJStatsCore

/// 卸载用到的系统操作：移到废纸篓（必要时交给访达请求管理员授权）、卸载启动项、检查与退出运行中的应用。
enum UninstallServices {
    /// 判断应用是否在运行：任何一个同 bundle id 的实例都算。
    @Sendable
    static func isRunning(_ app: InstalledApp) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
    }

    /// 请求运行中的实例正常退出（应用会自行提示保存文档），最多等待 `timeout` 秒。返回是否已全部退出。
    @MainActor
    static func quit(_ app: InstalledApp, timeout: Duration = .seconds(8)) async -> Bool {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
        running.forEach { $0.terminate() }
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if running.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return running.allSatisfy(\.isTerminated)
    }

    /// 从当前用户的 launchd 域卸载启动项；没有加载或失败都忽略（随后照常移走 plist）。
    @Sendable
    static func unloadLaunchAgent(_ path: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())", path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            // launchctl 不可用时无需处理：plist 移走后，下次登录不会再加载。
        }
    }
}

/// 卸载用的移除方式：先以当前用户身份移到废纸篓；没有权限（如 root 拥有的 App Store 应用）时，
/// 交给访达移到废纸篓，由系统弹出管理员授权窗口。只移到废纸篓，不提供永久删除。
struct UninstallTrash: FileRemover {
    /// 用户在授权窗口点了“取消”。
    private static let userCancelled = -128
    private static let notAuthorized = -1743

    func moveToTrash(_ url: URL) throws {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch let error as CocoaError where [.fileWriteNoPermission, .fileWriteUnknown].contains(error.code) {
            // 访达会以管理员身份操作并解析别名，因此只用于应用本身，并在交给访达前再核对一次不是符号链接。
            // attributesOfItem 不跟随符号链接，类型为目录即说明不是链接。
            guard url.pathExtension == "app",
                  (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory
            else { throw error }
            try trashWithFinder(url)
        }
    }

    func delete(_ url: URL) throws {
        try moveToTrash(url)
    }

    private func trashWithFinder(_ url: URL) throws {
        let escaped = url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "tell application \"Finder\" to delete (POSIX file \"\(escaped)\" as alias)"
        guard let script = NSAppleScript(source: source) else {
            throw UninstallError(message: L("无法创建移到废纸篓的脚本"))
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        guard let error else { return }
        switch error[NSAppleScript.errorNumber] as? Int {
        case Self.userCancelled: throw UninstallError(message: L("已取消管理员授权"))
        case Self.notAuthorized:
            throw UninstallError(message: L("需要在“系统设置 › 隐私与安全性 › 自动化”中允许 SJStats 控制“访达”"))
        default: throw UninstallError(message: error[NSAppleScript.errorMessage] as? String ?? L("未知错误"))
        }
    }
}

struct UninstallError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
