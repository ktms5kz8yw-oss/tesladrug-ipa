import Foundation

/// 遥控跑在电脑 / 树莓派上的原版 Tesla-drug 看板（默认 8899）。
/// 这一层让"引擎在别的机器上、手机只看"这条路也能走通。
@MainActor
final class RemoteModel: ObservableObject {

    @Published var host: String {
        didSet { UserDefaults.standard.set(host, forKey: "tesladrug.remoteHost") }
    }
    @Published private(set) var state: RemoteState?
    @Published private(set) var connected = false
    @Published private(set) var lastError: String?
    @Published private(set) var activity: [String] = []
    @Published private(set) var busy = false
    @Published private(set) var latencyMS: Int?

    private var pollTask: Task<Void, Never>?
    private var failureStreak = 0

    init() {
        host = UserDefaults.standard.string(forKey: "tesladrug.remoteHost") ?? "192.168.137.1:8899"
    }

    private var base: URL? {
        let h = host.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty else { return nil }
        return URL(string: h.hasPrefix("http") ? h : "http://\(h)")
    }

    // MARK: 生命周期

    func connect() {
        guard let base else { lastError = "地址为空"; return }
        stopPolling()
        busy = true
        Task {
            do {
                _ = try await get(base, "/api/state")
                connected = true
                lastError = nil
                failureStreak = 0
                note("已连接 \(base.absoluteString)")
                startPolling()
                await refresh()
            } catch {
                connected = false
                lastError = describe(error)
                note("连接失败：\(describe(error))")
            }
            busy = false
        }
    }

    func disconnect() {
        stopPolling()
        connected = false
        state = nil
        lastError = nil
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: 读

    func refresh() async {
        guard let base else { return }
        let t0 = Date()
        do {
            let data = try await get(base, "/api/state")
            let decoded = try JSONDecoder().decode(RemoteState.self, from: data)
            state = decoded
            connected = true
            latencyMS = Int(Date().timeIntervalSince(t0) * 1000)
            failureStreak = 0
            lastError = nil
        } catch {
            failureStreak += 1
            if failureStreak >= 3 {
                connected = false
                lastError = describe(error)
                stopPolling()
            }
        }
    }

    // MARK: 写

    func startProxy(_ mode: String) { post("/api/proxy/\(mode)/start") }
    func stopProxy(_ mode: String) { post("/api/proxy/\(mode)/stop") }
    func hotspot(_ action: String) { post("/api/hotspot/\(action)") }
    func clearLogs() { post("/api/logs/clear") }
    func selftest() { post("/api/selftest") }

    func setMode(_ mode: String) {
        post("/api/mode", body: ["mode": mode])
    }

    /// 把本地编辑好的配置推到远端。
    func pushPayload(_ object: [String: Any]) {
        post("/api/payload", body: ["payload": object])
    }

    func resetPayload() {
        post("/api/payload/reset")
    }

    private func post(_ path: String, body: [String: Any]? = nil) {
        guard let base else { return }
        busy = true
        Task {
            do {
                let data: Data
                if let body {
                    data = try await request(base, path, method: "POST", body: body)
                } else {
                    data = try await request(base, path, method: "POST", body: nil)
                }
                let text = String(data: data, encoding: .utf8) ?? ""
                note("POST \(path) → \(text.prefix(160))")
                await refresh()
            } catch {
                note("POST \(path) 失败：\(describe(error))")
                lastError = describe(error)
            }
            busy = false
        }
    }

    // MARK: HTTP

    private func get(_ base: URL, _ path: String) async throws -> Data {
        try await request(base, path, method: "GET", body: nil)
    }

    private func request(_ base: URL, _ path: String, method: String,
                         body: [String: Any]?) async throws -> Data {
        guard let url = URL(string: path, relativeTo: base) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 6
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "tesladrug", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])
        }
        return data
    }

    // MARK: 工具

    private func note(_ s: String) {
        activity.insert("[\(Date().formatted(date: .omitted, time: .standard))] \(s)", at: 0)
        if activity.count > 80 { activity.removeLast(activity.count - 80) }
    }

    private func describe(_ e: Error) -> String {
        if let u = e as? URLError {
            switch u.code {
            case .cannotConnectToHost, .cannotFindHost:
                return "连不上 \(host) —— 电脑上的看板起了吗？防火墙放行 8899 了吗？"
            case .timedOut:
                return "超时 \(host)"
            default:
                return u.localizedDescription
            }
        }
        return e.localizedDescription
    }
}
