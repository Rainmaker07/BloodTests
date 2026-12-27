import Foundation

/// All results of one person as a table for Numbers or Excel.
enum CSVExport {
    @MainActor
    static func text(profile: Profile, store: Store, locale: Locale = .current) -> String {
        // Where a comma is the decimal point, spreadsheets expect semicolons between the columns.
        let separator = locale.decimalSeparator == "," ? ";" : ","
        func number(_ value: Double?) -> String { value.map { $0.formatted(.number.grouping(.never).precision(.significantDigits(1...10)).locale(locale)) } ?? "" }
        var rows = [[tr("Date"), tr("Place"), tr("Country"), tr("Marker"), tr("Limit"), tr("Value"), tr("Unit"), tr("Result in words"), tr("Range from"), tr("Range to"), tr("Status"), tr("Calculated")]]
        for test in store.tests(for: profile).reversed() {
            let date = test.date.formatted(.iso8601.year().month().day())
            for point in store.points(in: test, profile: profile) {
                let unit = point.marker.unit(point.result.unit) ?? point.marker.baseUnit
                let range = point.evaluation.range?.map(unit.fromBase), words = point.evaluation.isWordOnly
                rows.append([date, test.place ?? "", test.country.label, point.marker.name, point.result.bound?.rawValue ?? "",
                             words ? "" : number(point.result.value), words ? "" : unit.symbol, point.evaluation.words ?? point.result.text ?? "",
                             number(range?.low), number(range?.high), point.evaluation.status.label, point.result.isCalculated ? tr("yes") : ""])
            }
        }
        return rows.map { $0.map { field($0, separator: separator) }.joined(separator: separator) }.joined(separator: "\r\n") + "\r\n"
    }

    static func field(_ text: String, separator: String) -> String {
        var text = text
        // A spreadsheet must never run text from a received file as a formula.
        if let first = text.first, "=+-@\t\r".contains(first) { text = "'" + text }
        guard text.contains(separator) || text.contains("\"") || text.contains(where: \.isNewline) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    @MainActor
    static func file(profile: Profile, store: Store) throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Blood values \(Date.now.formatted(.iso8601.year().month().day())).csv")
        // The mark at the start makes Excel read µ and umlauts correctly.
        try Data(("\u{FEFF}" + text(profile: profile, store: store)).utf8).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
