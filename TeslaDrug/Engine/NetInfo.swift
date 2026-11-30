import Foundation
import Network

/// 扫描结果。
struct FoundClient: Identifiable, Equatable {
    let ip: String
    let open: [UInt16]
    var id: String { ip }
}

/// 网络探测：本机地址、热点网段、车机在哪。
enum NetInfo {

    struct Iface {
        let name: String
        let ip: String
        let isHotspot: Bool
    }

    /// 列出所有 IPv4 接口。iPhone 开个人热点时会出现 172.20.10.1 的共享接口。
    static func interfaces() -> [Iface] {
        var out: [Iface] = []
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return out }
        defer { freeifaddrs(addrs) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let ifa = cur.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let len = socklen_t(addr.pointee.sa_len)
                if getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    let name = String(cString: ifa.ifa_name)
                    if !ip.isEmpty, !ip.hasPrefix("127.") {
                        out.append(Iface(name: name, ip: ip,
                                         isHotspot: ip.hasPrefix("172.20.10.")))
                    }
                }
            }
            ptr = ifa.ifa_next
        }
        return out
    }

    /// 热点网段的本机地址（iPhone 个人热点固定 172.20.10.1）。
    static func hotspotIP() -> String? {
        interfaces().first(where: { $0.isHotspot })?.ip
    }

    /// 发给车机的应答地址：优先热点地址，其次 Wi-Fi 地址。
    static func preferredAnswerIP() -> String? {
        let list = interfaces()
        if let h = list.first(where: { $0.isHotspot }) { return h.ip }
        // en0 = Wi-Fi（10.x / 192.168.x 常见）
        if let w = list.first(where: { $0.name == "en0" }) { return w.ip }
        return list.first?.ip
    }

    static func summary() -> String {
        let list = interfaces()
        if list.isEmpty { return "没有可用网络接口" }
        return list.map { "\($0.name) \($0.ip)" }.joined(separator: " · ")
    }

    // MARK: 车机发现

    /// 对一个 IP:port 做一次 TCP 连接尝试。
    static func probe(ip: String, port: UInt16, timeout: TimeInterval = 0.45) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                cont.resume(returning: false); return
            }
            let conn = NWConnection(host: NWEndpoint.Host(ip), port: nwPort, using: .tcp)
            let box = BoolBox()
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if box.once() { cont.resume(returning: true) }
                    conn.cancel()
                case .failed, .cancelled:
                    if box.once() { cont.resume(returning: false) }
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if box.once() { cont.resume(returning: false) }
                conn.cancel()
            }
        }
    }

    /// 扫一个 /24 里的候选地址，找出开着 443 或 4567 的设备。
    static func scanClients(prefix: String,
                            ports: [UInt16] = [443, 4567, 80],
                            limit: Int = 254) async -> [FoundClient] {
        var results: [FoundClient] = []
        let hosts = (2...max(2, limit)).map { "\(prefix)\($0)" }

        await withTaskGroup(of: FoundClient?.self) { group in
            var iterator = hosts.makeIterator()
            var inflight = 0
            let maxConcurrent = 40

            func addNext() -> Bool {
                guard let ip = iterator.next() else { return false }
                inflight += 1
                group.addTask {
                    var open: [UInt16] = []
                    for p in ports {
                        if await probe(ip: ip, port: p) { open.append(p) }
                    }
                    return open.isEmpty ? nil : FoundClient(ip: ip, open: open)
                }
                return true
            }

            while inflight < maxConcurrent, addNext() {}
            while let r = await group.next() {
                inflight -= 1
                if let r { results.append(r) }
                _ = addNext()
            }
        }
        return results.sorted { $0.ip < $1.ip }
    }
}

/// 只放行一次的闸门，避免 continuation 被 resume 两次。
final class BoolBox: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func once() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}
