import Foundation

/// 纯函数：把原始进程归并成应用组或独立进程，并划分类别。
public enum ProcessGrouper {
    /// 位于这些目录下的进程视为系统进程。
    static let systemPrefixes = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]

    public static func group(
        _ processes: [RawProcess],
        cpu: [ProcessKey: Double],
        gpu: [ProcessKey: Double] = [:],
        runningApps: [RunningAppInfo],
        currentUID: UInt32
    ) -> [ProcessGroup] {
        let byPid = Dictionary(processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let appsByBundle = bundleIndex(runningApps: runningApps, processesByPid: byPid)

        func isAppBundle(_ bundle: String) -> Bool {
            appsByBundle[bundle] != nil || !isSystemPath(bundle)
        }

        /// 优先级：自身属于运行中应用 → 按责任进程归入运行中应用 → 自身的非系统 bundle。
        func ownerBundle(of process: RawProcess) -> String? {
            guard let path = process.path else { return nil }
            let own = BundlePath.outermostApp(in: path)
            if let own, appsByBundle[own] != nil { return own }
            if let responsible = responsibleApp(of: process, path: path) { return responsible }
            if let own, isAppBundle(own) { return own }
            return nil
        }

        /// 只有 bundle 内的服务才按责任进程归属，避免命令行进程被并入终端应用。
        func responsibleApp(of process: RawProcess, path: String) -> String? {
            guard BundlePath.isBundled(path),
                  process.responsiblePid != process.pid,
                  let responsiblePath = byPid[process.responsiblePid]?.path,
                  let owner = BundlePath.outermostApp(in: responsiblePath),
                  isAppBundle(owner)
            else { return nil }
            return owner
        }

        func entry(_ process: RawProcess) -> ProcessEntry {
            ProcessEntry(
                key: process.key,
                name: process.name,
                path: process.path,
                cpu: cpu[process.key],
                gpu: gpu[process.key],
                memory: process.memory,
                isCurrentUser: process.uid == currentUID
            )
        }

        var bundled: [String: [RawProcess]] = [:]
        var standalone: [ProcessGroup] = []
        for process in processes {
            if let bundle = ownerBundle(of: process) {
                bundled[bundle, default: []].append(process)
            } else {
                standalone.append(ProcessGroup(
                    id: "pid:\(process.pid)-\(process.key.startTime)",
                    name: process.name,
                    bundlePath: nil,
                    category: standaloneCategory(process, currentUID: currentUID),
                    processes: [entry(process)],
                    appPid: nil
                ))
            }
        }

        let appGroups = bundled.map { bundle, members in
            let app = appsByBundle[bundle]
            let displayBundle = app?.bundlePath ?? bundle
            return ProcessGroup(
                id: "app:\(displayBundle)",
                name: app?.name ?? URL(fileURLWithPath: bundle).deletingPathExtension().lastPathComponent,
                bundlePath: displayBundle,
                category: .app,
                processes: members.map(entry).sorted(by: entryOrder),
                appPid: app?.pid
            )
        }
        return appGroups + standalone
    }

    /// 独立进程：本用户、非系统路径、且不是 bundle 内服务（XPC、框架辅助进程）时才算命令行。
    /// 运行中应用按 NSWorkspace 路径登记；若其主进程的真实路径不同（符号链接、Cryptex），再登记真实路径。
    static func bundleIndex(
        runningApps: [RunningAppInfo],
        processesByPid: [Int32: RawProcess]
    ) -> [String: RunningAppInfo] {
        var index: [String: RunningAppInfo] = [:]
        for app in runningApps {
            if index[app.bundlePath] == nil { index[app.bundlePath] = app }
            if let path = processesByPid[app.pid]?.path,
               let real = BundlePath.outermostApp(in: path),
               index[real] == nil {
                index[real] = app
            }
        }
        return index
    }

    static func standaloneCategory(_ process: RawProcess, currentUID: UInt32) -> ProcessCategory {
        guard process.uid == currentUID,
              let path = process.path,
              !isSystemPath(path),
              !BundlePath.isBundled(path)
        else { return .system }
        return .commandLine
    }

    static func isSystemPath(_ path: String) -> Bool {
        systemPrefixes.contains { path.hasPrefix($0) }
    }

    /// CPU 降序，未知值排在最后；相同时按 pid。
    static func entryOrder(_ lhs: ProcessEntry, _ rhs: ProcessEntry) -> Bool {
        let left = lhs.cpu ?? -1
        let right = rhs.cpu ?? -1
        return left != right ? left > right : lhs.pid < rhs.pid
    }
}
