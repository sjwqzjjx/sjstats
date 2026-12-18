import Darwin
import Foundation

/// 判断接口是否计入总流量：只统计物理接口，避免 VPN 隧道、网桥重复计数。
public enum NetworkInterfaceFilter {
    private static let physicalPrefixes = ["en", "pdp_ip"]

    public static func isPhysical(_ name: String) -> Bool {
        physicalPrefixes.contains { prefix in
            name.hasPrefix(prefix) && name.dropFirst(prefix.count).allSatisfy(\.isNumber)
                && name.count > prefix.count
        }
    }
}

/// 通过 `NET_RT_IFLIST2` 读取 64 位接口计数，计算网速。
struct NetworkSampler {
    private var previous: [String: InterfaceCounters] = [:]
    private var previousTime: Date?
    private var sessionTotal = ByteCounters.zero

    mutating func sample(now: Date) -> NetworkUsage? {
        guard let current = Self.readCounters() else { return nil }
        defer {
            previous = current
            previousTime = now
        }
        guard let previousTime else { return .zero }

        let delta = RateCalculator.delta(previous: previous.mapValues(\.bytes), current: current.mapValues(\.bytes))
        let interval = now.timeIntervalSince(previousTime)
        sessionTotal = ByteCounters(
            received: sessionTotal.received + delta.received,
            sent: sessionTotal.sent + delta.sent
        )
        return NetworkUsage(
            downloadPerSecond: RateCalculator.perSecond(delta.received, interval: interval),
            uploadPerSecond: RateCalculator.perSecond(delta.sent, interval: interval),
            sessionDownloaded: sessionTotal.received,
            sessionUploaded: sessionTotal.sent,
            interfaces: RateCalculator.perInterface(previous: previous, current: current, interval: interval)
        )
    }

    static func readCounters() -> [String: InterfaceCounters]? {
        guard let (buffer, length) = readInterfaceList() else { return nil }
        return buffer.withUnsafeBytes { raw in
            var result: [String: InterfaceCounters] = [:]
            var offset = 0
            let headerSize = MemoryLayout<if_msghdr>.size
            while offset + headerSize <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let name = linkName(raw, offset: offset + MemoryLayout<if_msghdr2>.size,
                                        end: offset + messageLength, addrs: info.ifm_addrs)
                        ?? interfaceName(index: info.ifm_index)
                    if let name, NetworkInterfaceFilter.isPhysical(name) {
                        result[name] = InterfaceCounters(
                            bytes: ByteCounters(received: info.ifm_data.ifi_ibytes, sent: info.ifm_data.ifi_obytes),
                            linkSpeed: info.ifm_data.ifi_baudrate
                        )
                    }
                }
                offset += messageLength
            }
            return result
        }
    }

    /// 供测试核对：每个接口从链路层地址读到的名称与 if_indextoname 的结果。
    static func interfaceNamePairs() -> [(link: String?, index: String?)] {
        guard let (buffer, length) = readInterfaceList() else { return [] }
        return buffer.withUnsafeBytes { raw in
            var result: [(link: String?, index: String?)] = []
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    result.append((
                        linkName(raw, offset: offset + MemoryLayout<if_msghdr2>.size,
                                 end: offset + messageLength, addrs: info.ifm_addrs),
                        interfaceName(index: info.ifm_index)
                    ))
                }
                offset += messageLength
            }
            return result
        }
    }

    /// 两次 sysctl 之间接口列表可能变长（如连上 VPN），因此预留余量并重试一次。
    private static func readInterfaceList() -> ([UInt8], Int)? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        for _ in 0..<2 {
            var length = 0
            guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return nil }
            length += length / 4
            var buffer = [UInt8](repeating: 0, count: length)
            if sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 {
                return (buffer, length)
            }
        }
        return nil
    }

    /// RTM_IFINFO2 消息后紧跟接口的链路层地址（sockaddr_dl），其中带有接口名。
    /// 直接从中读取，避免每个网卡每次都调用 if_indextoname（它内部会重新读一遍整张接口表）。
    static func linkName(_ raw: UnsafeRawBufferPointer, offset: Int, end: Int, addrs: Int32) -> String? {
        guard addrs & RTA_IFP != 0, offset + MemoryLayout<sockaddr_dl>.size <= min(end, raw.count) else { return nil }
        let link = raw.loadUnaligned(fromByteOffset: offset, as: sockaddr_dl.self)
        let nameLength = Int(link.sdl_nlen)
        let dataOffset = offset + MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)!
        guard Int32(link.sdl_family) == AF_LINK, nameLength > 0, dataOffset + nameLength <= min(end, raw.count)
        else { return nil }
        return String(decoding: UnsafeRawBufferPointer(rebasing: raw[dataOffset..<(dataOffset + nameLength)]), as: UTF8.self)
    }

    private static func interfaceName(index: UInt16) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(index), &buffer) != nil else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
