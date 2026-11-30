import Foundation
import CryptoKit

/// 一个可编辑的配置字段。车机只认 compact JSON，所以字段顺序必须和模板一致。
struct PayloadField: Identifiable, Codable, Equatable {
    enum Kind: String, Codable { case bool, text }

    var key: String
    var kind: Kind
    var bool: Bool
    var text: String
    /// 属于哪一组，UI 按组折叠。
    var group: String
    /// 这个字段改动会影响什么，直接写在开关下面。
    var note: String

    var id: String { key }

    init(_ key: String, _ value: Bool, group: String, note: String = "") {
        self.key = key; self.kind = .bool; self.bool = value
        self.text = ""; self.group = group; self.note = note
    }

    init(_ key: String, _ value: String, group: String, note: String = "") {
        self.key = key; self.kind = .text; self.bool = false
        self.text = value; self.group = group; self.note = note
    }

    var jsonFragment: String {
        switch kind {
        case .bool: return "\(quoted(key)):\(bool ? "true" : "false")"
        case .text: return "\(quoted(key)):\(quoted(text))"
        }
    }

    private func quoted(_ s: String) -> String {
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
}

/// 下发给车机的完整配置。序列化成 compact JSON（无空格），checksum 是它的 md5。
struct FeaturePayload: Equatable {
    var fields: [PayloadField]
    var template: Template

    enum Template: String, CaseIterable, Identifiable {
        /// 车机侧期望的 9 字段版本，282 字节左右。
        case compact9
        /// 完整 19 字段版本，带遥测开关。
        case full19

        var id: String { rawValue }

        var label: String {
            switch self {
            case .compact9: return "9 字段（原版默认）"
            case .full19:  return "19 字段（含遥测）"
            }
        }

        var detail: String {
            switch self {
            case .compact9:
                return "fsd_mock.py 里的 DEFAULT_PAYLOAD，车机直接读这 9 个键。体积最小，命中率最稳。"
            case .full19:
                return "payload.json 的完整版本，多出日志上传、车内摄像头、座椅调节等开关。字段多了体积变大，个别固件对长度敏感。"
            }
        }

        /// 这个模板压成 compact JSON 后的大致字节数（原版实测）。
        var expectedBytes: Int {
            switch self {
            case .compact9: return 282
            case .full19:  return 602
            }
        }
    }

    // MARK: 序列化

    /// compact JSON：`{"a":true,"b":false}`，顺序按 fields 数组。
    var json: String {
        "{" + fields.map(\.jsonFragment).joined(separator: ",") + "}"
    }

    var body: Data { Data(json.utf8) }

    var checksum: String {
        Insecure.MD5.hash(data: body).map { String(format: "%02x", $0) }.joined()
    }

    var byteCount: Int { body.count }

    /// 交给 JSONSerialization 用的普通字典（推给远端看板时用）。
    var asJSONObject: [String: Any] {
        var out: [String: Any] = [:]
        for f in fields {
            switch f.kind {
            case .bool: out[f.key] = f.bool
            case .text: out[f.key] = f.text
            }
        }
        return out
    }

    var pretty: String {
        "{" + fields.map { f -> String in
            switch f.kind {
            case .bool: return "  \"\(f.key)\": \(f.bool)"
            case .text: return "  \"\(f.key)\": \"\(f.text)\""
            }
        }.joined(separator: ",\n") + "\n}"
    }

    // MARK: 分组

    var groups: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for f in fields where !seen.contains(f.group) {
            seen.insert(f.group)
            out.append(f.group)
        }
        return out
    }

    func fields(in group: String) -> [PayloadField] {
        fields.filter { $0.group == group }
    }

    mutating func setBool(_ key: String, _ value: Bool) {
        guard let i = fields.firstIndex(where: { $0.key == key }) else { return }
        fields[i].bool = value
    }

    mutating func setText(_ key: String, _ value: String) {
        guard let i = fields.firstIndex(where: { $0.key == key }) else { return }
        fields[i].text = value
    }

    // MARK: 模板

