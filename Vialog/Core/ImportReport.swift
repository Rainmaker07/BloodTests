import Foundation

/// A text file that shows what an import made of a report, so reading problems can be found and fixed.
/// Nothing is sent anywhere. The person looks at it and decides whether to share it.
struct ImportReport {
    /// How the rows of one page or photo were obtained.
    struct Source: Hashable {
        var note: String
        var rows: Int
    }

    var lines: [ScannedLine]
    var sources: [Source]
    var country: LabCountry
    var sex: Sex?
    var markers: [Marker]
    /// Names of the people in the app, which are removed wherever they appear.
    var names: [String]
    var version: String

    func text(showsNumbers: Bool) -> String {
        var found: [Int: ParsedResult] = [:], urine: Set<Int> = []
        let read = LabParser.read(lines, country: country, sex: sex, markers: markers) { index, result, isUrine in
            found[index] = result
            if isUrine { urine.insert(index) }
        }
        var out = [
            "Vialog import report", "version \(version), lab country \(country.rawValue), \(read.results.count) results, \(read.unread.count) rows listed as not read",
            showsNumbers ? "Numbers are included." : "Every number is replaced with 9s.",
            "Names, addresses, dates and ID numbers were removed where they were recognised. Please check before you share it.", ""
        ]
        var index = 0
        for source in sources {
            out.append("--- \(source.note), \(source.rows) rows ---")
            for _ in 0..<source.rows where index < lines.count {
                let line = lines[index]
                if Self.isPersonal(line.text) {
                    out.append("[row with personal details removed]")
                } else {
                    var row = clean(line.text, showsNumbers: showsNumbers)
                    if line.confidence < 0.5 { row += "  (hard to read)" }
                    out.append((urine.contains(index) ? "U| " : " | ") + row)
                    if let result = found[index] { out.append("   => " + describe(result, showsNumbers: showsNumbers)) }
                    else if read.unread.contains(line.text) { out.append("   => NOT READ") }
                }
                index += 1
            }
        }
        out += ["", "--- Results ---"] + read.results.map { describe($0, showsNumbers: showsNumbers) }
        return out.joined(separator: "\n") + "\n"
    }

    private func describe(_ result: ParsedResult, showsNumbers: Bool) -> String {
        var parts = [result.markerID]
        if let text = result.text { parts.append("text \(number(text, showsNumbers))") }
        else if result.hasNumber { parts.append(number((result.bound?.rawValue ?? "") + plain(result.value), showsNumbers)) }
        if let finding = result.finding { parts.append(finding.rawValue) }
        parts.append(result.unit)
        if let range = result.labRange {
            parts.append("range \(number(range.low.map(plain) ?? "", showsNumbers))..\(number(range.high.map(plain) ?? "", showsNumbers))")
        }
        if let warning = result.warning { parts.append("warning: \(number(warning, showsNumbers))") }
        return parts.joined(separator: " | ")
    }

    private func plain(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...6)).grouping(.never).locale(Locale(identifier: "en_US"))) }

    /// Digits that belong to a name, as in "B12" or "HbA1c", stay.
    private func number(_ text: String, _ shows: Bool) -> String {
        guard !shows else { return text }
        var result = "", inName = false
        for character in text {
            if character.isLetter { inName = true } else if !character.isNumber { inName = false }
            result.append(character.isNumber && !inName ? "9" : character)
        }
        return result
    }

    private func clean(_ text: String, showsNumbers: Bool) -> String {
        var row = text.replacing(#/\d{1,2}[.\/\-](?:\d{1,2}|[A-Za-z]{3})[.\/\-](?:\d{4}|\d{2})(?![\d])/#, with: "[date]")
        row = row.replacing(#/\d{6,}/#, with: "[number]")
        // Also codes such as "SRN1234567".
        row = row.replacing(#/\b[A-Z]{2,}[\/\-]?\d{5,}[A-Z0-9\/\-]*/#, with: "[number]")
        for word in names.flatMap({ $0.split { !$0.isLetter } }) where word.count >= 3 {
            guard let pattern = try? Regex("(?i)\\b\(word)\\b") else { continue }
            row = row.replacing(pattern, with: "[name]")
        }
        return number(row, showsNumbers)
    }

    /// Rows about the person, the doctor or where they live.
    static func isPersonal(_ text: String) -> Bool {
        let row = LabParser.fold(text)
        // The heading of the results table.
        if row.contains("test name") { return false }
        return row.contains("@")
            || row.firstMatch(of: #/\b(?:name|patient|patientin|pat\.|geb|geboren|geburtsdatum|birth|dob|address|anschrift|phone|telefon|tel|fax|mobile|e-?mail|uhid|mrn|sin no|ip no|op no|lab ?no|barcode|ref\.? ?by|referred|consultant|dr|prof|mr|mrs|ms|herr|herrn|frau|age|gender|geschlecht|versicherte?|versicherung|insurance|passport)\b/#) != nil
            || row.firstMatch(of: #/(?:strasse|straße|str\.|\bstreet|\broad\b|\bnagar\b|\ballee\b|\bplatz\b|\bweg\s+\d)/#) != nil
            // A German postcode and town.
            || row.firstMatch(of: #/(?:^|\s)\d{5}\s+[a-z]{3,}/#) != nil
    }
}
