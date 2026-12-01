import Foundation
import Network

/// 本地 DNS sink：把车机对配置域名的查询指到本机。
///
/// 对应原版 `dns_sink.py`。这一步是整个链路唯一必须占 **UDP 53** 的地方，
/// 而 53 是特权端口 —— iOS 上只有 root 进程能绑。绑不上时这里会明确报出来，
/// 不影响 4567 那半边继续跑。
final class DNSSink {

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "tesladrug.dns", qos: .userInitiated)

    /// 完全匹配的域名。
    var redirectHosts: Set<String> = ["mothership.vn.teslamotors.com"]
    /// 后缀匹配，命中即劫持。
    var redirectSuffixes: [String] = [".teslamotors.com"]
    /// 应答用的 A 记录，通常是本机在热点网段的地址。
    var answerIP: String = "172.20.10.1"
    /// 未命中的查询往哪转发；nil = 直接回 NXDOMAIN。
    var upstream: String? = "223.5.5.5"

    var isRunning: Bool { listener != nil }

    var onRecord: ((HitRecord) -> Void)?
    var onStateChange: ((Bool, String?) -> Void)?

    private(set) var port: UInt16 = 53

    // MARK: 生命周期

    func start(port: UInt16) {
        stop()
        self.port = port
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange?(false, "端口不合法：\(port)")
            return
        }
        do {
            let params = NWParameters.udp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: nwPort)
            l.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.onStateChange?(true, nil)
                case .failed(let err):
                    let hint: String
                    if port == 53 {
                        hint = "监听 53 失败：\(err.localizedDescription)。"
                            + "53 是特权端口，普通 App 绑不上，需要以 root 运行（越狱 launchd / rootful 助手）。"
                    } else {
                        hint = "监听 \(port) 失败：\(err.localizedDescription)"
                    }
                    self?.onStateChange?(false, hint)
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
    }

    // MARK: 收包

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        pump(conn)
    }

    private func pump(_ conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.handle(data, from: conn)
            }
            if error == nil && !isComplete {
                self.pump(conn)
            } else {
                conn.cancel()
            }
        }
    }

    private func handle(_ query: Data, from conn: NWConnection) {
        guard let name = Self.qname(query), let qend = Self.questionEnd(query), qend > 12 else {
            return
        }
        let qtype = Self.qtype(query, questionEnd: qend)
        let client = MockServer.peerIP(conn)
        let lower = name.lowercased()

        let redirected = redirectHosts.contains(lower)
            || redirectSuffixes.contains { lower.hasSuffix($0) }

        if redirected && qtype == 1 {
            guard let answer = Self.buildAnswer(query: query, questionEnd: qend, ip: answerIP) else {
                return
            }
            conn.send(content: answer, completion: .contentProcessed { _ in })
            onRecord?(HitRecord(ts: Date(), kind: .dns, method: "A",
                                path: name, host: name, client: client,
                                bytes: answer.count, checksum: "",
                                note: "→ \(answerIP)"))
            return
        }

        if redirected {
            // AAAA 之类的查询，回空应答，让车机落回 A。
            let empty = Self.buildEmpty(query: query, questionEnd: qend)
            conn.send(content: empty, completion: .contentProcessed { _ in })
            onRecord?(HitRecord(ts: Date(), kind: .dns, method: "qtype\(qtype)",
                                path: name, host: name, client: client,
                                bytes: empty.count, checksum: "",
                                note: "空应答（只要 A）"))
            return
        }

        // 未命中：有上游就转发，没有就 NXDOMAIN。
        if let upstream, let up = IPv4(upstream) {
            forward(query, to: up, replyTo: conn, name: name)
        } else {
            let nx = Self.buildNXDOMAIN(query: query, questionEnd: qend)
            conn.send(content: nx, completion: .contentProcessed { _ in })
            onRecord?(HitRecord(ts: Date(), kind: .dns, method: "qtype\(qtype)",
                                path: name, host: name, client: client,
                                bytes: nx.count, checksum: "",
                                note: "NXDOMAIN（不在劫持名单）"))
        }
    }

    private func forward(_ query: Data, to upstream: IPv4, replyTo conn: NWConnection, name: String) {
        let params = NWParameters.udp
        // NWEndpoint.Host.ipv4 要的是 Network 框架的 IPv4Address，
        // 不是我们自己的 IPv4 结构体，这里直接用字符串构造 Host。
        let upConn = NWConnection(host: NWEndpoint.Host(upstream.description),
                                  port: NWEndpoint.Port(rawValue: 53)!,
                                  using: params)
        let client = MockServer.peerIP(conn)
        upConn.stateUpdateHandler = { (state: NWConnection.State) in
            if case .ready = state {
                upConn.send(content: query, completion: .contentProcessed { _ in })
                upConn.receiveMessage { data, _, _, err in
                    if let data, !data.isEmpty {
                        conn.send(content: data, completion: .contentProcessed { _ in })
                        self.onRecord?(HitRecord(ts: Date(), kind: .dns, method: "FWD",
                                                 path: name, host: name, client: client,
                                                 bytes: data.count, checksum: "",
                                                 note: "转发 \(upstream.description)"))
                    } else if err != nil {
                        conn.cancel()
                    }
                    upConn.cancel()
                }
            } else if case .failed = state {
                upConn.cancel()
            }
        }
        upConn.start(queue: queue)

        // 上游没回应就别让车机干等
        queue.asyncAfter(deadline: .now() + 2.5) {
            upConn.cancel()
        }
    }

    // MARK: 报文

    /// 从 offset 12 读 question 的 qname。
    static func qname(_ d: Data) -> String? {
        var labels: [String] = []
        var i = 12
        while i < d.count {
            let len = Int(d[i])
            if len == 0 { break }
            if len & 0xC0 != 0 { return nil }        // query 里不该出现压缩指针
            guard i + 1 + len <= d.count else { return nil }
            labels.append(String(decoding: d[(i + 1)..<(i + 1 + len)], as: UTF8.self))
            i += 1 + len
        }
        guard !labels.isEmpty else { return nil }
        return labels.joined(separator: ".")
    }

    /// question 段结束位置（qname + qtype + qclass 之后）。
    static func questionEnd(_ d: Data) -> Int? {
        var i = 12
        while i < d.count {
            let len = Int(d[i])
            if len == 0 {
                let end = i + 1 + 4
                return end <= d.count ? end : nil
            }
            if len & 0xC0 != 0 { return nil }
            i += 1 + len
        }
        return nil
    }

    static func qtype(_ d: Data, questionEnd: Int) -> UInt16 {
        let at = questionEnd - 4
        guard at >= 0, at + 1 < d.count else { return 0 }
        return UInt16(d[at]) << 8 | UInt16(d[at + 1])
    }

    /// 正常应答：header + 原 question + 一条 A 记录。
    static func buildAnswer(query: Data, questionEnd: Int, ip: String) -> Data? {
        guard query.count >= 12, questionEnd <= query.count,
              let addr = IPv4(ip) else { return nil }
        var out = Data(capacity: questionEnd + 16)
        out.append(contentsOf: [query[query.startIndex], query[query.startIndex + 1]])  // ID
        out.append(contentsOf: [0x81, 0x80])   // QR=1 RD=1 RA=1 RCODE=0
        out.append(contentsOf: [0x00, 0x01])   // QDCOUNT
        out.append(contentsOf: [0x00, 0x01])   // ANCOUNT
        out.append(contentsOf: [0x00, 0x00])
        out.append(contentsOf: [0x00, 0x00])
        out.append(query[12..<questionEnd])
        out.append(contentsOf: [0xC0, 0x0C])           // 指向 question 的 name
        out.append(contentsOf: [0x00, 0x01])           // TYPE A
        out.append(contentsOf: [0x00, 0x01])           // CLASS IN
        out.append(contentsOf: [0x00, 0x00, 0x00, 0x3C]) // TTL 60
        out.append(contentsOf: [0x00, 0x04])
        out.append(contentsOf: addr.bytes)
        return out
    }

    /// 空应答（ANCOUNT=0），用于 AAAA 等。
    static func buildEmpty(query: Data, questionEnd: Int) -> Data {
        var out = Data(capacity: questionEnd)
        out.append(contentsOf: [query[query.startIndex], query[query.startIndex + 1]])
        out.append(contentsOf: [0x81, 0x80])
        out.append(contentsOf: [0x00, 0x01])
        out.append(contentsOf: [0x00, 0x00])
        out.append(contentsOf: [0x00, 0x00])
        out.append(contentsOf: [0x00, 0x00])
        out.append(query[12..<questionEnd])
        return out
    }

    /// NXDOMAIN。
    static func buildNXDOMAIN(query: Data, questionEnd: Int) -> Data {
        var out = Data(capacity: questionEnd)
        out.append(contentsOf: [query[query.startIndex], query[query.startIndex + 1]])
        out.append(contentsOf: [0x81, 0x83])   // RCODE=3
        out.append(contentsOf: [0x00, 0x01])
        out.append(contentsOf: [0x00, 0x00])
        out.append(contentsOf: [0x00, 0x00])
        out.append(contentsOf: [0x00, 0x00])
        out.append(query[12..<questionEnd])
        return out
    }
}

/// 极简 IPv4 值类型，省得在 DNS 构造里到处碰 inet_pton。
struct IPv4 {
    let bytes: [UInt8]

    init?(_ s: String) {
        var nums: [UInt8] = []
        for part in s.split(separator: ".") {
            guard let v = UInt8(part) else { return nil }
            nums.append(v)
        }
        guard nums.count == 4 else { return nil }
        bytes = nums
    }

    var description: String {
        bytes.map(String.init).joined(separator: ".")
    }
}
