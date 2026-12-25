import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light)) })
    }

    static let brand = Color(light: 0xC91D3F, dark: 0xFF8D7C)
    static let inRange = Color(light: 0x0C6B64, dark: 0x7FE0DC)
    static let outside = Color(light: 0xA8320A, dark: 0xFFB59F)
}

extension RangeStatus {
    var color: Color {
        switch self {
        case .normal: return .inRange
        case .low, .high: return .outside
        case .unknown: return .secondary
        }
    }
}

extension BodySystem {
    var tint: Color {
        switch self {
        case .blood: return Color(hex: 0xD6264A)
        case .heart: return Color(hex: 0xFF6B4A)
        case .sugar: return Color(hex: 0xE8488A)
        case .liver: return Color(hex: 0x8B5CF0)
        case .kidneys: return Color(hex: 0x1FA8A0)
        case .thyroid: return Color(hex: 0x3B78F0)
        case .vitamins: return Color(hex: 0xF0B020)
        case .salts: return Color(hex: 0x4AA8D8)
        case .hormones: return Color(hex: 0xC060D0)
        case .immune: return Color(hex: 0xF08030)
        case .clotting: return Color(hex: 0xA03050)
        case .screening: return Color(hex: 0x6080A0)
        case .custom: return Color(hex: 0x808080)
        }
    }
}

/// Coral by day, burgundy by night. Gives the glass something to refract.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            LinearGradient(
                colors: (dark ? [0x6D0F22, 0x3A0713, 0x22040B] : [0xFF9C8C, 0xFFCFC2, 0xFBEEEE, 0xF6EEF2]).map(Color.init(hex:)),
                startPoint: .top, endPoint: .bottom
            )
            Circle()
                .fill(Color(hex: dark ? 0xE0294A : 0xE5304C).opacity(dark ? 0.4 : 0.45))
                .frame(width: 320, height: 320)
                .blur(radius: 70)
                .offset(x: dark ? -150 : 160, y: dark ? -180 : -360)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    func card(tint: Color? = nil, radius: CGFloat = 26) -> some View {
        let glass: Glass = tint == nil ? .regular : .regular.tint(tint?.opacity(0.28))
        return padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(glass, in: .rect(cornerRadius: radius))
    }

    func formBackground() -> some View {
        scrollContentBackground(.hidden).background(AppBackground())
    }
}

/// Where a value sits compared with its normal range.
struct RangeBar: View {
    let evaluation: Evaluation

    private var layout: (start: Double, end: Double, position: Double)? {
        guard let range = evaluation.range else { return nil }
        let value = evaluation.value
        func clamp(_ x: Double) -> Double { min(max(x, 0.04), 0.96) }
        switch (range.low, range.high) {
        case let (low?, high?) where high > low:
            return (0.25, 0.75, clamp(0.25 + 0.5 * (value - low) / (high - low)))
        case let (nil, high?) where high > 0:
            return (0, 0.7, clamp(0.7 * value / high))
        case let (low?, nil) where low > 0:
            return (0.3, 1, clamp(value < low ? 0.3 * value / low : 0.3 + 0.7 * (1 - low / value)))
        default:
            return nil
        }
    }

    var body: some View {
        if let layout {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.13))
                    Capsule().fill(Color.inRange).frame(width: width * (layout.end - layout.start)).offset(x: width * layout.start)
                    Circle()
                        .fill(.white)
                        .stroke(evaluation.status.isOutside ? Color(hex: 0xC43D10) : Color(hex: 0x24090F), lineWidth: 4)
                        .frame(width: 12, height: 12)
                        .offset(x: width * layout.position - 6)
                }
                .frame(height: 8)
                .frame(maxHeight: .infinity)
            }
            .frame(height: 16)
            .accessibilityHidden(true)
        }
    }
}

struct EmptyNote: View {
    let title: String
    let symbol: String
    let text: String
    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(text)).card()
    }
}
