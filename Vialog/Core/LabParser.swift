import Foundation

/// One printed row of a report, read left to right.
struct ScannedLine: Hashable {
    var text: String
    var confidence: Float = 1
}

struct ParsedResult: Hashable {
    var markerID: String
    var value: Double
    var unit: String
    var labRange: ValueRange?
    /// Why a person should check this row, if anything looked unsure.
    var warning: String?
}

/// Turns rows such as "Hämoglobin 14,8 g/dl 13,5 - 17,5" into results.
enum LabParser {
    static func parse(_ lines: [ScannedLine], country: LabCountry, markers: [Marker] = Catalog.markers) -> [ParsedResult] {
        let names = nameIndex(markers)
        var seen = Set<String>()
        return lines.compactMap { parseLine($0, country: country, names: names) }.filter { seen.insert($0.markerID).inserted }
    }

    // MARK: Names

    private struct Name {
        let characters: [Character]
        var markers: [Marker]
    }

    private static func nameIndex(_ markers: [Marker]) -> [Name] {
        var index: [String: [Marker]] = [:]
        for marker in markers {
            for name in Set(([marker.name] + marker.aliases).map(searchable)) { index[name, default: []].append(marker) }
        }
        return index.map { Name(characters: Array($0.key), markers: $0.value) }
            .sorted { ($0.characters.count, String($1.characters)) > ($1.characters.count, String($0.characters)) }
    }

    /// Lower case, no accents, plain digits, and "u" for every kind of micro sign.
    static func fold(_ text: String) -> String {
        var folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        folded = folded.replacingOccurrences(of: "\u{00B5}", with: "u").replacingOccurrences(of: "\u{03BC}", with: "u")
        let superscripts: [Character: Character] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9"]
        return String(folded.map { superscripts[$0] ?? $0 })
    }

    private static func searchable(_ text: String) -> String {
        String(fold(text).map { "-–—,:".contains($0) ? " " : $0 })
    }

    private static func find(_ needle: [Character], in text: [Character]) -> Int? {
        guard !needle.isEmpty, needle.count <= text.count else { return nil }
        for start in 0...(text.count - needle.count) {
            let end = start + needle.count
            // Very short names such as "K" or "Fe" only count at the start of the row.
            if needle.count <= 2 && start > 0 { return nil }
            guard text[start] == needle[0], Array(text[start..<end]) == needle else { continue }
            let clearBefore = start == 0 || !(text[start - 1].isLetter || text[start - 1].isNumber)
            let clearAfter = end == text.count || !(text[end].isLetter || text[end].isNumber)
            if clearBefore && clearAfter { return end }
        }
        return nil
    }

    // MARK: Rows