    static func make(_ template: Template) -> FeaturePayload {
        switch template {
        case .compact9:
            // 与 app/fsd_mock.py 的 DEFAULT_PAYLOAD 逐字段一致，顺序也一致。
            return FeaturePayload(fields: [
                PayloadField("eu_fsd_allowed_country_codes", "CHN", group: "区域",
                             note: "允许运行 FSD 的国家码。CHN 对应中国区。"),
                PayloadField("eu_fsd_allow_region_override", true, group: "区域",
                             note: "允许覆盖区域限制。"),
                PayloadField("enable_eu_fsd_behavior", true, group: "区域",
                             note: "启用欧标 FSD 行为分支。"),
                PayloadField("full_self_driving", true, group: "权益",
                             note: "FSD 权益总位。车机读它决定要不要把 FSD 画进 UI。"),
                PayloadField("fsd_navigation_supported", true, group: "导航",
                             note: "支持 FSD 导航路径规划。"),
                PayloadField("fsd_stops_maps", true, group: "导航",
                             note: "地图数据里带停止标志 / 红绿灯。"),
                PayloadField("drive_on_nav_maps", true, group: "导航",
                             note: "允许按导航地图行驶。"),
                PayloadField("lane_support_system", true, group: "导航",
                             note: "车道支持系统位。"),
                PayloadField("lab_diagnostic_marker", "cn-region-http-probe", group: "其他",
                             note: "原版留的标记串，用于在车机侧日志里认出这份配置的来源。"),
            ], template: .compact9)

        case .full19:
            // 与 app/payload.json 逐字段一致。
            return FeaturePayload(fields: [
                PayloadField("delivered", true, group: "权益",
                             note: "配置已下发标记。"),
                PayloadField("latched_delivered", true, group: "权益",
                             note: "下发状态锁存，车机重启后仍认为已收到。"),
                PayloadField("full_self_driving", true, group: "权益",
                             note: "FSD 权益总位。"),
                PayloadField("suspend_full_self_driving", false, group: "权益",
                             note: "挂起 FSD。必须是 false，否则等于自己关掉。"),
                PayloadField("enable_fsd_auto_nav", true, group: "导航",
                             note: "启用 FSD 自动导航。"),
                PayloadField("fsd_navigation_supported", true, group: "导航",
                             note: "支持 FSD 导航。"),
                PayloadField("fsd_stops_maps", true, group: "导航",
                             note: "停止标志 / 红绿灯地图数据。"),
                PayloadField("drive_on_nav_maps", true, group: "导航",
                             note: "按导航地图行驶。"),
                PayloadField("enable_seat_adjustment_from_ui", true, group: "其他",
                             note: "允许从 UI 调座椅。与 FSD 无关，原版带的。"),
                PayloadField("disable_cabin_camera", true, group: "隐私",
                             note: "关车内摄像头。FSD 监督模式会用它做驾驶员监测。"),
                PayloadField("disable_eng_voice_recording_uploads", true, group: "隐私",
                             note: "不上传语音录音。"),
                PayloadField("log_upload_without_wifi", false, group: "隐私",
                             note: "无 WiFi 时也上传日志。保持关闭。"),
                PayloadField("enable_failure_log_upload", false, group: "隐私",
                             note: "失败日志上传。"),
                PayloadField("enable_autocomplete_telemetry", false, group: "隐私",
                             note: "输入联想遥测。"),
                PayloadField("wifi_disabled_mode", true, group: "隐私",
                             note: "WiFi 关闭模式。车机断网跑 FSD 时有用。"),
                PayloadField("tcpdump_enabled", false, group: "调试",
                             note: "车机侧抓包。保持关闭。"),
                PayloadField("ethtrace_auto_capture", false, group: "调试",
                             note: "以太网 trace 自动抓取。"),
                PayloadField("ethtrace_auto_upload", false, group: "调试",
                             note: "以太网 trace 自动上传。"),
                PayloadField("audio_log_awe_stats", false, group: "调试",
                             note: "音频统计日志。"),
                PayloadField("audio_log_alsa_device_delay_verbose", false, group: "调试",
                             note: "音频设备延迟详细日志。"),
            ], template: .full19)
        }
    }

    /// 从任意 JSON 对象导入（保持原顺序尽量不保证，按 key 排序）。
    static func fromJSON(_ object: [String: Any]) -> FeaturePayload {
        var fields: [PayloadField] = []
        for key in object.keys.sorted() {
            if let b = object[key] as? Bool {
                fields.append(PayloadField(key, b, group: "导入"))
            } else if let n = object[key] as? NSNumber {
                fields.append(PayloadField(key, n.boolValue, group: "导入"))
            } else if let s = object[key] as? String {
                fields.append(PayloadField(key, s, group: "导入"))
            }
        }
        return FeaturePayload(fields: fields, template: .compact9)
    }
}
