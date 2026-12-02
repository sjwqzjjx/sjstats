import Foundation
import Testing
@testable import SJStatsCore

@Suite("按网卡速率与网卡概况")
struct NetworkOverviewTests {
    @Test("按网卡分别计算速率，并带上链路速率；新网卡首轮为 0")
    func perInterfaceRates() {
        let previous: [String: InterfaceCounters] = [
            "en0": InterfaceCounters(bytes: ByteCounters(received: 1_000, sent: 100), linkSpeed: 1_000_000_000),
        ]
        let current: [String: InterfaceCounters] = [
            "en0": InterfaceCounters(bytes: ByteCounters(received: 3_000, sent: 300), linkSpeed: 1_000_000_000),
            "en1": InterfaceCounters(bytes: ByteCounters(received: 9_999, sent: 9_999), linkSpeed: 0),
        ]
        let rates = RateCalculator.perInterface(previous: previous, current: current, interval: 2)
        #expect(rates.map(\.name) == ["en0", "en1"])
        #expect(rates[0].downloadPerSecond == 1_000)
        #expect(rates[0].uploadPerSecond == 100)
        #expect(rates[0].linkSpeed == 1_000_000_000)
        #expect(rates[1].downloadPerSecond == 0)
        #expect(rates[1].linkSpeed == nil, "0 表示没有链路速率")
    }

    @Test("链路速率格式", arguments: [
        (UInt64(1_000_000_000), "1.00 Gb/s"),
        (UInt64(2_500_000_000), "2.50 Gb/s"),
        (UInt64(612_000_000), "612 Mb/s"),
        (UInt64(54_000_000), "54 Mb/s"),
    ])
    func linkSpeed(bitsPerSecond: UInt64, expected: String) {
        #expect(Format.linkSpeed(bitsPerSecond) == expected)
    }

    @Test("公网 IP 响应只接受合法的 IPv4 / IPv6 地址", arguments: [
        ("95.90.30.106\n", "95.90.30.106"),
        ("  2001:db8::1 ", "2001:db8::1"),
        ("<html>error</html>", nil),
        ("", nil),
        ("999.1.1.1", nil),
    ])
    func publicIP(response: String, expected: String?) {
        #expect(PublicIPParser.parse(Data(response.utf8)) == expected)
    }

    @Test("网卡类型映射与 Wi-Fi 频段")
    func kinds() {
        #expect(NetworkInterfaceKind(systemType: "Ethernet") == .ethernet)
        #expect(NetworkInterfaceKind(systemType: "IEEE80211") == .wifi)
        #expect(NetworkInterfaceKind(systemType: "WWAN") == .cellular)
        #expect(NetworkInterfaceKind(systemType: "Bridge") == .other)
        #expect(WiFiBand.label(rawBand: 1) == "2.4 GHz")
        #expect(WiFiBand.label(rawBand: 2) == "5 GHz")
        #expect(WiFiBand.label(rawBand: 3) == "6 GHz")
        #expect(WiFiBand.label(rawBand: 0) == nil)
    }
}
