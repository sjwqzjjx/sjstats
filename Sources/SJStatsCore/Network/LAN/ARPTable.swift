import Darwin
import Foundation

/// ARP 表中的一项：局域网内某个 IPv4 地址对应的网卡地址。
public struct ARPEntry: Sendable, Equatable {
    public let ip: String
    /// 尚未解析（incomplete）时为 nil。
    public let mac: String?
    public let interfaceIndex: UInt16
    /// 永久项（如组播、广播），不会过期。
    public let isPermanent: Bool

    public init(ip: String, mac: String?, interfaceIndex: UInt16, isPermanent: Bool) {
        self.ip = ip
        self.mac = mac
        self.interfaceIndex = interfaceIndex
        self.isPermanent = isPermanent
    }
}

public enum MACAddress {
    public static func format(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// 本地管理（随机化、隐私地址）：首字节的第 2 位为 1，即第二个十六进制位为 2、6、A、E。
    public static func isRandomized(_ mac: String) -> Bool {
        guard let first = mac.split(separator: ":").first, let value = UInt8(first, radix: 16) else { return false }
        return value & 0x02 != 0
    }
}

/// 解析 sysctl `NET_RT_FLAGS / RTF_LLINFO` 返回的路由消息（与 `arp -an` 同源）。
/// 每条消息为 rt_msghdr，后跟 sockaddr_inarp（目标地址）与 sockaddr_dl（网卡地址）。
public enum ARPTableParser {
    public static func parse(_ bytes: [UInt8]) -> [ARPEntry] {
        bytes.withUnsafeBytes { parse($0) }
    }

    static func parse(_ raw: UnsafeRawBufferPointer) -> [ARPEntry] {
        let headerSize = MemoryLayout<rt_msghdr>.size
        var entries: [ARPEntry] = []
        var offset = 0
        while offset + headerSize <= raw.count {
            let header = raw.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
            let length = Int(header.rtm_msglen)
            guard length > 0, offset + length <= raw.count else { break }
            if let entry = entry(raw: raw, offset: offset, length: length, header: header) {
                entries.append(entry)
            }
            offset += length
        }
        return entries
    }

    private static func entry(raw: UnsafeRawBufferPointer, offset: Int, length: Int, header: rt_msghdr) -> ARPEntry? {
        let end = offset + length
        let inetOffset = offset + MemoryLayout<rt_msghdr>.size
        guard inetOffset + MemoryLayout<sockaddr_inarp>.size <= end else { return nil }
        var inet = raw.loadUnaligned(fromByteOffset: inetOffset, as: sockaddr_inarp.self)
        guard Int32(inet.sin_family) == AF_INET else { return nil }

        let linkOffset = inetOffset + roundUp(Int(inet.sin_len))
        guard linkOffset + MemoryLayout<sockaddr_dl>.size <= end else { return nil }
        let link = raw.loadUnaligned(fromByteOffset: linkOffset, as: sockaddr_dl.self)

        // sdl_data 之前有 8 字节固定字段；地址紧跟在网卡名（nlen 字节）之后。
        let macStart = linkOffset + 8 + Int(link.sdl_nlen)
        let macLength = Int(link.sdl_alen)
        let mac: String? = if macLength > 0, macStart + macLength <= end {
            MACAddress.format(Array(raw[macStart..<(macStart + macLength)]))
        } else {
            nil
        }

        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &inet.sin_addr, &buffer, socklen_t(buffer.count)) != nil else { return nil }
        let ip = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return ARPEntry(ip: ip, mac: mac, interfaceIndex: link.sdl_index, isPermanent: header.rtm_rmx.rmx_expire == 0)
    }

    /// 路由消息中的 sockaddr 按 4 字节对齐：Apple 的 arp 源码 ROUNDUP 使用 sizeof(uint32_t)，
    /// 与 FreeBSD 的 sizeof(long) 不同。
    private static func roundUp(_ value: Int) -> Int {
        value > 0 ? (value + 3) & ~3 : 4
    }
}

/// 进程内读取 ARP 表（以子进程运行 `arp` 时内核会过滤结果，因此不调用命令）。
enum ARPTableReader {
    static func read() -> [ARPEntry] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_FLAGS, RTF_LLINFO]
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, u_int(mib.count), nil, &size, nil, 0) == 0 else { return [] }
            guard size > 0 else { return [] }
            size += size / 4
            var buffer = [UInt8](repeating: 0, count: size)
            guard sysctl(&mib, u_int(mib.count), &buffer, &size, nil, 0) == 0 else { continue }
            return ARPTableParser.parse(Array(buffer.prefix(size)))
        }
        return []
    }
}
