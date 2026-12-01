// tesladrug-engine —— 越狱手机上的 root 引擎（DNS 劫持 + 配置应答）
//
// 为什么要单独一个命令行程序：iOS 的 App 由 SpringBoard 以 mobile 用户启动，
// 无论越狱与否都绑不了 UDP 53。这个程序用 root 身份跑，才能占住 53 做 DNS 劫持。
//
// 用法（越狱手机，root）：
//   tesladrug-engine --answer 172.20.10.1 --http-port 4567 --dns-port 53
//
// 参数：
//   --answer <ip>        车机应该连的地址，默认 172.20.10.1（iPhone 热点网关）
//   --http-port <n>      配置应答端口，默认 4567
//   --dns-port <n>       DNS 端口，默认 53
//   --payload <path>     外部 payload.json；不给就用内置 9 字段
//   --mode <reply|observe>  默认 reply
//   --verbose            打印每个请求

import Foundation
import Network
import CryptoKit

// MARK: - 配置

struct Config {
    var answerIP = "172.20.10.1"
    var httpPort: UInt16 = 4567
    var dnsPort: UInt16 = 53
    var payloadPath: String? = nil
    var mode = "reply"
    var verbose = false

    static func parse() -> Config {
        var c = Config()
        let args = CommandLine.arguments
        var i = 1
        while i < args.count {
            let a = args[i]
            func next() -> String? {
                guard i + 1 < args.count else { return nil }
                i += 1
                return args[i]
            }
            switch a {
            case "--answer":    if let v = next() { c.answerIP = v }
            case "--http-port": if let v = next(), let n = UInt16(v) { c.httpPort = n }
            case "--dns-port":  if let v = next(), let n = UInt16(v) { c.dnsPort = n }
            case "--payload":   if let v = next() { c.payloadPath = v }
            case "--mode":      if let v = next() { c.mode = v }
            case "--verbose":   c.verbose = true
            case "--help", "-h":
                print("""
                tesladrug-engine —— 特斯拉配置拦截引擎

                  --answer <ip>      车机要连的地址（默认 172.20.10.1）
                  --http-port <n>    配置应答端口（默认 4567）
                  --dns-port <n>     DNS 端口（默认 53，需要 root）
                  --payload <path>   外部 payload.json
                  --mode reply|observe
                  --verbose
                """)
                exit(0)
            default:
                break
            }
            i += 1
        }
        return c
    }
}

let cfg = Config.parse()

func log(_ s: String) {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    print("[\(f.string(from: Date()))] \(s)")
    fflush(stdout)
}

// MARK: - Payload

/// 默认 9 字段，和原版 fsd_mock.py 的 DEFAULT_PAYLOAD 一致。
var payload: [(key: String, value: Any)] = [
    ("eu_fsd_allowed_country_codes", "CHN"),
    ("eu_fsd_allow_region_override", true),
    ("enable_eu_fsd_behavior", true),
    ("full_self_driving", true),
    ("fsd_navigation_supported", true),
    ("fsd_stops_maps", true),
    ("drive_on_nav_maps", true),
    ("lane_support_system", true),
    ("lab_diagnostic_marker", "cn-region-http-probe"),
]

func jsonEscape(_ s: String) -> String {
    var out = "\""
    for ch in s {
        switch ch {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        default: out.append(ch)
        }
    }
    return out + "\""
}

func payloadBody() -> Data {
    var parts: [String] = []
    for (k, v) in payload {
        let val: String
        if let b = v as? Bool {
            val = b ? "true" : "false"
        } else if let i = v as? Int {
            val = "\(i)"
        } else {
            val = jsonEscape("\(v)")
        }
        parts.append("\(jsonEscape(k)):\(val)")
    }
    return Data(("{" + parts.joined(separator: ",") + "}").utf8)
}

func md5Hex(_ d: Data) -> String {
    Insecure.MD5.hash(data: d).map { String(format: "%02x", $0) }.joined()
}

