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
    var finding: Finding?
    /// False if the report only gave a word, such as "Non Reactive".
    var hasNumber = true
    var bound: Bound?
    /// What was printed if it is not a plain number, such as "0-1" or "Pale yellow".
    var text: String?
}

/// Turns rows such as "Hämoglobin 14,8 g/dl 13,5 - 17,5" into results.
enum LabParser {
    static func parse(_ lines: [ScannedLine], country: LabCountry, sex: Sex? = nil, markers: [Marker] = Catalog.markers) -> [ParsedResult] {
        read(lines, country: country, sex: sex, markers: markers).results
    }

    /// Also returns rows that look like a result but belong to no known marker, so none is lost unnoticed.
    /// The sex picks the right one if a report prints a range for men and one for women.
    /// `trace` hears what each row gave, for the import report.
    static func read(_ lines: [ScannedLine], country: LabCountry, sex: Sex? = nil, markers: [Marker],
                     trace: ((Int, ParsedResult?, Bool) -> Void)? = nil) -> (results: [ParsedResult], unread: [String]) {
        let blood = nameIndex(markers.filter { $0.system != .urine }), urine = nameIndex(markers.filter { $0.system == .urine })
        let rows = lines.map { fold($0.text).trimmingCharacters(in: .whitespaces) }
        let commaDecimal = usesDecimalComma(rows) ?? country.usesDecimalComma
        var results: [ParsedResult] = [], unread: [String] = []
        var isUrine = false
        for (index, line) in lines.enumerated() {
            let row = rows[index]
            if startsUrine(row) { isUrine = true } else if isUrine, endsUrine(row) { isUrine = false }
            let names = isUrine ? urine : blood
            let parsed = isSentence(row) || isExplanation(row) ? nil : isUrine ? parseUrine(line, row: row, commaDecimal: commaDecimal, names: names)
                : parseLine(line, country: country, commaDecimal: commaDecimal, names: names)
            guard var found = parsed else {
                trace?(index, nil, isUrine)
                if looksLikeResult(line.text), !unread.contains(line.text), unread.count < 40 { unread.append(line.text) }
                continue
            }
            if found.hasNumber {
                // Reports often list several ranges, one per row: "0-20 Deficiency", "20-30 Insufficiency", "30-100 Sufficiency".
                let below = rows[(index + 1)...].prefix(8).prefix { bestMatch(in: $0, names: names) == nil }
                chooseRange(&found, row: row, below: Array(below), sex: sex, commaDecimal: commaDecimal)
                // Compared with the test's own limit, so the name of the unit changes nothing.
                if found.warning == unitUnreadable, found.labRange != nil, Finding.applies(to: found.markerID) { found.warning = nil }
            }
            trace?(index, found, isUrine)
            if let index = results.firstIndex(where: { $0.markerID == found.markerID }) {
                results[index] = merge(results[index], found)
            } else {
                results.append(found)
            }
        }
        return (results, unread)
    }

