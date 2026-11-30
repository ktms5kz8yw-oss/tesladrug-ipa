import SwiftUI

struct RootView: View {
    @EnvironmentObject private var engine: EngineController
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            EngineView()
                .tabItem { Label("引擎", systemImage: "bolt.horizontal.circle.fill") }
                .tag(0)
            HitsView()
                .tabItem { Label("命中", systemImage: "dot.radiowaves.left.and.right") }
                .tag(1)
            PayloadView()
                .tabItem { Label("配置", systemImage: "slider.horizontal.3") }
                .tag(2)
            RemoteView()
                .tabItem { Label("远端", systemImage: "desktopcomputer") }
                .tag(3)
        }
        .tint(Theme.accent)
        .onAppear {
            // 引擎跑起来就顺手把进程钉在后台，否则一锁屏就断
            if engine.mockRunning || engine.dnsRunning {
                BackgroundKeeper.shared.start()
            }
        }
    }
}

// MARK: - 通用组件

/// 状态灯。
struct Dot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.6), radius: 4)
    }
}

/// 一个指标块。
struct Stat: View {
    let title: String
    let value: String
    var unit: String = ""
    var color: Color = Theme.text
    var hint: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textFaint)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(Theme.textFaint)
                }
            }
            if let hint {
                Text(hint)
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 11).fill(Theme.cardAlt))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

/// 一行 标签 / 值。
struct Row: View {
    let label: String
    let value: String
    var mono = true
    var color: Color = Theme.text

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textDim)
            Spacer(minLength: 10)
            Text(value)
                .font(.system(size: 12, weight: .medium,
                              design: mono ? .monospaced : .rounded))
                .foregroundStyle(color)
                .multilineTextAlignment(.trailing)
                .lineLimit(3)
        }
    }
}

/// 主按钮。
struct BigButton: View {
    let title: String
    var icon: String? = nil
    var color: Color = Theme.accent
    var solid = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 13, weight: .bold))
                }
                Text(title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(solid ? color : color.opacity(0.15))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(color.opacity(0.55), lineWidth: 1)
            )
            .foregroundStyle(solid ? Color.black.opacity(0.85) : color)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

/// 小节标题。
struct SectionTitle: View {
    let text: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(1)
                .foregroundStyle(Theme.textFaint)
                .textCase(.uppercase)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Theme.textFaint)
            }
        }
    }
}

/// 配置项的布尔开关行。
struct FieldRow: View {
    let field: PayloadField
    let onToggle: (Bool) -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Text(field.key)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.text)
                                .multilineTextAlignment(.leading)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.textFaint)
                        }
                    }
                    .buttonStyle(.plain)

                    Text(field.kind == .bool ? (field.bool ? "true" : "false") : "\"\(field.text)\"")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(field.bool ? Theme.good : Theme.textFaint)
                }
                Spacer(minLength: 6)
                if field.kind == .bool {
                    Toggle("", isOn: Binding(get: { field.bool }, set: onToggle))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Theme.accent)
                        .scaleEffect(0.82)
                }
            }
            if expanded, !field.note.isEmpty {
                Text(field.note)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 空态。
struct Hint: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.textFaint)
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textDim)
            Text(text)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(Theme.textFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 20)
    }
}
