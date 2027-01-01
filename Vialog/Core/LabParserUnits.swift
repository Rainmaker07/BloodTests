import Foundation

/// Reads the many ways units are written.
extension LabParser {
    // MARK: Units

    /// Undoes common misreadings of small print: "mg/d1" for mg/dl, "f1" for fl, "1000/yl" for 1000/µl.
    static func repairUnit(_ word: Substring) -> String {
        if word.wholeMatch(of: #/f[1i|!]/#) != nil { return "fl" }
        if word == "pq" || word == "p9" { return "pg" }
        if ["s/c0", "5/co", "5/c0", "s/c.o.", "s/c.o", "s/cutoff", "s/cut-off"].contains(word) { return "s/co" }
        if word == "o/o" || word == "°/o" { return "%" }
        if word == "9/dl" || word == "9/l" { return "g\(word.dropFirst())" }
        if word.hasPrefix("rng/") || word.hasPrefix("rnmol/") { return repairUnit(Substring("m\(word.dropFirst(2))")) }
        guard let match = word.wholeMatch(of: #/([a-z]+\.?|1000|10[\^*]?\d{1,2})/([dmunpyj]?)[l1i|!]/#) else { return String(word) }
        let amount = String(match.output.1)
        var prefix = String(match.output.2)
        let isCount = amount.first == "1" || ["tsd", "tsd.", "mill", "mill.", "mio", "mio."].contains(amount)
        if prefix == "y" || prefix == "j" || (prefix == "p" && isCount) { prefix = "u" }
        return "\(amount)/\(prefix)l"
    }

    /// Spellings that `canonicalUnit` cannot work out by itself.
    static let otherSpellings: [String: [String]] = [
        "10⁹/L": ["g/l", "giga/l", "gpt/l", "/nl"],
        "10¹²/L": ["t/l", "tera/l", "tpt/l", "/pl"],
        "fL": ["um3", "cubic|micron", "cubic|microns", "femtol"],
        "pg": ["pg/cell", "pg/zelle", "picogram", "picograms"],
        "mm/h": ["mm/1h", "mm/1sth", "mm", "mm1sth"],
        "mosmol/kg": ["mosm/kg", "mosmol/l", "mosm/l", "mosmol/kgh2o"],
        "COI": ["c.o.i.", "c.o.i", "cutoff|index", "cut-off|index"],
        "s": ["sec", "secs", "sek", "seconds", "sekunden"]
    ]

    /// Applied in order to text without spaces. All cubic millimetres become microlitres.
    static let unitRewrites: [(pattern: String, replacement: String)] = [
        ("(?:liter|litre|ltr)", "l"),
        ("/100ml", "/dl"),
        ("/(?:cu\\.?mm|cub\\.?mm|cmm|mm3)", "/ul"),
        ("(?:cells|zellen)/", "/"),
        ("mcg", "ug"), ("(?:mcmol|micromol)", "umol"), ("mciu", "uiu"),
        ("(?<![a-z])([mun]?)g(?:ms|m)?\\.?%", "$1g/dl"),
        ("(?<![a-z])([mun]?)gms?\\.?/", "$1g/"),
        ("(?<![a-z])([kmun]?)(?:iu|ie|i\\.u\\.|i\\.e\\.|u|e)/", "$1u/"),
        ("x10", "10"), ("10e\\+?0?(?=\\d)", "10"),
        ("(?<![a-z0-9])(?:tsd\\.?|tausend|thousands?|thou\\.?|k|103)/ul", "1000/ul"),
        ("(?<![a-z0-9])(?:millionen|millions?|mill\\.?|mio\\.?|m|106)/ul", "mill/ul"),
        ("(?<![a-z])(?:lakhs?|lacs?)/ul", "lakh/ul"),
        ("/(?:hour|hrs?|std)", "/h"), ("/1(?:hour|hrs?|std)", "/1h"), ("1sthr", "1sth")
    ]

    /// "x 10^3 / µL", "Tsd./µl" and "10*3/cumm" all become "1000/ul".
    static func canonicalUnit(_ text: String) -> String {
        // Keeps neighbouring numbers apart: "5,8 1000/ul" must not become "5,81000/ul".
        // Neighbouring words too: "mmol/mol Hb" and "mg/l FEU".
        var unit = fold(text).replacingOccurrences(of: "cu\\.?\\s+mm", with: "cumm", options: .regularExpression)
            .replacingOccurrences(of: "(?<=\\d)\\s+(?=\\d)|(?<=[a-z])\\s+(?=[a-z])", with: "|", options: .regularExpression)
        unit = String(unit.filter { !" ^*×[]()'".contains($0) })
        for rewrite in unitRewrites {
            unit = unit.replacingOccurrences(of: rewrite.pattern, with: rewrite.replacement, options: .regularExpression)
        }
        return unit
    }

    /// Drops "H", "L", "+" and "-" flags so they do not run into the unit.
    static func withoutFlags(_ text: String) -> String {
        let flags: Set<String> = ["h", "l", "n", "+", "-", "++", "--", "+++", "*", "**", "!", "↑", "↓", "high", "low", "normal", "hoch", "niedrig"]
        var kept: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            // After a slash it is part of the unit: "10^9 / L", "mm / h".
            if flags.contains(word) && kept.last?.hasSuffix("/") != true { continue }
            kept.append(word)
        }
        return kept.joined(separator: " ")
    }

    static func findUnit(for marker: Marker, in text: String) -> UnitOption? {
        let characters = Array(canonicalUnit(withoutFlags(text)))
        var best: (option: UnitOption, length: Int)?
        for option in marker.units {
            for spelling in [canonicalUnit(option.symbol)] + (otherSpellings[option.symbol] ?? []) {
                let needle = Array(spelling)
                guard needle.count > (best?.length ?? 0), contains(needle, in: characters) else { continue }
                best = (option, needle.count)
            }
        }
        return best?.option
    }

    /// Handles any metric spelling of a known unit, such as µg/l for ng/ml or g/l for mg/dl.
    /// Returns the unit to use, and what to multiply the printed value by.
    static func findMetricUnit(for marker: Marker, in text: String) -> (UnitOption, Double)? {
        guard let printed = metric(canonicalUnit(withoutFlags(text))) else { return nil }
        let candidates = marker.units.compactMap { option -> (UnitOption, Double)? in
            guard let known = metric(canonicalUnit(option.symbol)), known.kind == printed.kind else { return nil }
            return (option, printed.size / known.size)
        }
        return candidates.first { abs($0.1 - 1) < 1e-9 } ?? candidates.first
    }

    static func metric(_ unit: String) -> (kind: String, size: Double)? {
        guard let match = unit.firstMatch(of: #/(?:^|[^a-z])([kmunpf]?)(g|mol|u|eq)/([dmunp]?)l(?![a-z])/#) else { return nil }
        let sizes: [Substring: Double] = ["": 1, "k": 1e3, "d": 1e-1, "m": 1e-3, "u": 1e-6, "n": 1e-9, "p": 1e-12, "f": 1e-15]
        guard let amount = sizes[match.output.1], let volume = sizes[match.output.3] else { return nil }
        return (String(match.output.2), amount / volume)
    }

    static func contains(_ needle: [Character], in text: [Character]) -> Bool {
        guard !needle.isEmpty, needle.count <= text.count else { return false }
        return (0...(text.count - needle.count)).contains { start in
            let end = start + needle.count
            guard Array(text[start..<end]) == needle else { return false }
            // "1000/ul" must not match inside "11000/ul". A percent sign may follow letters, as in "Vol%".
            let clearBefore = start == 0 || needle == ["%"]
                || !(text[start - 1].isLetter || (needle[0].isNumber && text[start - 1].isNumber))
            // Nor does a percent sign before the method: "%  HPLC".
            let clearAfter = end == text.count || needle == ["%"] || !text[end].isLetter
            return clearBefore && clearAfter
        }
    }
}
