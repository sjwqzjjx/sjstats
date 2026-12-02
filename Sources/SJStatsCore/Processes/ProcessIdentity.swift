import Darwin

/// 用“pid + 启动时间”确认进程身份，防止 pid 被复用后误操作其他进程。
public enum ProcessIdentity {
    /// 读取某个 pid 当前对应进程的 key；进程不存在时为 nil。
    public static func currentKey(pid: Int32) -> ProcessKey? {
        kernelInfo(pid: pid).map(key(for:))
    }

    /// 读取单个进程的 key、uid 与短名称。
    static func basicInfo(pid: Int32) -> (key: ProcessKey, uid: UInt32, name: String)? {
        guard let info = kernelInfo(pid: pid) else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return (key(for: info), info.kp_eproc.e_ucred.cr_uid, name)
    }

    private static func kernelInfo(pid: Int32) -> kinfo_proc? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0,
              size == MemoryLayout<kinfo_proc>.stride,
              info.kp_proc.p_pid == pid
        else { return nil }
        return info
    }

    /// 该 key 对应的进程是否仍是同一个。
    public static func matches(_ key: ProcessKey) -> Bool {
        currentKey(pid: key.pid) == key
    }

    static func key(for info: kinfo_proc) -> ProcessKey {
        let start = info.kp_proc.p_starttime
        return ProcessKey(
            pid: info.kp_proc.p_pid,
            startTime: UInt64(max(0, start.tv_sec)) * 1_000_000 + UInt64(max(0, start.tv_usec))
        )
    }
}