    /// What the report itself uses, whatever country is set. Nil if it is not clear.
    private static func usesDecimalComma(_ rows: [String]) -> Bool? {
        var points = 0, commas = 0
        for row in rows {
            for match in row.matches(of: #/(?:^|\s)\d{1,4}([.,])\d{1,2}(?=\s|$)/#) { if match.output.1 == "." { points += 1 } else { commas += 1 } }
        }
        if points >= 3, commas == 0 { return false }
        if commas >= 3, points == 0 { return true }
        return nil
    }

    /// An explanation of a test, not a result. Labs print pages of them, full of names and numbers.
    private static func isSentence(_ row: String) -> Bool {
        let ordinary: Set<Substring> = [
            "the", "is", "are", "was", "were", "be", "been", "may", "should", "can", "patients", "patient", "levels", "that", "which", "when", "this", "these",
            "who", "used", "recommended", "however", "their", "they", "it", "has", "have", "using", "seen", "people",
            "ist", "sind", "wird", "werden", "kann", "konnen", "sollte", "sollten", "eine", "einer", "einem", "der", "die", "das", "oder", "patienten"
        ]
        let words = row.split { !$0.isLetter }
        if words.count >= 8, row.hasSuffix("."), !row.contains("  ") { return true }
        return words.filter(ordinary.contains).count >= 2
    }

    /// Rows of risk tables and the lab's own phone number, which would otherwise pass for eGFR or a urine pH.
    private static func isExplanation(_ row: String) -> Bool {
        row.prefixMatch(of: #/(?:ckd|category|decreased|increased)\b/#) != nil
            || row.firstMatch(of: #/^ph\.?\s*(?:no\.?)?\s*:\s*\+?[\d\s,\-\/]{7,}$/#) != nil
    }

    /// A name, then a number, then a unit or a range.
    static func looksLikeResult(_ text: String) -> Bool {
        let row = fold(text).trimmingCharacters(in: .whitespaces)
        guard !["tel", "fax", "str.", "seite", "page", "geb.", "datum", "date", "uhr"].contains(where: row.contains), !isSentence(row) else { return false }
        // The person's details, and tables that explain risk groups.
        if row.firstMatch(of: #/\b(?:age|gender|collected|received|reported|registered)\b/#) != nil { return false }
        if row.prefixMatch(of: #/(?:low|moderate|high|very|extreme|normal|mild|severe|premature|child|adult|newborn|markers of|presence|dm\s+with|decreased|increased|family|borderline|negative?|positive?|equivocal|grenzwertig|reactive|non[\s\-]*reactive|\d+[.)])\b/#) != nil { return false }
        return row.contains(#/[a-z]{3}.*\s[<>]?\s*\d+([.,]\d+)?\s.*(%|[a-z0-9\^]+\/[a-z0-9]+|\d\s*-\s*\d|[<>]\s*\d)/#)
    }

    /// Reads a row again after a person said which marker it is.
    static func parse(_ text: String, as marker: Marker, country: LabCountry) -> ParsedResult? {
        if marker.system == .urine {
            let line = ScannedLine(text: "\(marker.name)  \(text.components(separatedBy: "  ").dropFirst().joined(separator: "  "))")
            return parseUrine(line, row: fold(line.text), commaDecimal: country.usesDecimalComma, names: nameIndex([marker]))
        }
        guard let start = text.firstRange(of: #/\s[<>]?\s*\d/#)?.lowerBound else { return nil }
        return parse([ScannedLine(text: "\(marker.name)  \(text[start...].trimmingCharacters(in: .whitespaces))")], country: country, markers: [marker]).first
    }

    /// Infection tests often take two rows: "HCV, IgG  Non Reactive" and "HCV, IgG Test Value  0.0625".
    private static func merge(_ first: ParsedResult, _ second: ParsedResult) -> ParsedResult {
        // A clean row beats one that was hard to make sense of.
        if first.hasNumber, second.hasNumber, first.warning != nil, second.warning == nil, second.labRange != nil { return second }
        guard first.hasNumber != second.hasNumber else { return first }
        var result = first.hasNumber ? first : second
        let words = first.hasNumber ? second : first
        guard result.finding == nil, let finding = words.finding else { return result }
        result.finding = finding
        checkAgreement(&result)
        return result
    }

    private static func checkAgreement(_ result: inout ParsedResult) {
        guard let finding = result.finding, result.hasNumber, let marker = Catalog.byID[result.markerID],
              let range = result.labRange ?? marker.rules.first?.range else { return }
        let expected = finding.status(for: result.markerID), number = range.status(of: result.value)
        if finding != .borderline, expected != .unknown, number != .unknown, expected != number {
            result.warning = tr("The word and the number disagree")
        }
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

    /// Cyrillic and Greek letters that look Latin. Text recognition can return "APTT" in Cyrillic.
    private static let lookalikes: [Character: Character] = [
        "\u{0410}": "A", "\u{0412}": "B", "\u{0415}": "E", "\u{041A}": "K", "\u{041C}": "M", "\u{041D}": "H", "\u{041E}": "O", "\u{0420}":
        "P", "\u{0421}": "C", "\u{0422}": "T", "\u{0423}": "Y", "\u{0425}": "X", "\u{0406}": "I", "\u{0405}": "S", "\u{0408}": "J",
        "\u{0430}": "a", "\u{0432}": "b", "\u{0435}": "e", "\u{043A}": "k", "\u{043C}": "m", "\u{043D}": "h", "\u{043E}": "o", "\u{0440}":
        "p", "\u{0441}": "c", "\u{0442}": "t", "\u{0443}": "y", "\u{0445}": "x", "\u{0456}": "i", "\u{0455}": "s", "\u{0458}": "j",
        "\u{0391}": "A", "\u{0392}": "B", "\u{0395}": "E", "\u{0396}": "Z", "\u{0397}": "H", "\u{0399}": "I", "\u{039A}": "K", "\u{039C}":
        "M", "\u{039D}": "N", "\u{039F}": "O", "\u{03A1}": "P", "\u{03A4}": "T", "\u{03A5}": "Y", "\u{03A7}": "X", "\u{03BF}": "o"
    ]

    /// Lower case, no accents, plain digits, and "u" for every kind of micro sign.
    static func fold(_ text: String) -> String {
        var folded = String(text.map { lookalikes[$0] ?? $0 }).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
        folded = folded.replacingOccurrences(of: "\u{00B5}", with: "u").replacingOccurrences(of: "\u{03BC}", with: "u")
        // Some labs print "10~9/L" for 10⁹/L. Must come before "~" is taken for a dash.
        folded = folded.replacingOccurrences(of: #"(?<![\d.,])10\s?[~˄ˆ](?=\s?(?:3|6|9|12)\s?/)"#, with: "10^", options: .regularExpression)
        // Including the ways small "<", ">" and dashes come back from a scan.
        let replacements: [Character: Character] = [
            "‹": "<", "«": "<", "〈": "<", "＜": "<", "≤": "<", "›": ">", "»": ">", "〉": ">", "＞": ">", "≥": ">",
            "−": "-", "‐": "-", "‑": "-", "–": "-", "—": "-", "~": "-",
            "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9"]
        return String(folded.map { replacements[$0] ?? $0 })
    }

    private static func searchable(_ text: String) -> String {
        // Brackets count as gaps, so "Bilirubin (direkt)" and "Bilirubin direkt" are the same name.
        String(fold(text).map { "-–—,:()".contains($0) ? " " : $0 }).split(separator: " ").joined(separator: " ")
    }

    /// Where the name starts and ends, or nil. One space in the name matches any gap in the row.
    private static func find(_ needle: [Character], in text: [Character], skipping inBrackets: [Bool]? = nil) -> Range<Int>? {
        guard !needle.isEmpty else { return nil }
        // Very short names such as "K" or "Fe" only count at the start of the row.
        let starts = needle.count <= 2 ? 0..<min(1, text.count) : 0..<text.count
        for start in starts where text[start] == needle[0] && inBrackets?[start] != true {
            guard start == 0 || !(text[start - 1].isLetter || text[start - 1].isNumber) else { continue }
            var position = start
            var matched = true
            for character in needle {
                guard position < text.count, text[position] == character else { matched = false; break }
                position += 1
                if character == " " { while position < text.count, text[position] == " " { position += 1 } }
            }
            if matched && (position == text.count || !(text[position].isLetter || text[position].isNumber)) { return start..<position }
        }
        return nil
    }

    // MARK: Rows

    /// Rows that contain a known name but measure something else.
    private static let otherThings = [
        "quotient", "verhaltnis", "ldl/hdl", "/hdl", "albumin/", "a/g", "/kreatinin", "/creatinin",
        "urin", "im harn", "i. harn", "stuhl", "stool", "liquor", "nucleated", "normoblast", "erythroblast",
        "transferrin-rez", "transferrin rez", "transferrinrez", "transferrin receptor"
    ]

    /// Markers that are a ratio of two others, whose names would else be taken for one of the two.
    private static let ratios: Set<String> = ["inr", "p_lcr", "tc_hdl", "ldl_hdl", "bun_creatinine", "ag_ratio"]
    /// Names that mean something else in many rows, so they only count with a fitting unit.
    private static let vagueNames: Set<String> = ["protein", "pc"]

    /// The longest known name in a row, and which of its characters are inside brackets.
    private static func bestMatch(in row: String, names: [Name]) -> (name: Name, end: Int, inBrackets: [Bool])? {
        let characters = Array(row)
        let search = characters.map { "-–—,:()".contains($0) ? Character(" ") : $0 }
        var depth = 0
        let inBrackets = characters.map { character -> Bool in
            if character == "(" { depth += 1 }
            if character == ")" { depth = max(0, depth - 1) }
            return depth > 0
        }
        // "MCV (Hk/Ery-Zahl)" is MCV: names inside brackets only count if there is no other.
        for skipped in [inBrackets, nil] {
            let found = names.compactMap { name in find(name.characters, in: search, skipping: skipped).map { (name: name, place: $0) } }
            guard let first = found.min(by: { $0.place.lowerBound < $1.place.lowerBound }) else { continue }
            // Behind the result come the range and the method, as in "Urea  30  mg/dL  15-40  UV-GLDH".
            var limit = first.place.upperBound
            while limit < search.count, !(search[limit].isNumber && !search[limit - 1].isLetter && !search[limit - 1].isNumber) { limit += 1 }
            // They are sorted by length already.
            if let best = found.first(where: { $0.place.lowerBound < limit }) { return (best.name, best.place.upperBound, inBrackets) }
        }
        return nil
    }

    private static func parseLine(_ line: ScannedLine, country: LabCountry, commaDecimal: Bool, names: [Name]) -> ParsedResult? {
        let row = fold(line.text).trimmingCharacters(in: .whitespaces)
        let characters = Array(row)
        let search = characters.map { "-–—,:()".contains($0) ? Character(" ") : $0 }
        guard let match = bestMatch(in: row, names: names) else { return nil }
        let inBrackets = match.inBrackets
        if !ratios.contains(match.name.markers[0].id), otherThings.contains(where: row.contains) { return nil }
        // Proteins of the clotting system.
        if row.firstMatch(of: #/\bprotein\s+[cs]\b/#) != nil { return nil }
        // "HCV, IgG" and "Rubella IgG" are antibodies against one germ, not total IgG.
        if ["igg", "iga", "igm", "ige"].contains(match.name.markers[0].id) {
            let words = String(search[..<match.end]).split(separator: " ").filter { $0.contains(where: \.isLetter) }
            let before = words.dropLast(String(match.name.characters).split(separator: " ").count)
            guard before.allSatisfy({ ["total", "serum", "s", "gesamt", "quantitative", "immunoglobulin", "immunoglobulins", "immunglobulin", "immunglobuline"].contains($0) }) else { return nil }
        }
        // Whole word only, as "Filtrationsrate" and "Konzentration" contain it too. INR is itself a ratio.
        if !ratios.contains(match.name.markers[0].id), row.firstMatch(of: #/\bratio\b/#) != nil { return nil }

        var rest = String(characters[match.end...]).split(separator: " ", omittingEmptySubsequences: false)
            .map(repairUnit).joined(separator: " ")
        if Finding.applies(to: match.name.markers[0].id) {
            // Other tests for the same germ, which measure the virus itself.
            if row.firstMatch(of: #/\b(?:rna|dna|pcr|copies|viral load|viruslast|western blot|genotype|genotyp)\b/#) != nil { return nil }
            // In "HIV 1 & 2 Ag/Ab" the digits are part of the name.
            if match.name.markers[0].id == "hiv_screen", let types = rest.prefixMatch(
                of: #/(?:[\s,\-\/&+]|and|und|antigen|antibodies|antibody|antikorper|ag|ab|p24|i{1,3}(?![a-z])|o(?![a-z])|[12](?![\d.,]))+/#) {
                rest = " " + String(rest[types.range.upperBound...])
            }
        }
        var leadingUnit = ""
        // The name can end inside brackets, as in "Bilirubin (direkt)".
        if inBrackets[match.end - 1], let bracket = rest.firstIndex(of: ")") {
            leadingUnit = String(rest[..<bracket])
            rest = String(rest[rest.index(after: bracket)...])
        }
        // "(CKD-EPI 2021)" and "3. Generation" hold numbers that are not the result.
        while let group = rest.prefixMatch(of: #/[^\d()]*\(([^()]*)\)/#), rest[group.range.upperBound...].contains(where: \.isNumber) {
            leadingUnit += " " + String(group.output.1)
            rest = String(rest[group.range.upperBound...])
        }
        if let generation = rest.prefixMatch(of: #/\D*\d\.?\s*gen[a-z]*\.?/#) { rest = String(rest[generation.range.upperBound...]) }
        let rangeFirst = splitLeadingRange(from: rest, commaDecimal: commaDecimal)
        if let rangeFirst {
            leadingUnit += " " + rangeFirst.before
            rest = rangeFirst.rest
        }
        // Some reports print the unit before the value: "Leukozyten 1000/ul 6,1".
        if let unit = rest.prefixMatch(of: #/\s*((?:1000|10\s*[\^*]?\s*(?:3|6|9|12))\s*/\s*(?:[unp]?l|mm3))(?=\s+\d+(?:[.,]\d+)*(?!\s*[-–—]|[.,\d]))/#) {
            leadingUnit += " " + String(unit.output.1)
            rest = String(rest[unit.range.upperBound...])
        }
        // A digit behind a letter belongs to a name, as in "HbA1c".
        let found = rest.matches(of: #/([<>≤≥]?)\s*(\d+(?:[.,]\d+)*)/#).first { number in
            let start = number.output.2.startIndex
            return start == rest.startIndex || !rest[rest.index(before: start)].isLetter
        }
        var wording = Finding.applies(to: match.name.markers[0].id) ? Finding.first(in: rest) : nil
        // In "0.02  IU/mL  < 1.0 Non Reactive" the word explains the limit, not the result.
        if let start = wording?.start, let found, found.range.upperBound <= start, rest[found.range.upperBound..<start].contains(where: \.isNumber) { wording = nil }
        // "Non Reactive" alone, or "Non Reactive  < 0.90", where the number is only the limit.
        if let wording, found == nil || (wording.start < found!.range.lowerBound && !found!.output.1.isEmpty) {
            guard Finding.isResultRow(rest) else { return nil }
            // Always asks, as the word could come from the reference column.
            let marker = match.name.markers[0]
            return ParsedResult(markerID: marker.id, value: 0, unit: marker.usualUnit(in: country).symbol,
                                warning: tr("Only a word was found"), finding: wording.finding, hasNumber: false)
        }
        guard let number = found else { return nil }
        let digits = String(number.output.2)
        guard let value = Num.parse(digits, commaDecimal: commaDecimal) else { return nil }
        let tail = String(rest[number.range.upperBound...])
        leadingUnit += " " + String(rest[..<number.range.lowerBound])

        let (rangeAfter, unitText) = splitRange(from: tail, commaDecimal: commaDecimal)
        let printedRange = rangeFirst?.range ?? rangeAfter

        var warning: String?
        var range = printedRange
        var amount = value
        var chosen: (marker: Marker, unit: UnitOption)?
        search: for text in [unitText, leadingUnit] {
            for marker in match.name.markers {
                if let unit = findUnit(for: marker, in: text) { chosen = (marker, unit); break search }
            }
            for marker in match.name.markers {
                if let (unit, scale) = findMetricUnit(for: marker, in: text) {
                    chosen = (marker, unit)
                    if abs(scale - 1) > 1e-9 {
                        amount = value * scale
                        range = printedRange?.map { $0 * scale }
                        warning = tr("Converted to \(unit.symbol) from \(String(digits)) as printed")
                    }
                    break search
                }
            }
        }
        if chosen == nil {
            if vagueNames.contains(String(match.name.characters)) { return nil }
            // A sentence about the test, such as "HIV may take up to 6 weeks to show".
            if Finding.applies(to: match.name.markers[0].id) && !Finding.isResultRow(rest) { return nil }
            // Without a unit, prefers one that gives a believable value, and always asks.
            let marker = match.name.markers[0]
            let usual = marker.usualUnit(in: country)
            let unit = ([usual] + marker.units).first { !isUnlikely($0.toBase(value), for: marker) } ?? usual
            chosen = (marker, unit)
            // INR has no unit, and eGFR often has it in a note below.
            if !["ratio", "index"].contains(unit.symbol) && marker.id != "egfr" { warning = unitUnreadable }
        }
        guard let chosen else { return nil }

        // A lone number at the end is probably a limit whose "<" or "-" was lost.
        if warning == nil, range == nil, unitText.firstMatch(of: #/(?:^|\s)\d+(?:[.,]\d+)*\s*$/#) != nil {
            warning = tr("The normal range was not readable")
        }
        if rangeFirst?.isOneSided == true { warning = tr("Check which number is the result") }
        if !number.output.1.isEmpty { warning = tr("Printed as \(String(number.output.1))\(String(digits))") }
        if commaDecimal && !digits.contains(",") && Num.looksLikeThousands(digits, separator: ".") {
            warning = tr("\(String(digits)) could mean thousands")
        }
        if let found = problem(chosen.unit.toBase(amount), for: chosen.marker) { warning = found }
        if line.confidence < 0.5 { warning = tr("Hard to read") }
        var result = ParsedResult(markerID: chosen.marker.id, value: amount, unit: chosen.unit.symbol, labRange: range, warning: warning, finding: wording?.finding)
        result.bound = Bound(rawValue: String(number.output.1))
        checkAgreement(&result)
        return result
    }

    static let unusualValue = tr("Unusual value")
    private static let unitUnreadable = tr("The unit was not readable")
    static let lostDecimal = tr("Check the decimal point")

    /// Why a value should be checked, if anything looks wrong. In the marker's base unit.
    static func problem(_ value: Double, for marker: Marker) -> String? {
        if isUnlikely(value, for: marker) { return unusualValue }
        // "14,8" read as "148". Only for markers whose normal values lie close together, where it is certain enough.
        guard let highest = marker.rules.compactMap(\.range.high).max(), let lowest = marker.rules.compactMap(\.range.low).min(),
              lowest > 0, highest / lowest < 3 else { return nil }
        let plausible = lowest / 1.5...highest * 1.5
        if value > highest * 3, plausible.contains(value / 10) { return lostDecimal }
        if value < lowest / 3, plausible.contains(value * 10) { return lostDecimal }
        return nil
    }

    /// Far outside any normal range, which often means a wrong marker, unit or digit.
    static func isUnlikely(_ value: Double, for marker: Marker) -> Bool {
        let highest = marker.rules.compactMap(\.range.high).max()
        let lowest = marker.rules.compactMap(\.range.low).min()
        // No basophils at all is normal, no potassium is not.
        if value == 0 { return lowest != nil || highest == nil }
        if let highest, value > highest * 10 { return true }
        if let lowest, value < lowest / 10 { return true }
        return false
    }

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
    private static let otherSpellings: [String: [String]] = [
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
    private static let unitRewrites: [(pattern: String, replacement: String)] = [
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
    private static func withoutFlags(_ text: String) -> String {
        let flags: Set<String> = ["h", "l", "n", "+", "-", "++", "--", "+++", "*", "**", "!", "↑", "↓", "high", "low", "normal", "hoch", "niedrig"]
        var kept: [String] = []
        for word in text.split(separator: " ").map(String.init) {
            // After a slash it is part of the unit: "10^9 / L", "mm / h".
            if flags.contains(word) && kept.last?.hasSuffix("/") != true { continue }
            kept.append(word)
        }
        return kept.joined(separator: " ")
    }

    private static func findUnit(for marker: Marker, in text: String) -> UnitOption? {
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
    private static func findMetricUnit(for marker: Marker, in text: String) -> (UnitOption, Double)? {
        guard let printed = metric(canonicalUnit(withoutFlags(text))) else { return nil }
        let candidates = marker.units.compactMap { option -> (UnitOption, Double)? in
            guard let known = metric(canonicalUnit(option.symbol)), known.kind == printed.kind else { return nil }
            return (option, printed.size / known.size)
        }
        return candidates.first { abs($0.1 - 1) < 1e-9 } ?? candidates.first
    }

    private static func metric(_ unit: String) -> (kind: String, size: Double)? {
        guard let match = unit.firstMatch(of: #/(?:^|[^a-z])([kmunpf]?)(g|mol|u|eq)/([dmunp]?)l(?![a-z])/#) else { return nil }
        let sizes: [Substring: Double] = ["": 1, "k": 1e3, "d": 1e-1, "m": 1e-3, "u": 1e-6, "n": 1e-9, "p": 1e-12, "f": 1e-15]
        guard let amount = sizes[match.output.1], let volume = sizes[match.output.3] else { return nil }
        return (String(match.output.2), amount / volume)
    }

    private static func contains(_ needle: [Character], in text: [Character]) -> Bool {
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

    // MARK: Ranges

    /// For reports that print the normal range before the result: "3.9 - 10.2  6.1".
    private static func splitLeadingRange(from text: String, commaDecimal: Bool)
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
    private static func chooseRange(_ result: inout ParsedResult, row: String, below: [String], sex: Sex?, commaDecimal: Bool) {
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

    // MARK: Urine

    /// Urine shares many names with blood, such as protein and bilirubin, so its rows are only read below such a heading.
    private static func startsUrine(_ row: String) -> Bool {
        row.split(separator: " ").count <= 14 && !isSentence(row) && row.firstMatch(
            of: #/\b(?:urine\s+(?:examination|routine|analysis|r\/?e\b|microscopy|complete|report)|(?:complete|routine)\s+urine|urinalysis|urin[\s\-]?(?:status|sediment|stix|teststreifen|streifentest|analyse)|harn(?:status|sediment|teststreifen|analyse))/#) != nil
    }

    private static func endsUrine(_ row: String) -> Bool {
        row.firstMatch(of: #/department\s+of\s+(?!clinical\s+path)|\b(?:serum|plasma|edta|whole\s+blood|haematology|hematology|hamatologie|biochemistry|klinische\s+chemie|blutbild|blood\s+count|end\s+of\s+report)\b/#) != nil
    }

    private static func parseUrine(_ line: ScannedLine, row: String, commaDecimal: Bool, names: [Name]) -> ParsedResult? {
        guard let match = bestMatch(in: row, names: names) else { return nil }
        let marker = match.name.markers[0]
        let characters = Array(row)
        // The name comes first in a result row.
        guard characters[..<match.end].filter({ $0 == " " }).count <= 5 else { return nil }
        var rest = String(characters[match.end...])
        // "(1:20 dilution)" is part of the name, "( 6.0 )" is a result.
        if let note = rest.prefixMatch(of: #/\s*\([^()]*[a-z][^()]*\)/#) { rest = String(rest[note.range.upperBound...]) }

        if marker.isDescribed {
            // The original letters, if folding kept their number.
            let printed = Array(line.text.trimmingCharacters(in: .whitespaces))
            let source = printed.count == characters.count ? String(printed[match.end...]) : rest
            let cells = source.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)).components(separatedBy: "  ").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = cells.first(where: { $0.contains(where: \.isLetter) }) else { return nil }
            let words = first.split(separator: " ").prefix(3).joined(separator: " ").lowercased()
            return ParsedResult(markerID: marker.id, value: 0, unit: marker.baseUnit.symbol, warning: line.confidence < 0.5 ? tr("Hard to read") : nil,
                                hasNumber: false, text: words.prefix(1).uppercased() + words.dropFirst())
        }

        let number = rest.firstMatch(of: #/([<>]?)\s*(\d+(?:[.,]\d+)*)/#)
        if Finding.applies(to: marker.id), let word = Finding.firstInUrine(rest), number == nil || word.start < number!.range.lowerBound {
            return ParsedResult(markerID: marker.id, value: 0, unit: marker.baseUnit.symbol, warning: line.confidence < 0.5 ? tr("Hard to read") : nil,
                                finding: word.finding, hasNumber: false)
        }
        guard let number, var value = Num.parse(String(number.output.2), commaDecimal: commaDecimal) else { return nil }
        var tail = String(rest[number.range.upperBound...])
        var text: String?
        // Cells are counted in several places, so the result itself is a range: "0-1/hpf". Its upper end is compared.
        if marker.baseUnit.symbol == "/HPF", let upper = tail.prefixMatch(of: #/\s*-\s*(\d+)(?![\d.,])/#), let high = Num.parse(String(upper.output.1), commaDecimal: commaDecimal) {
            text = "\(number.output.2)-\(upper.output.1)"
            value = high
            tail = String(tail[upper.range.upperBound...])
        }
        let (range, unitText) = splitRange(from: tail, commaDecimal: commaDecimal)
        var warning: String?
        let unit: UnitOption
        if let printed = findUnit(for: marker, in: unitText) {
            unit = printed
        } else {
            unit = marker.units.first { !isUnlikely($0.toBase(value), for: marker) } ?? marker.baseUnit
            if !["u_sg", "u_ph"].contains(marker.id), marker.units.count > 1 { warning = unitUnreadable }
        }
        if let found = problem(unit.toBase(value), for: marker) { warning = found }
        if line.confidence < 0.5 { warning = tr("Hard to read") }
        var result = ParsedResult(markerID: marker.id, value: value, unit: unit.symbol, labRange: range, warning: warning)
        result.bound = Bound(rawValue: String(number.output.1))
        result.text = text
        return result
    }
}
