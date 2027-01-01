import Foundation

/// Reads the urine part of a report.
extension LabParser {
    // MARK: Urine

    /// Urine shares many names with blood, such as protein and bilirubin, so its rows are only read below such a heading.
    static func startsUrine(_ row: String) -> Bool {
        row.split(separator: " ").count <= 14 && !isSentence(row) && row.firstMatch(
            of: #/\b(?:urine\s+(?:examination|routine|analysis|r\/?e\b|microscopy|complete|report)|(?:complete|routine)\s+urine|urinalysis|urin[\s\-]?(?:status|sediment|stix|teststreifen|streifentest|analyse)|harn(?:status|sediment|teststreifen|analyse))/#) != nil
    }

    static func endsUrine(_ row: String) -> Bool {
        row.firstMatch(of: #/department\s+of\s+(?!clinical\s+path)|\b(?:serum|plasma|edta|whole\s+blood|haematology|hematology|hamatologie|biochemistry|klinische\s+chemie|blutbild|blood\s+count|end\s+of\s+report)\b/#) != nil
    }

    static func parseUrine(_ line: ScannedLine, row: String, commaDecimal: Bool, names: [Name]) -> ParsedResult? {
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
