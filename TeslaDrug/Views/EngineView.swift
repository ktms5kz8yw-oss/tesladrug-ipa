import SwiftUI
import UIKit

struct EngineView: View {
    @EnvironmentObject private var engine: EngineController
    @State private var showChecks = false

    private var anyRunning: Bool { engine.mockRunning || engine.dnsRunning }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    masterCard
                    mockCard
                    dnsCard
                    if showChecks { checkCard }
                    networkCard
                    scanCard
                    footnote
                }
                .padding(15)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("本机引擎")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation { showChecks.toggle() }
                    } label: {
                        Image(systemName: showChecks ? "checklist.checked" : "checklist")
                            .font(.system(size: 13, weight: .semibold))
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("收起键盘") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                    }
                }
            }
        }
    }

    // MARK: 总开关

    private var masterCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(anyRunning ? "引擎运行中" : "引擎已停止")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(anyRunning ? Theme.good : Theme.text)
                    Text(engine.mode == .reply
                         ? "车机来取配置就直接回篡改后的那份"
                         : "只记录请求，不回包")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Theme.textFaint)
                }
                Spacer()
                Dot(color: anyRunning ? Theme.good : Theme.textFaint, size: 11)
            }

            HStack(spacing: 9) {
                BigButton(title: anyRunning ? "全部停止" : "启动引擎",
                          icon: anyRunning ? "stop.fill" : "play.fill",
                          color: anyRunning ? Theme.bad : Theme.accent,
                          solid: !anyRunning) {
                    if anyRunning {
                        engine.stopAll()
                        BackgroundKeeper.shared.stop()
                    } else {
                        engine.startAll()
                        BackgroundKeeper.shared.start()
                    }
                }
                BigButton(title: engine.mode == .reply ? "切到观察" : "切到回包",
                          icon: "arrow.triangle.2.circlepath",
                          color: Theme.info) {
                    engine.setMode(engine.mode == .reply ? .observe : .reply)
                }
            }

            HStack(spacing: 8) {
                Stat(title: "命中", value: "\(engine.hitCount)", color: Theme.good)
                Stat(title: "擦边", value: "\(engine.nearCount)", color: Theme.warn)
                Stat(title: "DNS", value: "\(engine.dnsCount)", color: Theme.info)
            }
        }
        .panel()
    }

    // MARK: HTTP

    private var mockCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                SectionTitle(text: "HTTP 配置应答")
                Dot(color: engine.mockRunning ? Theme.good : Theme.textFaint)
            }

            Row(label: "监听", value: "0.0.0.0:\(engine.mockPort)",
                color: engine.mockRunning ? Theme.good : Theme.textDim)
            Row(label: "匹配路径", value: "/feature_configuration")
            Row(label: "下发体积", value: "\(engine.payload.byteCount) B")
            Row(label: "X-Checksum", value: String(engine.payload.checksum.prefix(16)) + "…")

            if let err = engine.mockError {
                Text(err)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.bad)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 9) {
                BigButton(title: engine.mockRunning ? "停止" : "启动",
                          icon: engine.mockRunning ? "stop.fill" : "play.fill",
                          color: engine.mockRunning ? Theme.bad : Theme.accent) {
                    if engine.mockRunning {
                        engine.stopMock()
                    } else {
                        engine.startMock()
                        BackgroundKeeper.shared.start()
                    }
                }
                BigButton(title: "应用当前配置", icon: "checkmark.seal", color: Theme.info) {
                    engine.applyPayload()
                }
            }

            Picker("端口", selection: $engine.mockPort) {
                Text("4567（原版）").tag(UInt16(4567))
                Text("80").tag(UInt16(80))
                Text("443").tag(UInt16(443))
                Text("8080").tag(UInt16(8080))
                Text("8899").tag(UInt16(8899))
            }
            .pickerStyle(.segmented)
            .onChange(of: engine.mockPort) { _ in
                if engine.mockRunning { engine.startMock() }
            }
        }
        .panel()
    }

    // MARK: DNS

    private var dnsCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                SectionTitle(text: "DNS 劫持")
                Dot(color: engine.dnsRunning ? Theme.good : Theme.textFaint)
            }

            Row(label: "监听", value: "udp/\(engine.dnsPort)",
                color: engine.dnsRunning ? Theme.good : Theme.textDim)
            Row(label: "应答地址", value: engine.answerIP, color: Theme.accent)

            VStack(alignment: .leading, spacing: 5) {
                Text("劫持域名")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
                TextField("mothership.vn.teslamotors.com", text: $engine.redirectHosts)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cardAlt))
                TextField(".teslamotors.com", text: $engine.redirectSuffixes)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.cardAlt))
                Text("逗号分隔。第一行精确匹配，第二行按后缀匹配。")
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
            }

            if let err = engine.dnsError {
                Text(err)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 9) {
                BigButton(title: engine.dnsRunning ? "停止" : "启动",
                          icon: engine.dnsRunning ? "stop.fill" : "play.fill",
                          color: engine.dnsRunning ? Theme.bad : Theme.accent) {
                    if engine.dnsRunning {
                        engine.stopDNS()
                    } else {
                        engine.startDNS()
                        BackgroundKeeper.shared.start()
                    }
                }
                BigButton(title: "用当前本机地址", icon: "location.fill",
                          color: Theme.textDim) {
                    if let ip = NetInfo.preferredAnswerIP() { engine.answerIP = ip }
                }
            }

            Picker("端口", selection: $engine.dnsPort) {
                Text("53（正式）").tag(UInt16(53))
                Text("5353（测试）").tag(UInt16(5353))
            }
            .pickerStyle(.segmented)
            .onChange(of: engine.dnsPort) { _ in
                if engine.dnsRunning { engine.startDNS() }
            }
        }
        .panel()
    }

    // MARK: 体检

    private var checkCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(text: "链路体检")
            ForEach(engine.diagnose()) { c in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: c.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(c.ok ? Theme.good : Theme.warn)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text(c.detail)
                            .font(.system(size: 10.5, design: .rounded))
                            .foregroundStyle(Theme.textFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .panel()
    }

    // MARK: 网络

    private var networkCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(text: "网络")
            Row(label: "接口", value: NetInfo.summary(), mono: true)
            Row(label: "热点",
                value: NetInfo.hotspotIP() ?? "未开",
                color: NetInfo.hotspotIP() != nil ? Theme.good : Theme.warn)
            Row(label: "应答 IP", value: engine.answerIP)
            Text("车机会把 \(engine.redirectHosts.split(separator: ",").first.map(String.init) ?? "配置域名") 解析到「应答 IP」的 \(engine.mockPort) 端口。这个 IP 必须是车机能直接连到的本机地址 —— 开个人热点时就是 172.20.10.1。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panel()
    }

    // MARK: 扫描

    private var scanCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(text: "找车机")
                if engine.scanning { ProgressView().scaleEffect(0.6) }
            }
            Text("扫当前网段里开着 443 / 4567 / 80 的设备，确认车机到底连上你没有。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(engine.foundClients) { c in
                HStack(spacing: 8) {
                    Dot(color: Theme.good)
                    Text(c.ip)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text(c.open.map(String.init).joined(separator: " / "))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textFaint)
                }
            }

            BigButton(title: engine.scanning ? "扫描中…" : "扫描",
                      icon: "antenna.radiowaves.left.and.right",
                      color: Theme.info, disabled: engine.scanning) {
                engine.scanForCar()
            }
        }
        .panel()
    }

    private var footnote: some View {
        Text("车机大约 12 小时才查一次功能配置。改完配置没反应，先锁车再解锁、或者把车机的 Wi-Fi 断开重连来催它。")
            .font(.system(size: 10.5, design: .rounded))
            .foregroundStyle(Theme.textFaint)
            .padding(.horizontal, 3)
    }
}
