import SwiftUI

struct HitsView: View {
    @EnvironmentObject private var engine: EngineController
    @State private var filter: HitRecord.Kind? = nil
    @State private var selected: HitRecord?

    private var list: [HitRecord] {
        guard let filter else { return engine.records }
        return engine.records.filter { $0.kind == filter }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar

                if list.isEmpty {
                    Hint(icon: "dot.radiowaves.left.and.right",
                         title: engine.records.isEmpty ? "还没有请求" : "这一类是空的",
                         text: engine.records.isEmpty
                         ? "引擎启动后，车机每次来取配置都会记在这里。车机大约 12 小时才查一次。"
                         : "换一个筛选看看。")
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { rec in
                                Button {
                                    selected = rec
                                } label: {
                                    row(rec)
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(Theme.stroke.opacity(0.5))
                            }
                        }
                    }
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("命中记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        engine.clearRecords()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.bad)
                    }
                    .disabled(engine.records.isEmpty)
                }
            }
            .sheet(item: $selected) { rec in
                HitDetail(record: rec)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var filterBar: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Stat(title: "命中", value: "\(engine.hitCount)", color: Theme.good)
                Stat(title: "擦边", value: "\(engine.nearCount)", color: Theme.warn)
                Stat(title: "DNS", value: "\(engine.dnsCount)", color: Theme.info)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("全部", nil)
                    chip("命中", .hit)
                    chip("DNS", .dns)
                    chip("擦边", .nearMiss)
                }
            }
        }
        .padding(15)
        .background(Theme.bg)
    }

    private func chip(_ title: String, _ kind: HitRecord.Kind?) -> some View {
        let on = filter == kind
        return Button {
            filter = kind
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: on ? .semibold : .regular, design: .rounded))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(on ? Theme.accent.opacity(0.2) : Theme.cardAlt))
                .overlay(Capsule().strokeBorder(on ? Theme.accent.opacity(0.6) : Theme.stroke, lineWidth: 1))
                .foregroundStyle(on ? Theme.accent : Theme.textDim)
        }
        .buttonStyle(.plain)
    }

    private func row(_ rec: HitRecord) -> some View {
        HStack(alignment: .top, spacing: 9) {
            badge(rec.kind)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rec.method)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.textDim)
                    Text(rec.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(rec.client)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textFaint)
                    Text(rec.note)
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(rec.ts.formatted(date: .omitted, time: .standard))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(Theme.textFaint)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func badge(_ kind: HitRecord.Kind) -> some View {
        Text(kind.label)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color(kind).opacity(0.16)))
            .foregroundStyle(color(kind))
    }

    private func color(_ kind: HitRecord.Kind) -> Color {
        switch kind {
        case .hit: return Theme.good
        case .nearMiss: return Theme.warn
        case .observe: return Theme.info
        case .dns: return Theme.info
        }
    }
}

struct HitDetail: View {
    let record: HitRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    Row(label: "类型", value: record.kind.label, mono: false)
                    Row(label: "时间", value: record.ts.formatted(date: .abbreviated, time: .standard))
                    Row(label: "客户端", value: record.client)
                    Row(label: "方法", value: record.method)
                    Row(label: "Host", value: record.host.isEmpty ? "—" : record.host)
                    Row(label: "路径", value: record.path)
                    Row(label: "字节", value: "\(record.bytes)")
                    Row(label: "校验和", value: record.checksum.isEmpty ? "—" : record.checksum)
                    Row(label: "备注", value: record.note, mono: false)
                }
                .panel()
                .padding(15)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("请求详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
