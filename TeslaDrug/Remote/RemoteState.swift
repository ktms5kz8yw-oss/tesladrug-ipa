import Foundation

// MARK: - 宽松解码

extension KeyedDecodingContainer {
    private func ck(_ name: String) -> Key? { Key(stringValue: name) }

    func b(_ name: String) -> Bool {
        guard let k = ck(name), let v = (try? decodeIfPresent(Bool.self, forKey: k)) ?? nil else { return false }
        return v
    }
    func i(_ name: String) -> Int {
        guard let k = ck(name), let v = (try? decodeIfPresent(Int.self, forKey: k)) ?? nil else { return 0 }
        return v
    }
    func iOpt(_ name: String) -> Int? {
        guard let k = ck(name) else { return nil }
        return (try? decodeIfPresent(Int.self, forKey: k)) ?? nil
    }
    func s(_ name: String) -> String {
        guard let k = ck(name), let v = (try? decodeIfPresent(String.self, forKey: k)) ?? nil else { return "" }
        return v
    }
    func sOpt(_ name: String) -> String? {
        guard let k = ck(name), let v = (try? decodeIfPresent(String.self, forKey: k)) ?? nil else { return nil }
        return v.isEmpty ? nil : v
    }
    func d(_ name: String) -> Double {
        guard let k = ck(name), let v = (try? decodeIfPresent(Double.self, forKey: k)) ?? nil else { return 0 }
        return v
    }
    func obj<T: Decodable>(_ name: String, _ t: T.Type) -> T? {
        guard let k = ck(name) else { return nil }
        return (try? decodeIfPresent(T.self, forKey: k)) ?? nil
    }
    func arr<T: Decodable>(_ name: String, _ t: T.Type) -> [T]? {
        guard let k = ck(name) else { return nil }
        return (try? decodeIfPresent([T].self, forKey: k)) ?? nil
    }
    func strings(_ name: String) -> [String] { arr(name, String.self) ?? [] }
    func ints(_ name: String) -> [Int] { arr(name, Int.self) ?? [] }
}

// MARK: - 任意 JSON

enum JSONValue: Decodable, CustomStringConvertible {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Int.self) { self = .int(v); return }
        if let v = try? c.decode(Double.self) { self = .double(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        self = .null
    }

    var description: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return "\(i)"
        case .double(let d): return String(format: "%g", d)
        case .string(let s): return s
        case .array(let a): return "[" + a.map(\.description).joined(separator: ", ") + "]"
        case .object(let o):
            return "{" + o.keys.sorted().map { "\($0): \(o[$0]!.description)" }.joined(separator: ", ") + "}"
        }
    }

    var keys: [String] {
        if case .object(let o) = self { return o.keys.sorted() }
        return []
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    /// 转成可以直接交给 JSONSerialization 的 Swift 值。
    var anyValue: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .array(let a): return a.map(\.anyValue)
        case .object(let o): return o.mapValues(\.anyValue)
        }
    }
}

// MARK: - 原版看板（8899）的数据结构
//
// 对应 Tesla-drug 的 app/web/server.py: build_state()。字段会随版本演进，
// 所以照样"缺就默认、类型不对就默认"。

struct RemoteHit: Decodable, Identifiable {
    var id = UUID()
    var ts = ""
    var kind = ""
    var method = ""
    var url = ""
    var client = ""
    var hostHeader = ""
    var userAgent = ""
    var reqBytes: Int?
    var reqMD5 = ""
    var reqCType = ""
    var reqFile = ""
    var mode = ""

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        ts = c.s("ts"); kind = c.s("kind"); method = c.s("method")
        url = c.s("url"); client = c.s("client")
        hostHeader = c.s("host_header"); userAgent = c.s("user_agent")
        reqBytes = c.iOpt("req_bytes"); reqMD5 = c.s("req_md5")
        reqCType = c.s("req_ctype"); reqFile = c.s("req_file"); mode = c.s("mode")
    }
    enum K: String, CodingKey {
        case ts, kind, method, url, client, host_header, user_agent,
             req_bytes, req_md5, req_ctype, req_file, mode
    }

    var shortPath: String {
        guard let r = url.range(of: "://") else { return url }
        let after = url[r.upperBound...]
        if let slash = after.firstIndex(of: "/") { return String(after[slash...]) }
        return "/"
    }
}

