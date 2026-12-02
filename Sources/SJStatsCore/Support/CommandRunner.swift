import Foundation
import os

/// 运行系统自带命令并取标准输出；带超时，失败返回 nil。
enum CommandRunner {
    private static let logger = Logger(subsystem: "com.sjstats.app", category: "CommandRunner")

    static func run(_ executable: String, arguments: [String], timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            logger.error("启动 \(executable, privacy: .public) 失败：\(error.localizedDescription, privacy: .public)")
            return nil
        }
        // 超时后终止子进程，管道随之关闭，读取不会无限阻塞。
        let watchdog = DispatchWorkItem { [process] in
            if process.isRunning {
                logger.error("\(executable, privacy: .public) 超时，已终止")
                process.terminate()
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        guard process.terminationStatus == 0 else {
            logger.error("\(executable, privacy: .public) 退出码 \(process.terminationStatus)")
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }
}
