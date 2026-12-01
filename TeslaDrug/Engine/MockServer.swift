import Foundation
import Network
import Security

/// 一条命中 / 未命中记录。
struct HitRecord: Identifiable, Equatable {
    enum Kind: String {
        case hit = "HIT"
        case nearMiss = "NEAR_MISS"
        case observe = "OBSERVE"
        case dns = "DNS"

        var label: String {
            switch self {
            case .hit: return "命中"
            case .nearMiss: return "擦边"
            case .observe: return "观察"
            case .dns: return "DNS"
            }
        }
    }

    let id = UUID()
    let ts: Date
    let kind: Kind
    let method: String
    let path: String
    let host: String
    let client: String
    let bytes: Int
    let checksum: String
    let note: String
}

/// 本地 HTTP mock：车机来取 `/feature_configuration` 就把篡改后的配置发回去。
///
/// 对应原版 `mitmdump --mode reverse:http://<REAL>:4567 -s fsd_mock.py`。
/// 车机这一段走的是明文 HTTP 到 4567，所以不需要证书、不需要 TLS 终结 ——
/// 也正因为如此，iPhone 不需要越狱就能跑起这一半。
final class MockServer {

    enum Mode: String {
        case reply    // 回包：直接给篡改后的配置
        case observe  // 观察：只记录请求体，原样放行（这里回 404，让车机走自己的重试）
    }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tesladrug.mock", qos: .userInitiated)
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    /// 当前下发的配置，热更新：下一次请求就生效。
    var payload: FeaturePayload = .make(.compact9)
    var mode: Mode = .reply
    var isRunning: Bool { listener != nil }

    var onRecord: ((HitRecord) -> Void)?
    var onStateChange: ((Bool, String?) -> Void)?

    private(set) var port: UInt16 = 4567

    // MARK: 生命周期

