import SwiftUI
import UIKit

struct PayloadView: View {
    @EnvironmentObject private var engine: EngineController
    @EnvironmentObject private var remote: RemoteModel

    @State private var showJSON = false
    @State private var importText = ""
    @State private var showImport = false
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    summaryCard
                    if showJSON { jsonCard }
                    ForEach(engine.payload.groups, id: \.self) { group in
                        groupCard(group)
                    }
                    footer
                }
                .padding(15)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("下发配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            withAnimation { showJSON.toggle() }
                        } label: {
                            Label(showJSON ? "隐藏 JSON" : "查看 JSON", systemImage: "curlybraces")
                        }
                        Button {
                            UIPasteboard.general.string = engine.payload.json
                            flash("已复制 compact JSON")
                        } label: {
                            Label("复制 JSON", systemImage: "doc.on.doc")
                        }
                        Button {
                            importText = engine.payload.pretty
                            showImport = true
                        } label: {
                            Label("粘贴导入", systemImage: "square.and.arrow.down")
                        }
                        Divider()
                        Button {
                            engine.resetToTemplate(.compact9)
                            flash("已重置为 9 字段")
                        } label: {
                            Label("重置为 9 字段", systemImage: "arrow.counterclockwise")
                        }
                        Button {
                            engine.resetToTemplate(.full19)
                            flash("已重置为完整版")
                        } label: {
                            Label("重置为完整版", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
            }
            .sheet(isPresented: $showImport) {
                importSheet
            }
            .overlay(alignment: .top) {
                if let toast {
                    Text(toast)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.black.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Theme.good))
                        .padding(.top, 6)
                        .task(id: toast) {
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation { self.toast = nil }
                        }
                }
            }
        }
    }

    private func flash(_ s: String) {
        withAnimation { toast = s }
    }

    // MARK: 概览

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(engine.payload.byteCount) 字节")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                    Text("md5 \(engine.payload.checksum)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(engine.payload.fields.count) 个字段")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textDim)
                    Text("模板 \(engine.payload.template.label)")
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Theme.textFaint)
                }
            }

            HStack(spacing: 9) {
                BigButton(title: "应用到引擎", icon: "checkmark.seal.fill",
                          color: Theme.accent, solid: true) {
                    engine.applyPayload()
                    flash("已应用，下次请求生效")
                }
                BigButton(title: "推到远端", icon: "arrow.up.to.line",
                          color: Theme.info,
                          disabled: !remote.connected) {
                    remote.pushPayload(engine.payload.asJSONObject)
                    flash("已推送到 \(remote.host)")
                }
            }

            Picker("模板", selection: Binding(
                get: { engine.payload.template },
                set: { engine.resetToTemplate($0) }
            )) {
                ForEach(FeaturePayload.Template.allCases) { t in
                    Text(t.label).tag(t)
                }
            }
            .pickerStyle(.segmented)

            Text(engine.payload.template.detail)
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panel()
    }

    private var jsonCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Compact JSON", trailing: "\(engine.payload.byteCount) B")
            Text(engine.payload.json)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .panel()
    }

    // MARK: 分组

    private func groupCard(_ group: String) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitle(text: group)
            let items = engine.payload.fields(in: group)
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, field in
                if idx > 0 { Divider().overlay(Theme.stroke.opacity(0.7)) }
                FieldRow(field: field) { v in
                    engine.payload.setBool(field.key, v)
                    engine.applyPayload()
                }
            }
        }
        .panel()
    }

    private var footer: some View {
        Text("改任何一个开关都会立刻打给引擎，下一辆车机请求就用新配置。字段顺序跟模板保持一致 —— 顺序变了 md5 就变，车机按 md5 判断有没有更新。")
            .font(.system(size: 10.5, design: .rounded))
            .foregroundStyle(Theme.textFaint)
            .padding(.horizontal, 3)
    }

    // MARK: 导入

    private var importSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("粘贴一份 JSON 对象，字段会覆盖当前配置。")
                    .font(.system(size: 11.5, design: .rounded))
                    .foregroundStyle(Theme.textDim)
                TextEditor(text: $importText)
                    .font(.system(size: 11, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .background(Theme.cardAlt)
                    .cornerRadius(10)
                    .frame(maxHeight: .infinity)
            }
            .padding(15)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("导入 JSON")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showImport = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        if let err = engine.importJSON(importText) {
                            flash(err)
                        } else {
                            flash("已导入 \(engine.payload.fields.count) 个字段")
                            showImport = false
                        }
                    }
                }
            }
        }
    }
}
