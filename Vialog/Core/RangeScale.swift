import Foundation

/// How the range bar is drawn. Chosen in Settings.
enum BarStyle: String, CaseIterable, Identifiable {
    case sections, blend
    static let settingKey = "barStyle"
    var id: String { rawValue }
    var label: String { self == .sections ? tr("Sections") : tr("Blend") }
}

enum RangeZone: Hashable {
    case low, nearLow, middle, nearHigh, high

    var label: String {
        switch self {
        case .low: return tr("Low")
        case .nearLow: return tr("In range, near the low limit")
        case .middle: return tr("In range")
        case .nearHigh: return tr("In range, near the high limit")
        case .high: return tr("High")
        }
    }
}

/// Divides a range bar into sections and places a value on it. Positions run from 0 to 1.
struct RangeScale {
    struct Section: Equatable {
        let zone: RangeZone
        let start: Double
        let end: Double
    }
    struct Limit: Equatable {
        let position: Double
        let value: Double
    }

    /// How much of the normal range, at each end, counts as near a limit. A display choice, not a medical rule.
    static let nearShare = 0.12

    let sections: [Section]
    let limits: [Limit]
    let zone: RangeZone
    let position: Double

    init?(_ evaluation: Evaluation) {
        guard let range = evaluation.range, evaluation.status != .unknown else { return nil }
        let value = evaluation.value
        // The value at the start of the first section, then at the end of each one.
        let edges: [Double], sections: [Section], limits: [Limit]
        switch (range.low, range.high) {
        // In "0 to 5" nothing can be too low, so it is drawn like "< 5".
        case let (low?, high?) where high > low && low != 0:
            let width = high - low, near = width * Self.nearShare
            sections = [Section(zone: .low, start: 0, end: 0.18), Section(zone: .nearLow, start: 0.18, end: 0.35),
                        Section(zone: .middle, start: 0.35, end: 0.65), Section(zone: .nearHigh, start: 0.65, end: 0.82),
                        Section(zone: .high, start: 0.82, end: 1)]
            edges = [low - width / 2, low, low + near, high - near, high, high + width / 2]
            limits = [Limit(position: 0.18, value: low), Limit(position: 0.82, value: high)]
        case let (low, high?) where high > 0 && (low ?? 0) == 0:
            sections = [Section(zone: .middle, start: 0, end: 0.6), Section(zone: .nearHigh, start: 0.6, end: 0.78),
                        Section(zone: .high, start: 0.78, end: 1)]
            edges = [0, high * (1 - Self.nearShare), high, high * 1.6]
            limits = [Limit(position: 0.78, value: high)]
        case let (low?, nil) where low > 0:
            sections = [Section(zone: .low, start: 0, end: 0.22), Section(zone: .nearLow, start: 0.22, end: 0.4),
                        Section(zone: .middle, start: 0.4, end: 1)]
            edges = [low * 0.4, low, low * (1 + Self.nearShare), low * 2]
            limits = [Limit(position: 0.22, value: low)]
        default:
            return nil
        }

        self.sections = sections
        self.limits = limits

        // Follows the result's status, so the bar and the word can never disagree at a limit.
        let index: Int
        switch evaluation.status {
        case .low: index = 0
        case .high: index = sections.count - 1
        default:
            let inside = sections.indices.filter { sections[$0].zone != .low && sections[$0].zone != .high }
            index = inside.first { value <= edges[$0 + 1] } ?? inside[inside.count - 1]
        }
        let section = sections[index]
        zone = section.zone
        // Keeps the dot inside its section, so its place and color always agree.
        let share = min(max((value - edges[index]) / (edges[index + 1] - edges[index]), 0), 1)
        let margin = 0.032
        position = section.start + margin + (section.end - section.start - 2 * margin) * share
    }

    func limitText(_ limit: Limit, unit: UnitOption, locale: Locale = .current) -> String {
        let text = Num.text(unit.fromBase(limit.value), locale: locale)
        guard limits.count == 1 else { return text }
        return (sections[0].zone == .low ? "> " : "< ") + text
    }
}