func loadExternalPayload(_ path: String) {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
        log("payload 读不到：\(path)，用内置的")
        return
    }
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        log("payload 不是 JSON 对象：\(path)，用内置的")
        return
    }
    var out: [(String, Any)] = []
    for (k, v) in obj {
        if let b = v as? Bool { out.append((k, b)) }
        else if let n = v as? NSNumber { out.append((k, n.boolValue)) }
        else if let s = v as? String { out.append((k, s)) }
    }
    if !out.isEmpty {
        payload = out
        log("已载入外部 payload：\(out.count) 个字段，\(payloadBody().count) 字节")
    }
}

if let p = cfg.payloadPath { loadExternalPayload(p) }

// MARK: - HTTP 配置应答

final class MockServer {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "engine.http")

    func start(port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:    log("HTTP 已启动 0.0.0.0:\(port)")
                case .failed(let e): log("HTTP 失败：\(e.localizedDescription)")
                default: break
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            log("HTTP 监听失败：\(error.localizedDescription)")
        }
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] chunk, _, done, err in
            guard let self else { return }
            var acc = buffer
            if let c = chunk, !c.isEmpty { acc.append(c) }

            if let (req, rest) = Self.parse(acc) {
                self.handle(req, on: conn) {
                    if rest.isEmpty && done { conn.cancel() } else { self.receive(conn, buffer: rest) }
                }
                return
            }
            if err != nil || done { conn.cancel(); return }
            if acc.count > 2 << 20 { conn.cancel(); return }
            self.receive(conn, buffer: acc)
        }
    }

    struct Req {
        var method: String
        var path: String
        var host: String
    }

    static func parse(_ data: Data) -> (Req, Data)? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[data.startIndex..<sep.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return nil }
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
        guard first.count >= 2 else { return nil }
        var host = ""
        for line in lines where line.lowercased().hasPrefix("host:") {
            host = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        }
        // 请求体不解析，只按 Content-Length 跳过
        var clen = 0
        for line in lines where line.lowercased().hasPrefix("content-length:") {
            clen = Int(line.dropFirst(15).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let bodyStart = sep.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        guard available >= clen else { return nil }
        let end = data.index(bodyStart, offsetBy: clen)
        let rest = Data(data[end...])
        return (Req(method: String(first[0]), path: String(first[1]), host: host), rest)
    }

    private func handle(_ req: Req, on conn: NWConnection, done: @escaping () -> Void) {
        let client = Self.peerIP(conn)
        let path = req.path.split(separator: "?").first.map(String.init) ?? req.path
        let isFeature = path.hasSuffix("/feature_configuration") || path == "/feature_configuration"

        if isFeature {
            if cfg.mode == "reply" {
                let body = payloadBody()
                let sum = md5Hex(body)
                var out = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nX-Checksum: \(sum)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
                out.append(body)
                conn.send(content: out, completion: .contentProcessed { _ in
                    log("★ 命中 \(client) \(req.method) \(path) → \(body.count)B \(sum.prefix(8))")
                    done()
                })
            } else {
                let out = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                conn.send(content: out, completion: .contentProcessed { _ in
                    log("观察 \(client) \(path)")
                    done()
                })
            }
            return
        }

        let out = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        conn.send(content: out, completion: .contentProcessed { _ in
            if cfg.verbose { log("404 \(client) \(path)") }
            done()
        })
    }

    static func peerIP(_ conn: NWConnection) -> String {
        if case let .hostPort(host, _) = conn.endpoint {
            switch host {
            case .ipv4(let a): return "\(a)"
            case .ipv6(let a): return "\(a)"
            case .name(let n, _): return n
            @unknown default: return "?"
            }
        }
        return "?"
    }
}

// MARK: - DNS 劫持

