import Foundation

/// A result given in words, as infection tests often are.
enum Finding: String, Codable, CaseIterable, Identifiable {
    case nonReactive, borderline, reactive
    var id: String { rawValue }

    var label: String {
        switch self {
        case .nonReactive: return tr("Non-reactive")
        case .borderline: return tr("Borderline")
        case .reactive: return tr("Reactive")
        }
    }

    /// Tests where a reactive result needs attention.
    private static let concerning: Set<String> = ["hcv_ab", "hbsag", "hiv_screen", "syphilis_ab"]
    /// Tests where it can simply mean protection or past contact, so it is never colored as a problem.
    private static let neutral: Set<String> = ["hbs_ab", "hbc_ab", "rubella_igg"]

    static func applies(to markerID: String) -> Bool { concerning.contains(markerID) || neutral.contains(markerID) }

    func status(for markerID: String) -> RangeStatus {
        guard Self.concerning.contains(markerID) else { return .unknown }
        return self == .nonReactive ? .normal : .high
    }

    /// Whole phrases, longest first, so "non reactive" is never read as "reactive".
    private static let phrases = #"(?<![a-z])(?:(non[\s-]*reactive|not\s+reactive|nicht[\s-]*reaktiv|not\s+detected|nicht\s+nachweisbar|nicht\s+nachgewiesen|negative?|absent)|(borderline|grenzwertig|equivocal|indeterminate|gray\s*zone|grey\s*zone)|(reactive|reaktiv|positive?|detected|nachweisbar|nachgewiesen|present))(?![a-z])"#

    /// The first finding in folded, lower case text, and where it starts. The result comes before the reference column.
    static func first(in text: String) -> (finding: Finding, start: String.Index)? {
        guard let found = text.range(of: phrases, options: .regularExpression) else { return nil }
        let word = String(text[found])
        if word.hasPrefix("no") || word.hasPrefix("ni") || word.hasPrefix("ne") || word == "absent" {
            return (.nonReactive, found.lowerBound)
        }
        let unclear = ["borderline", "grenzwertig", "equivocal", "indeterminate", "gray", "grey"].contains { word.hasPrefix($0) }
        return (unclear ? .borderline : .reactive, found.lowerBound)
    }

    /// True for a result row, false for a sentence that explains the test.
    static func isResultRow(_ text: String) -> Bool {
        let ordinary: Set<String> = [
            "serum", "plasma", "blood", "test", "result", "value", "igg", "igm", "total", "gesamt", "antibody", "antibodies", "antikorper", "antigen",
            "ab", "ag", "ak", "screen", "screening", "suchtest", "qualitative", "qualitativ", "elisa", "cmia", "clia", "eclia", "method", "i", "ii", "s", "co", "coi", "index"
        ]
        let bare = text.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: phrases, with: " ", options: .regularExpression)
        return bare.split { !$0.isLetter }.filter { !ordinary.contains(String($0)) }.count <= 2
    }
}
