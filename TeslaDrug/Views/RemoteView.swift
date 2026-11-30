import SwiftUI

struct RemoteView: View {
    @EnvironmentObject private var remote: RemoteModel
    @EnvironmentObject private var engine: EngineController
    @State private var hostInput = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    connectCard
                    if let s = remote.state {
                        statusCard(s)
                        proxyCard(s)
                        if !s.hits.isEmpty { remoteHitsCard(s) }
                    }
                    logCard
                    footnote
                }
                .padding(15)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("远端看板")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .onAppear { hostInput = remote.host }
        }
    }

    // MARK: 连接

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                SectionTitle(text: "原版看板")
                Dot(color: remote.connected ? Theme.good : Theme.textFaint)
            }
            Text("引擎跑在电脑 / 树莓派上时，这里遥控它。跑在手机上就不用管这一页。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("192.168.137.1:8899", text: $hostInput)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .focused($focused)
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.cardAlt))
                Button {
                    focused = false
                    remote.host = hostInput
                    remote.connect()
                } label: {
                    Text(remote.connected ? "重连" : "连接")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.accent.opacity(0.18)))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }

            if let err = remote.lastError {
                Text(err)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Theme.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if remote.connected {
                HStack(spacing: 9) {
                    Stat(title: "延迟", value: remote.latencyMS.map(String.init) ?? "—", unit: "ms")
                    Stat(title: "命中", value: "\(remote.state?.stats?.hits ?? 0)", color: Theme.good)
                    Stat(title: "流", value: "\(remote.state?.stats?.flows ?? 0)", color: Theme.info)
                }
                BigButton(title: "断开", icon: "wifi.slash", color: Theme.bad) {
                    remote.disconnect()
                }
            }
        }
        .panel()
    }

    // MARK: 远端状态

    private func statusCard(_ s: RemoteState) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(text: "远端状态")
            Row(label: "本机地址", value: s.localIPs.joined(separator: " · "))
            Row(label: "热点", value: "\(s.hotspot?.state ?? "?") \(s.hotspot?.ssid ?? "")".trimmingCharacters(in: .whitespaces))
            if let car = s.car {
                Row(label: "车机", value: "\(car.ip) \(car.online ? "在线" : "离线")",
                    color: car.online ? Theme.good : Theme.warn)
                Row(label: "车机来源", value: car.source)
                if !car.hosts.isEmpty {
                    Row(label: "车机访问过", value: car.hosts.joined(separator: ", "))
                }
            } else {
                Row(label: "车机", value: "还没识别到", color: Theme.warn)
            }
            if let resp = s.response {
                Row(label: "当前响应", value: "\(resp.bytes) B · \(resp.md5.prefix(12))…")
                Row(label: "配置来源", value: resp.source)
            }
            Row(label: "模式", value: s.mode == "reply" ? "reply（回包）" : "observe（只观察）",
                color: s.mode == "reply" ? Theme.good : Theme.info)
        }
        .panel()
    }

    // MARK: 代理控制

    private func proxyCard(_ s: RemoteState) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(text: "代理")

            proxyRow(name: "反向 4567（明文，不用证书）",
                     info: s.mitm["reverse"], key: "reverse")
            proxyRow(name: "正向 8080（走 CA）",
                     info: s.mitm["proxy"], key: "proxy")

            Divider().overlay(Theme.stroke)

            HStack(spacing: 9) {
                BigButton(title: "reply", icon: "arrow.uturn.backward", color: Theme.good) {
                    remote.setMode("reply")
                }
                BigButton(title: "observe", icon: "eye", color: Theme.info) {
                    remote.setMode("observe")
                }
            }

            HStack(spacing: 9) {
                BigButton(title: "热点开", icon: "wifi", color: Theme.accent) {
                    remote.hotspot("start")
                }
                BigButton(title: "热点关", icon: "wifi.slash", color: Theme.textDim) {
                    remote.hotspot("stop")
                }
            }

            HStack(spacing: 9) {
                BigButton(title: "自检", icon: "stethoscope", color: Theme.info) {
                    remote.selftest()
                }
                BigButton(title: "清日志", icon: "trash", color: Theme.bad) {
                    remote.clearLogs()
                }
            }

            BigButton(title: "把本地配置推到远端", icon: "arrow.up.to.line", color: Theme.accent) {
                remote.pushPayload(engine.payload.asJSONObject)
            }
        }
        .panel()
    }

    private func proxyRow(name: String, info: RemoteMitmInfo?, key: String) -> some View {
        let running = info?.running ?? false
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Dot(color: running ? Theme.good : Theme.textFaint)
                Text(name)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text(running ? ":\(info?.port ?? 0)" : "停")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(running ? Theme.good : Theme.textFaint)
            }
            HStack(spacing: 8) {
                BigButton(title: running ? "停止" : "启动",
                          icon: running ? "stop.fill" : "play.fill",
                          color: running ? Theme.bad : Theme.accent) {
                    if running {
                        remote.stopProxy(key)
                    } else {
                        remote.startProxy(key)
                    }
                }
            }
        }
    }

    // MARK: 远端命中

    private func remoteHitsCard(_ s: RemoteState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "远端命中", trailing: "最近 \(min(s.hits.count, 12)) 条")
            ForEach(s.hits.prefix(12)) { h in
                HStack(alignment: .top, spacing: 7) {
                    Text(h.kind)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.good)
                        .frame(width: 58, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(h.shortPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Text("\(h.client) · \(h.reqBytes.map(String.init) ?? "—") B")
                            .font(.system(size: 9.5, design: .rounded))
                            .foregroundStyle(Theme.textFaint)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .panel()
    }

    // MARK: 日志

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(text: "操作日志")
            if remote.activity.isEmpty {
                Text("还没有动作。")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
            } else {
                ForEach(Array(remote.activity.prefix(10).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .panel()
    }

    private var footnote: some View {
        Text("远端这套对应原版 app/web/server.py 的接口：GET /api/state、POST /api/proxy/<reverse|proxy>/<start|stop>、POST /api/payload、POST /api/mode。")
            .font(.system(size: 10, design: .rounded))
            .foregroundStyle(Theme.textFaint)
            .padding(.horizontal, 3)
    }
}
