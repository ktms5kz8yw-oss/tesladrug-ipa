import Foundation
import Combine

/// 本机引擎总控：4567 的 HTTP mock + 53 的 DNS sink + 记录 + 配置。
@MainActor
final class EngineController: ObservableObject {

    // 运行状态
    @Published private(set) var mockRunning = false
    @Published private(set) var mockError: String?
    @Published private(set) var dnsRunning = false
    @Published private(set) var dnsError: String?

    // 记录
    @Published private(set) var records: [HitRecord] = []
    @Published private(set) var hitCount = 0
    @Published private(set) var dnsCount = 0
    @Published private(set) var nearCount = 0

    // 配置
    @Published var payload: FeaturePayload
    @Published var mode: MockServer.Mode = .reply

    // 端口与网络
    @Published var mockPort: UInt16 = 4567
    @Published var dnsPort: UInt16 = 53
    @Published var answerIP: String
    @Published var upstream: String = "223.5.5.5" {
        didSet { defaults.set(upstream, forKey: Self.upstreamKey) }
    }
    @Published var redirectSuffixes: String = ".teslamotors.com" {
        didSet { defaults.set(redirectSuffixes, forKey: Self.suffixKey) }
    }
    @Published var redirectHosts: String = "mothership.vn.teslamotors.com" {
        didSet { defaults.set(redirectHosts, forKey: Self.hostsKey) }
    }

    // 车机
    @Published private(set) var scanning = false
    @Published private(set) var foundClients: [FoundClient] = []

    let mock = MockServer()
    let dns = DNSSink()

    private static let payloadKey = "tesladrug.payload"
    private static let hostsKey = "tesladrug.hosts"
    private static let suffixKey = "tesladrug.suffix"
    private static let upstreamKey = "tesladrug.upstream"
    private let defaults = UserDefaults.standard
    private let maxRecords = 400

    init() {
        let ip = NetInfo.preferredAnswerIP() ?? "172.20.10.1"
        answerIP = ip

        if let data = defaults.data(forKey: Self.payloadKey),
           let fields = try? JSONDecoder().decode([PayloadField].self, from: data),
           !fields.isEmpty {
            payload = FeaturePayload(fields: fields, template: .compact9)
        } else {
            payload = .make(.compact9)
        }

        // 上次填过的劫持域名要留住，不然重开 App 又要重填一遍
        if let h = defaults.string(forKey: Self.hostsKey), !h.isEmpty {
            redirectHosts = h
        }
        if let s = defaults.string(forKey: Self.suffixKey) {
            redirectSuffixes = s
        }
        if let u = defaults.string(forKey: Self.upstreamKey), !u.isEmpty {
            upstream = u
        }

        wire()
    }

    private func wire() {
        mock.onRecord = { [weak self] rec in
            Task { @MainActor in self?.append(rec) }
        }
        mock.onStateChange = { [weak self] ok, err in
            Task { @MainActor in
                self?.mockRunning = ok
                self?.mockError = err
            }
        }
        dns.onRecord = { [weak self] rec in
            Task { @MainActor in self?.append(rec) }
        }
        dns.onStateChange = { [weak self] ok, err in
            Task { @MainActor in
                self?.dnsRunning = ok
                self?.dnsError = err
            }
        }
    }

    // MARK: 启停

    func startMock() {
        mock.payload = payload
        mock.mode = mode
        mock.start(port: mockPort)
    }

    func stopMock() { mock.stop() }