    private static func parseLine(_ line: ScannedLine, country: LabCountry, names: [Name]) -> ParsedResult? {
        let row = fold(line.text).trimmingCharacters(in: .whitespaces)
        let ratioWords = ["ratio", "quotient", "verhaltnis", "ldl/hdl", "/hdl"]
        guard !ratioWords.contains(where: row.contains) else { return nil }

        let characters = Array(row)
        let search = characters.map { "-–—,:".contains($0) ? Character(" ") : $0 }
        var match: (name: Name, end: Int)?
        for name in names {
            if let end = find(name.characters, in: search) { match = (name, end); break }
        }
        guard let match else { return nil }

        var rest = String(characters[match.end...]).split(separator: " ", omittingEmptySubsequences: false)
            .map(repairUnit).joined(separator: " ")
        // Some reports print the unit before the value: "Leukozyten 1000/ul 6,1".
        var leadingUnit = ""
        if let unit = rest.prefixMatch(of: #/\s*((?:1000|10\s*[\^*]?\s*(?:3|6|9|12))\s*/\s*(?:[unp]?l|mm3))(?=\s+\d+(?:[.,]\d+)*(?!\s*[-–—]|[.,\d]))/#) {
            leadingUnit = String(unit.output.1)
            rest = String(rest[unit.range.upperBound...])
        }
        guard let number = rest.firstMatch(of: #/([<>≤≥]?)\s*(\d+(?:[.,]\d+)*)/#) else { return nil }
        let digits = String(number.output.2)
        guard let value = Num.parse(digits, commaDecimal: country.usesDecimalComma) else { return nil }
        let tail = String(rest[number.range.upperBound...])
        leadingUnit += " " + String(rest[..<number.range.lowerBound])

        var warning: String?
        var chosen: (marker: Marker, unit: UnitOption)?
        for marker in match.name.markers {
            if let unit = findUnit(for: marker, in: tail) ?? findUnit(for: marker, in: leadingUnit) { chosen = (marker, unit); break }
        }
        if chosen == nil {
            let marker = match.name.markers[0]
            chosen = (marker, marker.usualUnit(in: country))
            warning = "The unit was not readable"
        }
        guard let chosen else { return nil }

        let range = findRange(in: tail, commaDecimal: country.usesDecimalComma)
        if !number.output.1.isEmpty { warning = "Printed as \(number.output.1)\(digits)" }
        if country.usesDecimalComma && !digits.contains(",") && Num.looksLikeThousands(digits, separator: ".") {
            warning = "\(digits) could mean thousands"
        }
        if isUnlikely(chosen.unit.toBase(value), for: chosen.marker) { warning = "Unusual value" }
        if line.confidence < 0.5 { warning = "Hard to read" }
        return ParsedResult(markerID: chosen.marker.id, value: value, unit: chosen.unit.symbol, labRange: range, warning: warning)
    }

    private static func isUnlikely(_ value: Double, for marker: Marker) -> Bool {
        if value == 0 { return true }
        let highest = marker.rules.compactMap(\.range.high).max()
        let lowest = marker.rules.compactMap(\.range.low).min()
        if let highest, value > highest * 10 { return true }
        if let lowest, value < lowest / 10 { return true }
        return false
    }

    // MARK: Units

    /// Undoes common misreadings of small print: "mg/d1" for mg/dl, "f1" for fl, "1000/yl" for 1000/µl.
    static func repairUnit(_ word: Substring) -> String {
        if word.wholeMatch(of: #/f[1i|!]/#) != nil { return "fl" }
        guard let match = word.wholeMatch(of: #/([a-z]+\.?|1000|10[\^*]?\d{1,2})/([dmunpyj]?)[l1i|!]/#) else { return String(word) }
        let amount = String(match.output.1)
        var prefix = String(match.output.2)
        let isCount = amount.first == "1" || ["tsd", "tsd.", "mill", "mill.", "mio", "mio."].contains(amount)
        if prefix == "y" || prefix == "j" || (prefix == "p" && isCount) { prefix = "u" }
        return "\(amount)/\(prefix)l"
    }

    private static let otherSpellings: [String: [String]] = [
        "10⁹/L": ["10e9/l", "g/l", "giga/l", "gpt/l", "/nl"],
        "1000/µL": ["103/ul", "10e3/ul", "103/mm3", "1000/mm3", "k/ul", "tsd/ul", "tsd./ul", "thou/ul", "thousand/ul", "103/cumm"],
        "10¹²/L": ["10e12/l", "t/l", "tera/l", "tpt/l", "/pl"],
        "Mill/µL": ["106/ul", "10e6/ul", "106/mm3", "m/ul", "mio/ul", "mio./ul", "mill./ul", "million/ul", "mill/cumm", "million/cumm", "mill/mm3"],
        "/µL": ["/cumm", "/mm3", "/cmm", "cells/cumm", "cells/ul"],
        "lakh/µL": ["lakhs/ul", "lakhs/cumm", "lakh/cumm", "lac/cumm", "lacs/cumm"],
        "mIU/L": ["mu/l", "uiu/ml", "uu/ml", "miu/l", "mie/l", "uie/ml", "mciu/ml"],
        "IU/L": ["u/l", "ie/l", "miu/ml", "mu/ml", "mie/ml"],
        "IU/mL": ["u/ml", "ie/ml", "kiu/l", "ku/l"],
        "U/L": ["iu/l", "e/l"],
        "U/mL": ["iu/ml", "e/ml"],
        "µg/L": ["mcg/l"], "µg/dL": ["mcg/dl"], "µg/mL": ["mcg/ml"],
        "mm/h": ["mm/hr", "mm/1h", "mm", "mm/1sthr"],
        "mosmol/kg": ["mosm/kg"],
        "s": ["sec", "sek", "seconds", "sekunden"],
        "L/L": ["l/l"],
        "mL/min": ["ml/min/1.73m2", "ml/min/1,73m2"]
    ]

    /// "x 10^9 / L" and "10⁹/L" both become "109/l".
    static func canonicalUnit(_ text: String) -> String {
        let folded = fold(text)
        return String(folded.filter { !" ^*×[]()".contains($0) }).replacingOccurrences(of: "x10", with: "10")
    }

    private static func findUnit(for marker: Marker, in tail: String) -> UnitOption? {
        // Drops "H", "L", "+" and "-" flags so they do not run into the unit.
        let flags: Set<String> = ["h", "l", "n", "+", "-", "++", "--", "*", "high", "low", "normal"]
        let words = tail.split(separator: " ").map(String.init).filter { !flags.contains($0) }
        let text = Array(canonicalUnit(words.joined(separator: " ")))

        var best: (option: UnitOption, length: Int)?
        for option in marker.units {
            for spelling in [option.symbol] + (otherSpellings[option.symbol] ?? []) {
                let needle = Array(canonicalUnit(spelling))
                guard needle.count > (best?.length ?? 0), contains(needle, in: text) else { continue }
                best = (option, needle.count)
            }
        }
        return best?.option
    }

    private static func contains(_ needle: [Character], in text: [Character]) -> Bool {
        guard !needle.isEmpty, needle.count <= text.count else { return false }
        return (0...(text.count - needle.count)).contains { start in
            let end = start + needle.count
            guard Array(text[start..<end]) == needle else { return false }
            let clearBefore = start == 0 || !text[start - 1].isLetter
            let clearAfter = end == text.count || !text[end].isLetter
            return clearBefore && clearAfter
        }
    }

    // MARK: Ranges

    static func findRange(in tail: String, commaDecimal: Bool) -> ValueRange? {
        func number(_ text: Substring) -> Double? { Num.parse(String(text), commaDecimal: commaDecimal) }
        if let match = tail.firstMatch(of: #/(\d+(?:[.,]\d+)*)\s*(?:-|–|—|bis|to)\s*(\d+(?:[.,]\d+)*)/#),
           let low = number(match.output.1), let high = number(match.output.2) {
            return low < high ? ValueRange(low: low, high: high) : nil
        }
        if let match = tail.firstMatch(of: #/(?:<|≤|bis|up to|unter)\s*=?\s*(\d+(?:[.,]\d+)*)/#), let high = number(match.output.1) {
            return ValueRange(low: nil, high: high)
        }
        if let match = tail.firstMatch(of: #/(?:>|≥|uber)\s*=?\s*(\d+(?:[.,]\d+)*)/#), let low = number(match.output.1) {
            return ValueRange(low: low, high: nil)
        }
        return nil
    }
}