    /// 从 app bundle 里读 cert.p12，拿到 TLS 服务端身份。
    /// 返回失败原因，好让界面直接显示是"没打进包"还是"导入失败"。
    static func loadIdentity() -> (identity: SecIdentity?, error: String?) {
        guard let url = Bundle.main.url(forResource: "cert", withExtension: "p12") else {
            return (nil, "cert.p12 不在 app bundle 里（构建时没拷进去）")
        }
        guard let data = try? Data(contentsOf: url) else {
            return (nil, "cert.p12 读取失败")
        }
        let opts = [kSecImportExportPassphrase as String: "tesladrug"] as CFDictionary
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, opts, &items)
        guard status == errSecSuccess else {
            // 常见原因：p12 用了 iOS 不认的加密算法（openssl 3 默认 AES），
            // 要用 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES 重新导出
            return (nil, "SecPKCS12Import 失败 OSStatus=\(status)（p12 加密算法 iOS 不认？）")
        }
        guard let arr = items as? [[String: Any]],
              let first = arr.first,
              let raw = first[kSecImportItemIdentity as String] else {
            return (nil, "p12 里没有身份（证书+私钥不成对）")
        }
        return ((raw as! SecIdentity), nil)
    }

    func start(port: UInt16) {
        stop()
        self.port = port
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange?(false, "端口不合法：\(port)")
            return
        }
        do {
            let params: NWParameters
            if port == 443 || port == 8443 || port == 9443 {
                // 443 类端口按 HTTPS 处理：车机发的是 TLS ClientHello
                let loaded = Self.loadIdentity()
                guard let identity = loaded.identity,
                      let secId = sec_identity_create(identity) else {
                    onStateChange?(false, loaded.error ?? "TLS 身份创建失败")
                    return
                }
                let tls = NWProtocolTLS.Options()
                sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secId)
                sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
                params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
            } else {
                params = NWParameters.tcp
            }
            params.allowLocalEndpointReuse = true
            params.acceptLocalOnly = false
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.onStateChange?(true, nil)
                case .failed(let err):
                    self?.onStateChange?(false, "监听 \(port) 失败：\(err.localizedDescription)")
                    self?.listener?.cancel()
                    self?.listener = nil
                case .cancelled:
                    self?.onStateChange?(false, nil)
                default:
                    break
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            onStateChange?(false, "监听 \(port) 失败：\(error.localizedDescription)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for (_, c) in connections { c.cancel() }
        connections.removeAll()
    }

    // MARK: 连接处理

    private func accept(_ conn: NWConnection) {
        let key = ObjectIdentifier(conn)
        connections[key] = conn
        let isTLS = (port == 443 || port == 8443 || port == 9443)
        let peer = Self.peerIP(conn)
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                // TLS 端口上 .ready 意味着握手完成；随后应该有 HTTP 请求进来。
                if isTLS {
                    self.onRecord?(HitRecord(ts: Date(), kind: .nearMiss, method: "TLS",
                                             path: "握手成功", host: "", client: peer,
                                             bytes: 0, checksum: "",
                                             note: "证书被接受，等 HTTP 请求"))
                }
            case .failed(let err):
                self.connections.removeValue(forKey: key)
                if isTLS {
                    self.onRecord?(HitRecord(ts: Date(), kind: .nearMiss, method: "TLS",
                                             path: "握手失败", host: "", client: peer,
                                             bytes: 0, checksum: "",
                                             note: err.localizedDescription))
                }
            case .cancelled:
                self.connections.removeValue(forKey: key)
            default:
                break
            }
        }
        conn.start(queue: queue)
        receive(conn, buffer: Data(), key: key)
    }

    private func receive(_ conn: NWConnection, buffer: Data, key: ObjectIdentifier) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] chunk, _, isComplete, error in
            guard let self else { return }
            var acc = buffer
            if let chunk, !chunk.isEmpty { acc.append(chunk) }

            if let (request, rest) = Self.parseRequest(acc) {
                self.handle(request, on: conn) {
                    // 处理完继续读同一个 keep-alive 连接上的下一个请求
                    if rest.isEmpty, isComplete {
                        conn.cancel()
                    } else {
                        self.receive(conn, buffer: rest, key: key)
                    }
                }
                return
            }

            // 收了一段但完全不是 HTTP：多半是 TLS ClientHello。把前 32 字节打出来，
            // 就能从命中页直接看出车机到底发了什么协议过来。
            if acc.count >= 16, acc.range(of: Data("\r\n".utf8)) == nil {
                let hex = acc.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " ")
                let isTLS = acc.count > 2 && acc[acc.startIndex] == 0x16
                let rec = HitRecord(ts: Date(), kind: .nearMiss,
                                    method: isTLS ? "TLS" : "RAW",
                                    path: "(非 HTTP)",
                                    host: "", client: Self.peerIP(conn),
                                    bytes: acc.count, checksum: "",
                                    note: hex)
                self.onRecord?(rec)
                conn.cancel()
                return
            }

            if error != nil || isComplete {
                conn.cancel()
                return
            }
            if acc.count > 2 * 1024 * 1024 {
                conn.cancel()   // 别吃得太多
                return
            }
            self.receive(conn, buffer: acc, key: key)
        }
    }

    // MARK: HTTP

    struct Request {
        var method: String
        var path: String
        var host: String
        var headers: [String: String]
        var body: Data
    }

    /// 解析一条完整请求，返回它和缓冲区里剩余的字节。
    static func parseRequest(_ data: Data) -> (Request, Data)? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headBytes = data[data.startIndex..<sep.lowerBound]
        guard let head = String(data: headBytes, encoding: .utf8) else { return nil }

        var lines = head.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return nil }
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard first.count >= 2 else { return nil }
        let method = String(first[0])
        let path = String(first[1])

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[k] = v
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = sep.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        guard available >= contentLength else { return nil }

        let bodyEnd = data.index(bodyStart, offsetBy: contentLength)
        let body = Data(data[bodyStart..<bodyEnd])
        let rest = Data(data[bodyEnd...])

        return (Request(method: method, path: path,
                        host: headers["host"] ?? "",
                        headers: headers, body: body), rest)
    }

    private func handle(_ req: Request, on conn: NWConnection, done: @escaping () -> Void) {
        let client = Self.peerIP(conn)
        let pathOnly = req.path.split(separator: "?").first.map(String.init) ?? req.path
        let isFeatureConfig = pathOnly.hasSuffix("/feature_configuration")
            || pathOnly == "/feature_configuration"

        if isFeatureConfig {
            switch mode {
            case .reply:
                let body = payload.body
                let sum = payload.checksum
                let head = "HTTP/1.1 200 OK\r\n"
                    + "Content-Type: application/json\r\n"
                    + "Content-Length: \(body.count)\r\n"
                    + "X-Checksum: \(sum)\r\n"
                    + "Cache-Control: no-store\r\n"
                    + "Connection: keep-alive\r\n"
                    + "\r\n"
                var out = Data(head.utf8)
                out.append(body)
                conn.send(content: out, completion: .contentProcessed { _ in
                    self.record(.hit, req, client: client, bytes: body.count,
                                checksum: sum, note: "已回 \(body.count)B")
                    done()
                })
            case .observe:
                // 观察模式不伪造，直接告诉车机拿不到，让它按自己的逻辑重试/降级。
                respond(conn, status: "404 Not Found", note: "观察模式未回包", req: req, client: client, done: done)
            }
            return
        }

        // 不是配置路径：一律回 200 + {}，让车机的连通性探测认为服务正常，
        // 不至于因为一个 404 就判定"没网"然后断开 Wi-Fi。仍然记一条 NEAR_MISS
        // 便于看出车机到底在请求什么。
        let looksFeature = pathOnly.lowercased().contains("feature")
        let body = Data("{}".utf8)
        let head = "HTTP/1.1 200 OK\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\n"
            + "Connection: keep-alive\r\n"
            + "\r\n"
        var out = Data(head.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in
            self.record(looksFeature ? .nearMiss : .nearMiss, req, client: client,
                        bytes: 2, checksum: "",
                        note: looksFeature ? "路径含 feature 但没命中，回了 200" : "非配置路径，回了 200")
            done()
        })
    }

    private func respond(_ conn: NWConnection, status: String, note: String,
                         req: Request, client: String,
                         kind: HitRecord.Kind = .nearMiss,
                         done: @escaping () -> Void) {
        let head = "HTTP/1.1 \(status)\r\n"
            + "Content-Length: 0\r\n"
            + "Connection: keep-alive\r\n"
            + "\r\n"
        let out = Data(head.utf8)
        conn.send(content: out, completion: .contentProcessed { _ in
            self.record(kind, req, client: client, bytes: 0, checksum: "", note: note)
            done()
        })
    }

    private func record(_ kind: HitRecord.Kind, _ req: Request, client: String,
                        bytes: Int, checksum: String, note: String) {
        let rec = HitRecord(ts: Date(), kind: kind,
                            method: req.method, path: req.path, host: req.host,
                            client: client, bytes: bytes, checksum: checksum, note: note)
        onRecord?(rec)
    }

    static func peerIP(_ conn: NWConnection) -> String {
        if case let .hostPort(host, _) = conn.endpoint {
            switch host {
            case .ipv4(let addr): return "\(addr)"
            case .ipv6(let addr): return "\(addr)"
            case .name(let name, _): return name
            @unknown default: return "?"
            }
        }
        return "?"
    }
}