    func startDNS() {
        dns.answerIP = answerIP
        dns.upstream = upstream.isEmpty ? nil : upstream
        dns.redirectHosts = Set(redirectHosts
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty })
        dns.redirectSuffixes = redirectSuffixes
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        dns.start(port: dnsPort)
    }

    func stopDNS() { dns.stop() }

    func startAll() {
        startMock()
        startDNS()
    }

    func stopAll() {
        stopMock()
        stopDNS()
    }

    // MARK: 配置

    /// 改完立刻生效：下次请求就用新 body。
    func applyPayload() {
        mock.payload = payload
        savePayload()
    }

    func setMode(_ m: MockServer.Mode) {
        mode = m
        mock.mode = m
    }

    func resetToTemplate(_ t: FeaturePayload.Template) {
        payload = .make(t)
        applyPayload()
    }

    func importJSON(_ text: String) -> String? {
        guard let data = text.data(using: .utf8) else { return "编码不对" }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return "不是合法的 JSON 对象"
        }
        guard !obj.isEmpty else { return "JSON 是空的" }
        payload = .fromJSON(obj)
        applyPayload()
        return nil
    }

    private func savePayload() {
        if let data = try? JSONEncoder().encode(payload.fields) {
            UserDefaults.standard.set(data, forKey: Self.payloadKey)
        }
    }

    // MARK: 记录

    private func append(_ rec: HitRecord) {
        records.insert(rec, at: 0)
        if records.count > maxRecords {
            records.removeLast(records.count - maxRecords)
        }
        switch rec.kind {
        case .hit: hitCount += 1
        case .dns: dnsCount += 1
        case .nearMiss, .observe: nearCount += 1
        }
    }

    func clearRecords() {
        records.removeAll()
        hitCount = 0
        dnsCount = 0
        nearCount = 0
    }

    // MARK: 车机发现

    func scanForCar() {
        guard !scanning else { return }
        scanning = true
        let prefix: String
        if let ip = NetInfo.hotspotIP() {
            prefix = ip.components(separatedBy: ".").dropLast().joined(separator: ".") + "."
        } else {
            // 没开热点就在 Wi-Fi 网段上找
            let base = (NetInfo.preferredAnswerIP() ?? "192.168.1.1")
                .components(separatedBy: ".").dropLast().joined(separator: ".")
            prefix = base + "."
        }
        Task {
            let found = await NetInfo.scanClients(prefix: prefix)
            self.foundClients = found
            self.scanning = false
        }
    }

    // MARK: 体检

    struct Check: Identifiable {
        let id = UUID()
        let title: String
        let ok: Bool
        let detail: String
    }

    /// 一次把链路上每一环都过一遍，说清楚断在哪。
    func diagnose() -> [Check] {
        var out: [Check] = []

        let hotspot = NetInfo.hotspotIP()
        out.append(.init(title: "个人热点",
                         ok: hotspot != nil,
                         detail: hotspot.map { "已在 \($0)，车机应连这个热点" }
                            ?? "没检测到 172.20.10.1。去 设置 → 个人热点 打开，并把「允许他人加入」打开"))

        out.append(.init(title: "HTTP 引擎 :\(mockPort)",
                         ok: mockRunning,
                         detail: mockRunning
                            ? "在监听，车机请求 /feature_configuration 会拿到 \(payload.byteCount)B 配置"
                            : (mockError ?? "未启动")))

        out.append(.init(title: "DNS 引擎 :\(dnsPort)",
                         ok: dnsRunning,
                         detail: dnsRunning
                            ? "在监听，\(redirectHosts) 解析到 \(answerIP)"
                            : (dnsError ?? "未启动。53 是特权端口，需要 root，见 README")))

        out.append(.init(title: "应答地址",
                         ok: IPv4(answerIP) != nil,
                         detail: "\(answerIP) —— 车机会连这个地址的 \(mockPort) 端口"))

        out.append(.init(title: "配置体积",
                         ok: payload.byteCount > 0 && payload.byteCount < 1200,
                         detail: "\(payload.byteCount) B / md5 \(payload.checksum.prefix(8))…"))

        out.append(.init(title: "模式",
                         ok: true,
                         detail: mode == .reply ? "reply：命中就回篡改后的配置" : "observe：只记录，不回包"))

        out.append(.init(title: "已收到车机请求",
                         ok: hitCount > 0,
                         detail: hitCount > 0
                            ? "\(hitCount) 次命中，最后一条 \(records.first?.ts.formatted(date: .omitted, time: .standard) ?? "")"
                            : "还没命中过。车机大约 12 小时才查一次配置，可以锁车再解锁、或重启车机网络来催"))
        return out
    }
}
