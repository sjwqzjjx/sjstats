import Testing
@testable import SJStatsCore

@Suite("ps 输出解析")
struct PsParserTests {
    @Test("CPU 时间格式", arguments: [
        ("0:12.63", 12.63),
        ("12:57.02", 777.02),
        ("123:00.50", 7380.5),
        ("1:02:03.04", 3723.04),
        ("2-01:00:00.00", 176_400.0),
    ])
    func cpuTime(input: String, expected: Double) throws {
        let value = try #require(PsParser.parseCPUTime(input))
        #expect(abs(value - expected) < 0.001)
    }

    @Test("非法 CPU 时间返回 nil", arguments: ["", "abc", "1:xx.00", "-"])
    func invalidCPUTime(input: String) {
        #expect(PsParser.parseCPUTime(input) == nil)
    }

    @Test("按行解析 pid、CPU 时间、RSS（KB）")
    func parseLines() {
        let output = """
            1  12:57.02  31456
          102   9:04.17  88896
          bad line
          105   0:12.63   7504
        """
        let records = PsParser.parse(output)
        #expect(records.count == 3)
        #expect(records[102]?.rssBytes == 88_896 * 1_024)
        #expect(abs((records[105]?.cpuTime ?? 0) - 12.63) < 0.001)
    }
}

@Suite("进程 CPU 计算")
struct ProcessCPUTests {
    @Test("CPU 时间差除以墙钟时间，单位为单核比例")
    func ratio() {
        #expect(ProcessCPUCalculator.usage(previous: 10, current: 10.5, interval: 1) == 0.5)
        #expect(ProcessCPUCalculator.usage(previous: 0, current: 3, interval: 1.5) == 2)
    }

    @Test("缺少基线、时间回退或间隔非正时")
    func edgeCases() {
        #expect(ProcessCPUCalculator.usage(previous: nil, current: 1, interval: 1) == nil)
        #expect(ProcessCPUCalculator.usage(previous: 1, current: nil, interval: 1) == nil)
        #expect(ProcessCPUCalculator.usage(previous: 5, current: 4, interval: 1) == 0)
        #expect(ProcessCPUCalculator.usage(previous: 1, current: 2, interval: 0) == nil)
    }
}

@Suite("Bundle 路径")
struct BundlePathTests {
    @Test("取最外层 .app")
    func outermost() {
        let helper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        #expect(BundlePath.outermostApp(in: helper) == "/Applications/Google Chrome.app")
        #expect(BundlePath.outermostApp(in: "/usr/bin/python3") == nil)
        #expect(BundlePath.outermostApp(in: "/Applications/Foo.appx/bin") == nil)
    }

    @Test("是否位于 bundle 内")
    func bundled() {
        #expect(BundlePath.isBundled("/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"))
        #expect(BundlePath.isBundled("/Applications/A.app/Contents/MacOS/A"))
        #expect(!BundlePath.isBundled("/opt/homebrew/bin/node"))
    }
}

@Suite("进程显示名")
struct ProcessNamingTests {
    @Test("可执行文件名", arguments: [
        ("/Users/me/.local/share/claude/versions/2.1.312", "claude", "claude"),
        ("/opt/homebrew/bin/node", "node", "node"),
        ("/usr/sbin/mDNSResponder", "mDNSResponder", "mDNSResponder"),
        ("/tmp/v1.2", "v1.2", "v1.2"),
        ("/Users/me/.local/share/claude/versions/2.1.312", "2.1.312", "claude"),
        ("/opt/tool/1.0/bin/2.0", "2.0", "tool"),
    ])
    func displayName(path: String, kernelName: String, expected: String) {
        #expect(ProcessNaming.displayName(path: path, kernelName: kernelName) == expected)
    }

    @Test("没有路径时使用内核名称")
    func noPath() {
        #expect(ProcessNaming.displayName(path: nil, kernelName: "kernel_task") == "kernel_task")
    }
}
