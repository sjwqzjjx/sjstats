import AppKit
import Darwin
import SJStatsCore

/// 结束进程。应用组优先走 NSRunningApplication，让应用有机会保存数据。
@MainActor
enum ProcessTerminator {
    enum Mode {
        /// SIGTERM / terminate()
        case graceful
        /// SIGKILL / forceTerminate()
        case force
    }

    enum Failure: Error, Equatable {
        case protected(String)
        case permissionDenied(String)
        case refused(String)
        case changed(String)

        var message: String {
            switch self {
            case let .protected(name): L("“%@”是受保护的进程，不能结束", name)
            case let .permissionDenied(name): L("没有权限结束“%@”，它属于其他用户", name)
            case let .refused(name): L("“%@”拒绝退出，可尝试强制结束", name)
            case let .changed(name): L("“%@”已经退出或已变化，请刷新后重试", name)
            }
        }
    }

    static func isProtected(pid: Int32) -> Bool {
        pid <= 1 || pid == getpid()
    }

    static func terminate(_ group: ProcessGroup, mode: Mode) -> Failure? {
        if group.processes.contains(where: { isProtected(pid: $0.pid) }) {
            return .protected(group.name)
        }
        guard group.canTerminate else { return .permissionDenied(group.name) }

        if let appPid = group.appPid, let app = NSRunningApplication(processIdentifier: appPid) {
            // 确认 pid 仍是快照中的那个应用进程，避免 pid 复用后误结束其他应用。
            guard let appEntry = group.processes.first(where: { $0.pid == appPid }),
                  ProcessIdentity.matches(appEntry.key)
            else { return .changed(group.name) }
            let accepted = mode == .graceful ? app.terminate() : app.forceTerminate()
            return accepted ? nil : .refused(group.name)
        }
        return group.processes.lazy.compactMap { terminate($0, mode: mode) }.first
    }

    static func terminate(_ entry: ProcessEntry, mode: Mode) -> Failure? {
        guard !isProtected(pid: entry.pid) else { return .protected(entry.name) }
        guard entry.isCurrentUser else { return .permissionDenied(entry.name) }
        // 快照到确认之间进程可能已退出、pid 被分配给别的进程，发信号前再核对一次。
        guard ProcessIdentity.matches(entry.key) else { return .changed(entry.name) }
        let signal = mode == .graceful ? SIGTERM : SIGKILL
        guard kill(entry.pid, signal) != 0 else { return nil }
        switch errno {
        case ESRCH: return nil // 已经退出
        case EPERM: return .permissionDenied(entry.name)
        default: return .refused(entry.name)
        }
    }
}
