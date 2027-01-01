import Foundation

/// Finds the normal range printed on a row.
extension LabParser {
    // MARK: Ranges

    /// For reports that print the normal range before the result: "3.9 - 10.2  6.1".
    static func splitLeadingRange(from text: String, commaDecimal: Bool)
        -> (range: ValueRange, before: String, rest: String, isOneSided: Bool)? {
        guard let match = text.prefixMatch(of: #/([^\d<>]*)((?:\d+(?:[.,]\d+)*\s*(?:-|bis|to)|[<>]\s*=?)\s*\d+(?:[.,]\d+)*)/#),
              let range = splitRange(from: String(match.output.2), commaDecimal: commaDecimal).range else { return nil }
        let rest = String(text[match.range.upperBound...])
        // In "12.1 - 13.5 - 17.2" the first dash is a "low" flag, and 12.1 is the result.
        guard rest.prefixMatch(of: #/\s*-/#) == nil,
              // Another number has to follow that is not a limit, nor part of a unit such as 1000/ul.
              let next = rest.firstMatch(of: #/(?:^|\s)\d+(?:[.,]\d+)*(?![\d.,\/^*]|\s*[\^*])/#),
              !rest[..<next.range.lowerBound].contains(where: { "<>".contains($0) }),
              rest[next.range.upperBound...].prefixMatch(of: #/\s*(?:-|bis|to)\s*\d/#) == nil else { return nil }
        return (range, String(match.output.1), rest, "<>".contains(match.output.2.first ?? " "))
    }

    /// The printed range, and the text without it, so its numbers are never taken for part of a unit.
    static func splitRange(from tail: String, commaDecimal: Bool) -> (range: ValueRange?, rest: String) {
        func number(_ text: Substring) -> Double? { Num.parse(String(text), commaDecimal: commaDecimal) }
        func without(_ part: Range<String.Index>) -> String { tail[..<part.lowerBound] + " " + tail[part.upperBound...] }

        // "< 1-2" means up to 2.
        if let match = tail.firstMatch(of: #/<\s*\d+(?:[.,]\d+)*\s*-\s*(\d+(?:[.,]\d+)*)/#), let high = number(match.output.1) {
            return (ValueRange(low: nil, high: high), without(match.range))
        }
        if let match = tail.firstMatch(of: #/(\d+(?:[.,]\d+)*)\s*(?:-|–|—|bis|to)\s*(\d+(?:[.,]\d+)*)/#),
           let low = number(match.output.1), let high = number(match.output.2) {
            return (low < high ? ValueRange(low: low, high: high) : nil, without(match.range))
        }
        if let match = tail.firstMatch(of: #/(?:<|≤|bis|up to|unter|less than)\s*=?\s*(\d+(?:[.,]\d+)*)/#), let high = number(match.output.1) {
            return (ValueRange(low: nil, high: high), without(match.range))
        }
        if let match = tail.firstMatch(of: #/(?:>|≥|uber|more than)\s*=?\s*(\d+(?:[.,]\d+)*)/#), let low = number(match.output.1) {
            return (ValueRange(low: low, high: nil), without(match.range))
        }
        return (nil, tail)
    }

    /// Picks the range that means "normal" for this person if the report prints several.
    static func chooseRange(_ result: inout ParsedResult, row: String, below: [String], sex: Sex?, commaDecimal: Bool) {
        let normal = #/\b(?:normal|sufficien|desirable|optimal|adequate|adults?\b|erwachsene|ausreichend|optimum|non[\s\-]*reactive|negativ)/#
        let other = #/\b(?:deficien|insufficien|pre[\s\-]*diabet|diabet|borderline|high\b(?!\s*perf)|low\b(?!\s*dens)|abnormal|toxi|risk|elevated|mangel|erhoht|newborn|infant|infent|child|cord|near)/#
        /// The printed ranges of a row with the words before and after each.
        func parts(_ text: String) -> [(range: ValueRange, before: String, after: String)] {
            let pattern = #/(?:[<>]\s*=?\s*)?\d+(?:[.,]\d+)*(?:\s*(?:-|bis|to)\s*\d+(?:[.,]\d+)*)?/#
            let found = text.matches(of: pattern).filter { $0.output.contains { "<>-".contains($0) } || $0.output.contains("to") || $0.output.contains("bis") }
            return found.enumerated().compactMap { index, match in
                guard let range = splitRange(from: String(match.output), commaDecimal: commaDecimal).range else { return nil }
                let start = index == 0 ? text.startIndex : found[index - 1].range.upperBound
                let end = index + 1 < found.count ? found[index + 1].range.lowerBound : text.endIndex
                // A unit may stand between the range and its label. The method comes later.
                let words = text[match.range.upperBound..<end].split(separator: " ").filter { !$0.contains("/") && !$0.contains("%") }
                return (range, String(text[start..<match.range.lowerBound]), words.prefix(3).joined(separator: " "))
            }
        }
        func sexes(_ text: String) -> Sex? {
            if text.firstMatch(of: #/(?:\b(?:female|females|women|woman|frauen|weiblich)\b|\b[fw]\s*:)/#) != nil { return .female }
            if text.firstMatch(of: #/(?:\b(?:male|males|men|man|manner|mannlich)\b|\bm\s*:)/#) != nil { return .male }
            return nil
        }
        // Only what follows the result, so its own digits are never part of a range.
        let own = parts(row).filter { part in result.labRange.map { part.range == $0 } ?? false }
        // Printed in another way ("bis 100") or converted to another unit, so there is nothing to choose from.
        if result.labRange != nil, own.isEmpty { return }
        let mine = result.labRange == nil ? [] : own.prefix(1) + parts(row).drop { part in part.range != result.labRange! }.dropFirst()
        let all = mine + below.flatMap(parts)

        let bySex = all.compactMap { part in sexes(part.before).map { (sex: $0, range: part.range) } }
        if let sex, !bySex.isEmpty, mine.isEmpty || sexes(mine[0].before) != nil {
            // The range for men says nothing about a woman, so the app's own one is used then.
            result.labRange = bySex.first { $0.sex == sex }?.range
            return
        }
        if let first = mine.first, first.after.prefixMatch(of: normal) != nil || first.after.firstMatch(of: other) == nil { return }
        // The label can also come first, as in "Negative  < 0.90".
        result.labRange = all.first { part in
            if part.after.prefixMatch(of: normal) != nil { return true }
            let label = part.before.trimmingCharacters(in: .whitespaces)
            return label.split(separator: " ").count <= 3 && label.prefixMatch(of: normal) != nil && label.firstMatch(of: other) == nil
        }?.range
    }
}
