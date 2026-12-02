import Testing
@testable import SJStatsCore

@Suite("格式化")
struct FormatTests {
    @Test("字节", arguments: [
        (UInt64(512), "512 B"),
        (UInt64(1_536), "1.5 KB"),
        (UInt64(152 * 1_048_576), "152 MB"),
        (UInt64(34_359_738_368), "32.0 GB"),
    ])
    func bytes(input: UInt64, expected: String) {
        #expect(Format.bytes(input) == expected)
    }

    @Test("磁盘容量按十进制（与系统设置、访达一致）", arguments: [
        (UInt64(994_610_000_000), "995 GB"),
        (UInt64(489_490_000_000), "489 GB"),
        (UInt64(1_500_000_000_000), "1.5 TB"),
        (UInt64(12_300_000), "12.3 MB"),
        (UInt64(999), "999 B"),
    ])
    func decimalBytes(input: UInt64, expected: String) {
        #expect(Format.decimalBytes(input) == expected)
    }

    @Test("速率")
    func rates() {
        #expect(Format.rate(10_240) == "10.0 KB/s")
        #expect(Format.rate(-5) == "0 B/s")
        #expect(Format.compactRate(5_632) == "5.5 K/s")
        #expect(Format.compactRate(300) == "300 B/s")
        #expect(Format.compactRate(150 * 1_048_576) == "150 M/s")
    }

    @Test("百分比")
    func percents() {
        #expect(Format.percent(0.224) == "22%")
        #expect(Format.percent(1.4) == "100%")
        #expect(Format.percent(-1) == "0%")
        #expect(Format.precisePercent(0.105) == "10.5%")
    }

    @Test("温度与功耗")
    func temperatureAndPower() {
        #expect(Format.temperature(45.24) == "45.2°C")
        #expect(Format.watts(19.86) == "19.9 W")
        #expect(Format.watts(123.4) == "123 W")
    }

    @Test("运行时长")
    func uptime() {
        #expect(Format.uptime(42 * 60) == "42 分钟")
        #expect(Format.uptime(2 * 3_600 + 5 * 60) == "2 小时 5 分钟")
        #expect(Format.uptime(3 * 86_400 + 18 * 3_600 + 30) == "3 天 18 小时")
    }
}

@Suite("环形缓冲")
struct RingBufferTests {
    @Test("超过容量时丢弃最旧元素，且不修改原值")
    func dropsOldest() {
        let original = RingBuffer<Int>(capacity: 3, elements: [1, 2, 3])
        let next = original.appending(4)
        #expect(next.elements == [2, 3, 4])
        #expect(original.elements == [1, 2, 3])
        #expect(next.last == 4)
    }

    @Test("初始化时截取末尾元素")
    func initTruncates() {
        #expect(RingBuffer(capacity: 2, elements: [1, 2, 3]).elements == [2, 3])
    }
}
