import Darwin
import Testing
@testable import SJStatsCore

@Suite("进程身份核对")
struct ProcessIdentityTests {
    @Test("当前进程的 key 能读到并核对通过")
    func currentProcess() throws {
        let key = try #require(ProcessIdentity.currentKey(pid: getpid()))
        #expect(ProcessIdentity.matches(key))
    }

    @Test("启动时间不同（pid 被复用）时核对失败")
    func reusedPid() throws {
        let key = try #require(ProcessIdentity.currentKey(pid: getpid()))
        #expect(!ProcessIdentity.matches(ProcessKey(pid: key.pid, startTime: key.startTime + 1)))
    }

    @Test("不存在的 pid 核对失败")
    func missingPid() {
        #expect(ProcessIdentity.currentKey(pid: 999_999) == nil)
        #expect(!ProcessIdentity.matches(ProcessKey(pid: 999_999, startTime: 0)))
    }
}
