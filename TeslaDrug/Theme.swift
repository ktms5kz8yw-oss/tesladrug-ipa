import SwiftUI

enum Theme {
    static let bg         = Color(hex: 0x07100C)
    static let card       = Color(hex: 0x0E1A14)
    static let cardAlt    = Color(hex: 0x132219)
    static let stroke     = Color(hex: 0x1E3528)
    static let accent     = Color(hex: 0x22C55E)   // 药水绿
    static let accentDeep = Color(hex: 0x15803D)
    static let good       = Color(hex: 0x4ADE80)
    static let warn       = Color(hex: 0xFBBF24)
    static let bad        = Color(hex: 0xF43F5E)
    static let info       = Color(hex: 0x38BDF8)
    static let text       = Color(hex: 0xEDF7F1)
    static let textDim    = Color(hex: 0x86A596)
    static let textFaint  = Color(hex: 0x4E6B5C)

    static let glow = LinearGradient(colors: [Color(hex: 0x22C55E), Color(hex: 0x0EA5A5)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

extension View {
    func panel(padding: CGFloat = 15, radius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1))
    }
}
