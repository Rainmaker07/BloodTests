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

    /// Urine is described with other words than an infection test.
    func label(for markerID: String) -> String {
        guard markerID.hasPrefix("u_") else { return label }
        switch self {
        case .nonReactive: return tr("Not found")
        case .borderline: return tr("Trace")
        case .reactive: return tr("Found")
        }
    }

    /// Tests where a reactive result needs attention.
    private static let concerning: Set<String> = ["hcv_ab", "hbsag", "hiv_screen", "syphilis_ab", "hbsag_iu",
        "u_protein", "u_glucose", "u_ketones", "u_bilirubin", "u_bile_salts", "u_bile_pigments", "u_urobilinogen", "u_nitrite", "u_blood", "u_leukocyte_esterase", "u_rbc", "u_wbc"]
    /// Tests where it can simply mean protection or past contact, so it is never colored as a problem.
    private static let neutral: Set<String> = ["hbs_ab", "hbc_ab", "rubella_igg", "u_epithelial", "u_casts", "u_crystals", "u_other"]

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

    /// The words and plus signs of a urine test, in folded text.
    static func firstInUrine(_ text: String) -> (finding: Finding, start: String.Index)? {
        let pattern = #"(?<![a-z0-9])(?:(absent|nil|none|neg(?:ativ|ative)?|normal|not\s+(?:detected|seen|found)|nicht\s+nachweisbar|keine?)(?![a-z])|(traces?(?![a-z])|spur(?:en)?(?![a-z])|\+\s*/\s*-|\+-|\(\+\)|occasional(?![a-z]))|((?:present|pos(?:itiv|itive)?|detected|seen|found|few|many|moderate|plenty|vereinzelt|reichlich|massenhaft)(?![a-z])|[1-4]\s*\+|\+{1,4}))"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let place = Range(match.range, in: text) else { return nil }
        let finding: Finding = match.range(at: 1).location != NSNotFound ? .nonReactive : match.range(at: 2).location != NSNotFound ? .borderline : .reactive
        return (finding, place.lowerBound)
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