struct RemoteMitmInfo: Decodable {
    var running = false
    var port = 0
    var pid: Int?
    var since: String?
    var upstream: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        running = c.b("running"); port = c.i("port")
        pid = c.iOpt("pid"); since = c.sOpt("since"); upstream = c.sOpt("upstream")
    }
    enum K: String, CodingKey { case running, port, pid, since, upstream }
}

struct RemoteCar: Decodable {
    var ip = ""
    var mac: String?
    var hits = 0
    var flows = 0
    var lastSeen: String?
    var source = ""
    var online = false
    var hosts: [String] = []
    var lastSeenAgo: Int?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        ip = c.s("ip"); mac = c.sOpt("mac")
        hits = c.i("hits"); flows = c.i("flows")
        lastSeen = c.sOpt("last_seen"); source = c.s("source")
        online = c.b("online"); hosts = c.strings("hosts")
        lastSeenAgo = c.iOpt("last_seen_ago")
    }
    enum K: String, CodingKey {
        case ip, mac, hits, flows, last_seen, source, online, hosts, last_seen_ago
    }
}

struct RemoteHotspot: Decodable {
    var state = "unknown"
    var ssid: String?
    var clients: [JSONValue] = []
    var error: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        state = c.s("state"); ssid = c.sOpt("ssid")
        clients = c.arr("clients", JSONValue.self) ?? []
        error = c.sOpt("error")
    }
    enum K: String, CodingKey { case state, ssid, clients, error }
}

struct RemoteStats: Decodable {
    var hits = 0, flows = 0, near = 0
    var byHost: [String: Int] = [:]
    var lastHit: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        hits = c.i("hits"); flows = c.i("flows"); near = c.i("near")
        byHost = (try? c.decodeIfPresent([String: Int].self,
                                         forKey: K(stringValue: "by_host")!)) ?? nil ?? [:]
        lastHit = c.sOpt("last_hit")
    }
    enum K: String, CodingKey { case hits, flows, near, by_host, last_hit }
}

struct RemoteResponse: Decodable {
    var bytes = 0
    var md5 = ""
    var body = ""
    var source = ""

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        bytes = c.i("bytes"); md5 = c.s("md5")
        body = c.s("body"); source = c.s("source")
    }
    enum K: String, CodingKey { case bytes, md5, body, source }
}

struct RemoteState: Decodable {
    var now = ""
    var localIPs: [String] = []
    var mitm: [String: RemoteMitmInfo] = [:]
    var hotspot: RemoteHotspot?
    var car: RemoteCar?
    var stats: RemoteStats?
    var hits: [RemoteHit] = []
    var flows: [RemoteHit] = []
    var response: RemoteResponse?
    var mode = "reply"
    var lastRequest: RemoteHit?
    var payload: JSONValue?
    var ignoreHosts: [String] = []

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        now = c.s("now")
        localIPs = c.strings("local_ips")
        mitm = (try? c.decodeIfPresent([String: RemoteMitmInfo].self,
                                       forKey: K(stringValue: "mitm")!)) ?? nil ?? [:]
        hotspot = c.obj("hotspot", RemoteHotspot.self)
        car = c.obj("car", RemoteCar.self)
        stats = c.obj("stats", RemoteStats.self)
        hits = c.arr("hits", RemoteHit.self) ?? []
        flows = c.arr("flows", RemoteHit.self) ?? []
        response = c.obj("response", RemoteResponse.self)
        mode = c.s("mode")
        lastRequest = c.obj("last_request", RemoteHit.self)
        payload = c.obj("payload", JSONValue.self)
        ignoreHosts = c.strings("ignore_hosts")
    }
    enum K: String, CodingKey {
        case now, local_ips, mitm, hotspot, car, stats, hits, flows,
             response, mode, last_request, payload, ignore_hosts
    }

    var reverseRunning: Bool { mitm["reverse"]?.running ?? false }
    var proxyRunning: Bool { mitm["proxy"]?.running ?? false }
}
