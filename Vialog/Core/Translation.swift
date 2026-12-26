import Foundation

/// The German texts for one of the app's text files. Everything else, such as ranges, stays in the English file only,
/// so it cannot differ between the languages. A line without a translation stays English.
struct Translation {
    let file: String
    /// How many fields at the start name the line.
    let keyCount: Int
    /// Which fields of the English line the other German fields replace, in this order.
    let columns: [Int]
    /// Where the English name goes, so a report or a search in English is still understood.
    var aliasColumn: Int?

    static let german: [String: Translation] = [
        "markers": Translation(file: "markers.de", keyCount: 1, columns: [1, 7], aliasColumn: 6),
        "intakes": Translation(file: "intakes.de", keyCount: 1, columns: [1, 5], aliasColumn: 3),
        "advice": Translation(file: "advice.de", keyCount: 2, columns: [2, 3]),
        "diet": Translation(file: "diet.de", keyCount: 1, columns: [1, 3, 4]),
        "factors": Translation(file: "factors.de", keyCount: 1, columns: [6])
    ]

    func applied(to english: [String]) -> [String] {
        let texts = Dictionary(Catalog.english(file).map { line -> ([String], [String]) in
            let fields = Self.fields(line)
            return (Array(fields.prefix(keyCount)), Array(fields.dropFirst(keyCount)))
        }, uniquingKeysWith: { first, _ in first })
        return english.map { line in
            var fields = Self.fields(line)
            guard let german = texts[Array(fields.prefix(keyCount))], german.count == columns.count, let last = columns.last, last < fields.count else { return line }
            if let aliasColumn { fields[aliasColumn] += ";" + fields[1] }
            for (column, text) in zip(columns, german) { fields[column] = text }
            return fields.joined(separator: "|")
        }
    }

    static func fields(_ line: String) -> [String] {
        line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
