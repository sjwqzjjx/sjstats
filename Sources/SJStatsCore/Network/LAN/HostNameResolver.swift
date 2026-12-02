import Darwin
import Foundation

/// 反查主机名（DNS / mDNS）。结果缓存；失败的地址 10 分钟后再试。
actor HostNameResolver {
    static let retryInterval: TimeInterval = 600
    static let maxConcurrent = 8
    /// 每轮最多反查的地址数，避免一次扫描后积压过多阻塞查询。
    static let maxPerRound = 32
    /// getnameinfo 是阻塞调用（可能数秒），放到独立队列执行，避免占满 Swift 并发的协作线程池。
    private static let lookupQueue = DispatchQueue(label: "com.sjstats.hostname", qos: .utility, attributes: .concurrent)

    private var resolved: [String: String] = [:]
    private var failedAt: [String: Date] = [:]
    private var inFlight: Set<String> = []

    var names: [String: String] { resolved }

    /// 反查尚未缓存的地址；每批最多并发 maxConcurrent 个。
    func resolve(_ addresses: [String]) async {
        let now = Date()
        let pending = Array(addresses.filter { address in
            resolved[address] == nil && !inFlight.contains(address)
                && failedAt[address].map { now.timeIntervalSince($0) > Self.retryInterval } ?? true
        }.prefix(Self.maxPerRound))
        guard !pending.isEmpty else { return }
        inFlight.formUnion(pending)
        // 被取消时释放未处理的地址，下一轮可重新反查。
        defer { inFlight.subtract(pending) }
        for batch in stride(from: 0, to: pending.count, by: Self.maxConcurrent).map({
            Array(pending[$0..<min($0 + Self.maxConcurrent, pending.count)])
        }) {
            if Task.isCancelled { return }
            let results = await withTaskGroup(of: (String, String?).self) { group in
                for address in batch {
                    group.addTask { (address, await Self.lookupOffPool(address)) }
                }
                return await group.reduce(into: [(String, String?)]()) { $0.append($1) }
            }
            for (address, name) in results {
                inFlight.remove(address)
                if let name {
                    resolved[address] = name
                    failedAt[address] = nil
                } else {
                    failedAt[address] = Date()
                }
            }
        }
    }

    private static func lookupOffPool(_ address: String) async -> String? {
        await withCheckedContinuation { continuation in
            lookupQueue.async { continuation.resume(returning: lookup(address)) }
        }
    }

    /// getnameinfo 要求必须解析到名称（NI_NAMEREQD）；结果等于地址本身时视为失败。
    nonisolated static func lookup(_ address: String) -> String? {
        var hints = addrinfo(ai_flags: AI_NUMERICHOST, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM,
                             ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(address, nil, &hints, &info) == 0, let info else { return nil }
        defer { freeaddrinfo(info) }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &host, socklen_t(host.count),
                          nil, 0, NI_NAMEREQD) == 0 else { return nil }
        let name = String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let trimmed = name.hasSuffix(".") ? String(name.dropLast()) : name
        return trimmed.isEmpty || trimmed == address ? nil : trimmed
    }
}