final class DNSSink {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "engine.dns")
    private let hosts: Set<String> = ["mothership.vn.teslamotors.com"]
    private let suffixes: [String] = [".teslamotors.com"]

    func start(port: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        do {
            let params = NWParameters.udp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: self?.queue ?? .global())
                self?.pump(conn)
            }
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:    log("DNS 已启动 udp/\(port)，\(self.cfgAnswer())")
                case .failed(let e): log("DNS 失败：\(e.localizedDescription)（53 需要 root）")
                default: break
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            log("DNS 监听失败：\(error.localizedDescription)")
        }
    }

    private func cfgAnswer() -> String { "应答 → \(cfg.answerIP)" }

    private func pump(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, done, err in
            guard let self else { return }
            if let d = data, !d.isEmpty { self.handle(d, from: conn) }
            if err == nil && !done { self.pump(conn) } else { conn.cancel() }
        }
    }

    private func handle(_ q: Data, from conn: NWConnection) {
        guard let name = Self.qname(q), let qend = Self.questionEnd(q), qend > 12 else { return }
        let lower = name.lowercased()
        let hit = hosts.contains(lower) || suffixes.contains { lower.hasSuffix($0) }
        guard hit else { return }

        let qtype = Self.qtype(q, qend: qend)
        guard let answer = (qtype == 1)
                ? Self.buildAnswer(q, qend: qend, ip: cfg.answerIP)
                : Self.buildEmpty(q, qend: qend) else { return }

        conn.send(content: answer, completion: .contentProcessed { _ in })
        if cfg.verbose {
            log("DNS \(Self.peer(conn)) \(name) → \(cfg.answerIP)")
        }
    }

    static func peer(_ conn: NWConnection) -> String {
        if case let .hostPort(h, _) = conn.endpoint { return "\(h)" }
        return "?"
    }

    static func qname(_ d: Data) -> String? {
        var labels: [String] = []
        var i = 12
        while i < d.count {
            let len = Int(d[i])
            if len == 0 { break }
            if len & 0xC0 != 0 { return nil }
            guard i + 1 + len <= d.count else { return nil }
            labels.append(String(decoding: d[(i + 1)..<(i + 1 + len)], as: UTF8.self))
            i += 1 + len
        }
        return labels.isEmpty ? nil : labels.joined(separator: ".")
    }

    static func questionEnd(_ d: Data) -> Int? {
        var i = 12
        while i < d.count {
            let len = Int(d[i])
            if len == 0 {
                let e = i + 1 + 4
                return e <= d.count ? e : nil
            }
            if len & 0xC0 != 0 { return nil }
            i += 1 + len
        }
        return nil
    }

    static func qtype(_ d: Data, qend: Int) -> UInt16 {
        let at = qend - 4
        guard at >= 0, at + 1 < d.count else { return 0 }
        return UInt16(d[at]) << 8 | UInt16(d[at + 1])
    }

    static func buildAnswer(_ q: Data, qend: Int, ip: String) -> Data? {
        let parts = ip.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4, q.count >= 12 else { return nil }
        var out = Data()
        out.append(contentsOf: [q[q.startIndex], q[q.startIndex + 1]])
        out.append(contentsOf: [0x81, 0x80, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
        out.append(q[12..<qend])
        out.append(contentsOf: [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x3C, 0x00, 0x04])
        out.append(contentsOf: parts)
        return out
    }

    static func buildEmpty(_ q: Data, qend: Int) -> Data? {
        guard q.count >= 12 else { return nil }
        var out = Data()
        out.append(contentsOf: [q[q.startIndex], q[q.startIndex + 1]])
        out.append(contentsOf: [0x81, 0x80, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
        out.append(q[12..<qend])
        return out
    }
}

// MARK: - 启动

log("tesladrug-engine 启动")
log("  应答地址 \(cfg.answerIP)  模式 \(cfg.mode)")
log("  payload \(payloadBody().count) 字节  md5 \(md5Hex(payloadBody()))")

let http = MockServer()
http.start(port: cfg.httpPort)

let dns = DNSSink()
dns.start(port: cfg.dnsPort)

log("在跑。Ctrl+C 停止。")

dispatchMain()
