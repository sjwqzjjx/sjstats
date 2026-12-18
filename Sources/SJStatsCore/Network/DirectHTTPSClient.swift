import Foundation
@preconcurrency import Network

/// 绕过代理查询真实出口：绑定物理网卡、不使用系统代理，按 IP 直连 HTTPS。
///
/// TUN 模式下系统 DNS 会被代理接管并返回假地址（198.18.x.x），所以域名先通过绑定物理网卡的
/// DNS-over-HTTPS（按 IP 访问）解析，再以原域名做 TLS 校验。请求用 HTTP/1.0，读到连接关闭为止。
public enum DirectHTTPSClient {
    /// DNS-over-HTTPS 服务（按 IP 访问，证书包含该 IP）：阿里公共 DNS，备用 Cloudflare。
    static let resolvers: [(address: String, path: String)] = [
        ("223.5.5.5", "/resolve?type=1&name="),
        ("1.1.1.1", "/dns-query?type=A&name="),
    ]

    /// 偶发的握手超时重试一次。
    public static func fetchDirectLocation(timeout: TimeInterval = 5) async -> IPLocation? {
        if let location = await fetchDirectLocationOnce(timeout: timeout) { return location }
        return await fetchDirectLocationOnce(timeout: timeout)
    }

    private static func fetchDirectLocationOnce(timeout: TimeInterval) async -> IPLocation? {
        let interface = await physicalInterface()
        let host = PublicAddressFetcher.geoHost
        guard let address = await resolve(host, interface: interface, timeout: timeout),
              let body = await get(host: host, address: address, path: "/geoip", interface: interface, timeout: timeout)
        else { return nil }
        return IPGeoParser.parse(body)
    }

    static func resolve(_ host: String, interface: NWInterface?, timeout: TimeInterval) async -> String? {
        for resolver in resolvers {
            if let body = await get(
                host: resolver.address, address: resolver.address, path: resolver.path + host,
                interface: interface, timeout: timeout
            ), let address = DoHAnswerParser.firstIPv4(body) {
                return address
            }
        }
        return nil
    }

    /// 当前可用的物理网卡（有线优先于 Wi-Fi，按系统给出的顺序）。
    static func physicalInterface(timeout: TimeInterval = 2) async -> NWInterface? {
        await withCheckedContinuation { continuation in
            let once = OneShot(continuation)
            let monitor = NWPathMonitor()
            let queue = DispatchQueue(label: "SJStats.DirectHTTPS.path")
            monitor.pathUpdateHandler = { path in
                let pick = path.availableInterfaces.first { $0.type == .wiredEthernet || $0.type == .wifi }
                once.resume(pick)
                monitor.cancel()
            }
            monitor.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                once.resume(nil)
                monitor.cancel()
            }
        }
    }

    static func get(
        host: String, address: String, path: String, interface: NWInterface?, timeout: TimeInterval
    ) async -> Data? {
        let request = DirectRequest(host: host, address: address, path: path, interface: interface)
        let raw = await request.run(timeout: timeout)
        return raw.flatMap(HTTPResponseParser.body)
    }
}

/// 一次直连请求。所有回调都在同一个串行队列上执行，缓冲区只在该队列上读写。
private final class DirectRequest: @unchecked Sendable {
    private static let maxBytes = 256 * 1024
    private let connection: NWConnection
    private let payload: Data
    private let queue = DispatchQueue(label: "SJStats.DirectHTTPS.request")
    private var buffer = Data()
    private var once: OneShot<Data?>?

    init(host: String, address: String, path: String, interface: NWInterface?) {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, host)
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        parameters.preferNoProxies = true
        parameters.prohibitedInterfaceTypes = [.other, .loopback]
        if let interface { parameters.requiredInterface = interface }
        connection = NWConnection(host: NWEndpoint.Host(address), port: 443, using: parameters)
        payload = Data((
            "GET \(path) HTTP/1.0\r\nHost: \(host)\r\nUser-Agent: SJStats\r\n"
                + "Accept: application/dns-json, application/json\r\nConnection: close\r\n\r\n"
        ).utf8)
    }

    func run(timeout: TimeInterval) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                once = OneShot(continuation)
                connection.stateUpdateHandler = { [self] state in
                    switch state {
                    case .ready:
                        connection.send(content: payload, completion: .contentProcessed { [self] error in
                            if error != nil { finish(nil) }
                        })
                        receive()
                    case .waiting, .failed, .cancelled:
                        finish(nil)
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + timeout) { [self] in finish(nil) }
            }
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            if let data { buffer.append(data) }
            if buffer.count > Self.maxBytes { return finish(nil) }
            if isComplete || error != nil {
                finish(buffer.isEmpty ? nil : buffer)
            } else {
                receive()
            }
        }
    }

    private func finish(_ result: Data?) {
        once?.resume(result)
        once = nil
        connection.cancel()
    }
}

/// 只恢复一次的续体，多个回调竞争时以第一个为准。
final class OneShot<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    func resume(_ value: Value) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
