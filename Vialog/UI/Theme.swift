import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light)) })
    }

    static let brand = Color(light: 0xC91D3F, dark: 0xFF8D7C)
    static let inRange = Color(light: 0x0A6B35, dark: 0x6FE79A)
    static let surface = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.1) : UIColor(white: 1, alpha: 0.82) })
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
        case .urine: return Color(hex: 0xC8960C)
        case .custom: return Color(hex: 0x808080)
        }
    }
}

/// Coral by day, burgundy by night. Gives the glass something to refract.
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        LinearGradient(
            colors: (dark ? [0x6D0F22, 0x3A0713, 0x22040B] : [0xFF9C8C, 0xFFCFC2, 0xFBEEEE, 0xF6EEF2]).map(Color.init(hex:)),
            startPoint: .top, endPoint: .bottom
        )
        // A soft gradient looks like a blurred circle, but costs almost nothing to draw.
        // As an overlay it cannot make the screen wider than the phone.
        .overlay {
            RadialGradient(colors: [Color(hex: dark ? 0xE0294A : 0xE5304C).opacity(dark ? 0.4 : 0.45), .clear], center: .center, startRadius: 40, endRadius: 230)
                .frame(width: 460, height: 460)
                .offset(x: dark ? -150 : 160, y: dark ? -180 : -360)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Text stands on a calm surface. Glass is left to bars and buttons, as in Apple's own apps.
    func card(tint: Color? = nil, radius: CGFloat = 26) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.surface)
                if let tint { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(tint.opacity(0.2)) }
            }
    }

    func formBackground() -> some View {
        scrollContentBackground(.hidden).background(AppBackground())
    }
}

extension RangeZone {
    var barColor: Color {
        switch self {
        case .middle: return Color(light: 0x2DB765, dark: 0x4FD67F)
        case .nearLow, .nearHigh: return Color(light: 0xF2B80C, dark: 0xFFD54A)
        case .low, .high: return Color(light: 0xE4502B, dark: 0xFF7552)
        }
    }

    var textColor: Color {
        switch self {
        case .middle: return .inRange
        case .nearLow, .nearHigh: return Color(light: 0x7A5000, dark: 0xFFD54A)
        case .low, .high: return .outside
        }
    }
}

/// Where a value sits compared with its normal range, with the limits printed below.
struct RangeBar: View {
    let scale: RangeScale
    let unit: UnitOption
    let style: BarStyle
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .footnote) private var labelHeight = 16.0

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    switch style {
                    case .sections: sections(width)
                    case .blend: blend(width)
                    }
                    Circle()
                        .fill(.white)
                        .stroke(Color(hex: 0x24090F), lineWidth: 4)
                        .frame(width: 14, height: 14)
                        .offset(x: width * scale.position - 7)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 20)
            GeometryReader { proxy in
                ForEach(scale.limits, id: \.position) { limit in
                    Text(scale.limitText(limit, unit: unit)).font(.footnote).foregroundStyle(.secondary).fixedSize()
                        .position(x: proxy.size.width * limit.position, y: proxy.size.height / 2)
                }
            }
            .frame(height: labelHeight)
        }
    }

    private func sections(_ width: CGFloat) -> some View {
        ForEach(scale.sections, id: \.start) { section in
            let left = section.start == 0 ? 0.0 : 2.0
            let right = section.end == 1 ? 0.0 : 2.0
            Capsule()
                .fill(section.zone.barColor.opacity(section.zone == scale.zone ? 1 : scheme == .dark ? 0.35 : 0.25))
                .frame(width: max(0, width * (section.end - section.start) - left - right), height: 12)
                .offset(x: width * section.start + left)
        }
    }

    private func blend(_ width: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)).frame(width: width, height: 12)
            ForEach(scale.limits, id: \.position) { limit in
                Capsule().fill(.primary).frame(width: 2, height: 20).offset(x: width * limit.position - 1)
            }
        }
    }

    /// Full color in the middle of each section, with a soft change across its edges.
    private var stops: [Gradient.Stop] {
        scale.sections.flatMap { section in
            [Gradient.Stop(color: section.zone.barColor, location: section.start == 0 ? 0 : section.start + 0.055),
             Gradient.Stop(color: section.zone.barColor, location: section.end == 1 ? 1 : section.end - 0.055)]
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
