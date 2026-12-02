import Darwin
import Foundation
import os

/// 进程的静态信息，按 ProcessKey 缓存，避免每秒重复读取路径。
struct StaticProcessInfo: Sendable {
    let uid: UInt32
    let name: String
    let path: String?
    let responsiblePid: Int32
}

/// 直接读取内核的进程信息（libproc）。读不到的字段返回 nil。
enum ProcessReader {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "ProcessReader")

    /// mach 时间单位换算为秒的系数。
    private static let machToSeconds: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    /// 私有函数，按符号动态查找；不存在时退化为“自己负责自己”。
    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t
    private static let responsibleFunction: ResponsibleFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    /// 一次 sysctl 读出所有进程的 pid、启动时间、uid、名称；对其他用户的进程同样可用。
    static func listProcesses() -> [(key: ProcessKey, uid: UInt32, name: String)] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL]
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
            // 预留余量：两次调用之间可能有新进程。
            size += size / 4
            var buffer = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
            var length = buffer.count * MemoryLayout<kinfo_proc>.stride
            guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { continue }
            let count = length / MemoryLayout<kinfo_proc>.stride
            return buffer.prefix(count).map { info in
                (ProcessIdentity.key(for: info), info.kp_eproc.e_ucred.cr_uid, string(from: info.kp_proc.p_comm))
            }
        }
        logger.error("读取进程列表失败")
        return []
    }

    static func staticInfo(pid: Int32, uid: UInt32, name: String) -> StaticProcessInfo {
        let path = executablePath(pid: pid)
        return StaticProcessInfo(
            uid: uid,
            name: ProcessNaming.displayName(path: path, kernelName: name),
            path: path,
            responsiblePid: responsibleFunction?(pid) ?? pid
        )
    }

    /// 本用户进程可读：累计 CPU 秒数与 phys_footprint。
    static func usage(pid: Int32) -> (cpuTime: Double, memory: UInt64)? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        let ticks = Double(info.ri_user_time) + Double(info.ri_system_time)
        return (ticks * machToSeconds, info.ri_phys_footprint)
    }

    static let psTimeout: TimeInterval = 2

    /// 其他用户的进程无法直接读取，借助 setuid 的 /bin/ps 获取。
    static func psRecords() -> [Int32: PsRecord] {
        let output = CommandRunner.run("/bin/ps", arguments: ["-axo", "pid=,cputime=,rss="], timeout: psTimeout)
        return output.map(PsParser.parse) ?? [:]
    }

    private static func executablePath(pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// 把 C 固定长度字符数组转为 String。
    private static func string<T>(from tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
