import Foundation

extension Date {
    private static let dayLength: TimeInterval = 86_400

    /// The same calendar day at noon UTC, so it stays that day in Germany, the UK and India.
    var asDay: Date {
        if timeIntervalSince1970.truncatingRemainder(dividingBy: Self.dayLength) == Self.dayLength / 2 { return self }
        var parts = Calendar(identifier: .gregorian).dateComponents([.era, .year, .month, .day], from: self)
        parts.hour = 12
        return Self.noonCalendar.date(from: parts) ?? self
    }

    static let noonCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
}

/// The date and lab printed on a report. Always shown to the person, who can correct them.
struct ReportInfo: Equatable {
    var date: Date?
    var place: String?

    static func find(in lines: [ScannedLine], today: Date = .now) -> ReportInfo {
        ReportInfo(date: date(in: lines, today: today), place: place(in: lines))
    }

    // MARK: Date

    /// Best first: when blood was taken, when it reached the lab, then any other labelled date.
    private static let labels: [(words: [String], score: Int)] = [
        (["abnahme", "entnahme", "entnommen", "collect", "drawn", "sample", "probe", "specimen"], 3),
        (["eingang", "received", "registered", "registration"], 2),
        (["befund", "datum", "date", "report"], 1)
    ]
    private static let otherDates = ["geb.", "geburt", "geboren", "birth", "dob", "d.o.b", "born", "valid", "gultig", "expir", "accredit"]
    private static let months = [["jan"], ["feb"], ["mar", "mrz"], ["apr"], ["may", "mai"], ["jun"], ["jul"], ["aug"], ["sep"], ["oct", "okt"], ["nov"], ["dec", "dez"]]

    private static func date(in lines: [ScannedLine], today: Date) -> Date? {
        var found: [(date: Date, score: Int)] = []
        var scoreAbove = 0
        for line in lines {
            let row = LabParser.fold(line.text)
            if otherDates.contains(where: row.contains) { scoreAbove = 0; continue }
            let score = labels.first { $0.words.contains(where: row.contains) }?.score ?? 0
            let printed = dates(in: row, isLabelled: max(score, scoreAbove) > 0, today: today)
            // In a table the labels stand in the row above.
            found += printed.map { ($0, max(score, scoreAbove)) }
            scoreAbove = printed.isEmpty ? score : 0
        }
        guard let best = found.map(\.score).max() else { return nil }
        let candidates = Set(found.filter { $0.score == best }.map(\.date))
        // Without a label, several different dates say nothing.
        if best == 0, candidates.count > 1 { return nil }
        return candidates.min()
    }

    private static func dates(in row: String, isLabelled: Bool, today: Date) -> [Date] {
        var found: [Date] = []
        func add(_ day: Int?, _ month: Int?, _ year: Int?) {
            guard let day, let month, var year, (1...12).contains(month), (1...31).contains(day) else { return }
            if year < 100 { year += 2000 }
            let parts = DateComponents(year: year, month: month, day: day, hour: 12)
            guard year >= 1980, let date = Date.noonCalendar.date(from: parts), Date.noonCalendar.component(.day, from: date) == day,
                  date.timeIntervalSince(today) < 86_400 else { return }
            found.append(date)
        }
        // The day comes first in Germany, the UK and India. Both separators must match, or "13.5-17.5" would be a date.
        for match in row.matches(of: #/(?:^|[^\d.,\/\-])(\d{1,2})([.\/\-])(\d{1,2})\2(\d{4}|\d{2})(?![\d,\/])/#) {
            // A short year is only trusted next to a label.
            if match.output.4.count == 2 && !isLabelled { continue }
            add(Int(match.output.1), Int(match.output.3), Int(match.output.4))
        }
        for match in row.matches(of: #/(?:^|[^\d])(\d{4})-(\d{2})-(\d{2})(?!\d)/#) {
            add(Int(match.output.3), Int(match.output.2), Int(match.output.1))
        }
        for match in row.matches(of: #/(?:^|[^\d.,])(\d{1,2})[\s.\/\-]{0,3}([a-z]{3,9})[\s.,\/\-]{0,3}(\d{4}|\d{2})(?![\d.,])/#) {
            if match.output.3.count == 2 && !isLabelled { continue }
            let word = match.output.2
            add(Int(match.output.1), months.firstIndex { $0.contains { word.hasPrefix($0) } }.map { $0 + 1 }, Int(match.output.3))
        }
        return found
    }

    // MARK: Place

    private static let placeWords = ["labor", "diagnost", "klinik", "hospital", "clinic", "pathlab", "mvz", "medical cent", "gesundheitszentrum", "speciality lab", "specialty lab", "pathology lab"]
    private static let notPlaces = ["laborbefund", "laborbericht", "laborwert", "laboratory report", "laboratory test", "lab report", "clinical", "klinische", "department", "investigation report",
                                    "laborarzt", "labornummer", "laborparameter", "method", "befund", "www", "@", "http"]

    private static func place(in lines: [ScannedLine]) -> String? {
        for line in lines.prefix(15) where line.confidence >= 0.4 {
            for part in line.text.components(separatedBy: "  ") {
                let text = part.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)), folded = LabParser.fold(text)
                guard (4...50).contains(text.count), !text.contains(":"), text.filter(\.isNumber).count < 3, text.split(separator: " ").count <= 7,
                      placeWords.contains(where: folded.contains), !notPlaces.contains(where: folded.contains),
                      !["labor", "laboratory", "laboratorium", "klinik", "hospital", "clinic"].contains(folded) else { continue }
                return text
            }
        }
        // Large chains print it at the bottom: "Test Performed at :1234 - Example Medical Centre, Example Road".
        for line in lines where line.confidence >= 0.4 {
            guard let match = line.text.firstMatch(of: #/(?i)performed\s+at\s*:\s*(?:\d+\s*-\s*)?([^,:]{4,60})/#) else { continue }
            let text = match.output.1.split(separator: " ").joined(separator: " ")
            if text.filter(\.isNumber).count < 3 { return text }
        }
        return nil
    }
}
