import Foundation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case female, male
    var id: String { rawValue }
    var label: String { self == .female ? tr("Female") : tr("Male") }
}

enum LabCountry: String, Codable, CaseIterable, Identifiable {
    case germany, uk, india, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .germany: return tr("Germany")
        case .uk: return tr("UK")
        case .india: return tr("India")
        case .other: return tr("Other")
        }
    }
    /// German reports write 14,8 where British and Indian ones write 14.8.
    var usesDecimalComma: Bool { self == .germany }
}

enum RangeStatus: String {
    case low, normal, high, unknown
    var label: String {
        switch self {
        case .low: return tr("Low")
        case .normal: return tr("In range")
        case .high: return tr("High")
        case .unknown: return tr("No range")
        }
    }
    var isOutside: Bool { self == .low || self == .high }
}

/// A result a lab gives only as a limit, such as "< 0.5" or "> 90".
enum Bound: String, Codable, CaseIterable {
    case below = "<", above = ">"
}

struct ValueRange: Codable, Hashable {
    var low: Double?
    var high: Double?

    var isEmpty: Bool { low == nil && high == nil }

    func status(of value: Double) -> RangeStatus {
        if isEmpty { return .unknown }
        // Tolerates rounding noise from unit conversion at the limits.
        let slack = 1e-9 * max(1, abs(value))
        if let low, value < low - slack { return .low }
        if let high, value > high + slack { return .high }
        return .normal
    }

    /// Rates "< 0.5" only if every value it can stand for is on the same side.
    func status(of value: Double, bound: Bound?) -> RangeStatus {
        switch bound {
        case nil: return status(of: value)
        case .below:
            if let low, low > 0, value <= low { return .low }
            if let high, value <= high, (low ?? 0) <= 0 { return .normal }
        case .above:
            if let high, value >= high { return .high }
            if let low, value >= low, high == nil { return .normal }
        }
        return .unknown
    }

    func map(_ transform: (Double) -> Double) -> ValueRange {
        ValueRange(low: low.map(transform), high: high.map(transform))
    }

    func text(locale: Locale = .current) -> String {
        switch (low, high) {
        case let (low?, high?): return tr("\(Num.text(low, locale: locale)) to \(Num.text(high, locale: locale))")
        case let (low?, nil): return "> \(Num.text(low, locale: locale))"
        case let (nil, high?): return "< \(Num.text(high, locale: locale))"
        default: return tr("not set")
        }
    }
}

struct Profile: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var sex: Sex
    var birthDate: Date
    /// Personal ranges by marker id, in the marker's base unit.
    var ranges: [String: ValueRange] = [:]
    /// Optional, so people saved by older versions still open. Read it through `eating`.
    var diet: Diet?
    /// Nil if the person prefers not to say.
    var backgrounds: [Background]?
    /// Ids this person has on other phones, so a later update finds them again.
    var sharedIDs: [UUID]?
    /// Questions for the next doctor visit.
    var questions: String?
    /// Notes and suggestions already dealt with, and when.
    var discussed: [String: Date]?
    var isPregnant: Bool?
    var conditions: [Condition]?
    var heightCm: Double?
    /// Goals agreed with a doctor, by marker id, in the marker's base unit. Separate from the normal range.
    var targets: [String: ValueRange]?
    /// When sex, birth date and the like were last changed, so an older shared file never undoes it.
    var detailsChanged: Date?

    /// True if anything that changes how results are read differs.
    func differsInDetails(from other: Profile) -> Bool {
        sex != other.sex || birthDate != other.birthDate || diet != other.diet || backgrounds != other.backgrounds
            || isPregnant != other.isPregnant || conditions != other.conditions || heightCm != other.heightCm
            || ranges != other.ranges || targets != other.targets
    }

    func age(on date: Date) -> Int {
        Calendar(identifier: .gregorian).dateComponents([.year], from: birthDate, to: date).year ?? 0
    }
}

struct LabResult: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var markerID: String
    /// As printed on the report, in `unit`. Never converted in storage.
    var value: Double
    var unit: String
    /// The range printed on the report, in `unit`.
    var labRange: ValueRange?
    var isCalculated = false
    /// The result in words, for infection tests. Optional, so tests saved by older versions still open.
    var finding: Finding?
    /// True if the report gave no number. `value` is then meaningless and never shown.
    var isWordOnly: Bool?
    /// Set if the report printed "<" or ">" before the number.
    var bound: Bound?
    /// What was printed if it is not a plain number, such as "0-1" or "Pale yellow".
    var text: String?

    /// "< 0.5", as printed on the report.
    var valueText: String { text ?? (bound.map { "\($0.rawValue) " } ?? "") + Num.text(value) }
}

struct BloodTest: Identifiable, Codable, Hashable {
    var id = UUID()
    var profileID: UUID
    var date: Date
    var country: LabCountry
    var title = ""
    var note = ""
    var fasting = false
    var results: [LabResult] = []
    /// The lab, clinic or city. Optional, so tests saved by older versions still open.
    var place: String?
    /// When it was last saved, so the newer version wins when a person is shared.
    var modified: Date?
    /// Original reports, if they were kept.
    var attachments: [Attachment]?
    var isPregnant: Bool?
    /// Day of the menstrual cycle, counted from the first day of the last period.
    var cycleDay: Int?

    /// "City Lab, Germany"
    var location: String {
        guard let place, !place.isEmpty else { return country.label }
        return country == .other ? place : "\(place), \(country.label)"
    }
}

struct CustomMarker: Identifiable, Codable, Hashable {
    var id = "custom-" + UUID().uuidString
    var name: String
    var unit: String
    var range: ValueRange
}

struct Reminder: Identifiable, Codable, Hashable {
    var id = UUID()
    var profileID: UUID
    var title: String
    var date: Date
}

struct AppData: Codable, Equatable {
    var version = 1
    var profiles: [Profile] = []
    var selectedProfileID: UUID?
    var tests: [BloodTest] = []
    var customMarkers: [CustomMarker] = []
    var reminders: [Reminder] = []
    var displayCountry = LabCountry.germany
    /// Units chosen for single markers, by marker id.
    var displayUnits: [String: String] = [:]
    /// Optional, so data saved by older versions still opens.
    var intakes: [Intake]?
    var bodyValues: [BodyValue]?
    /// Original reports by file name. Only filled inside a backup file, never in the app's own data.
    var reportFiles: [String: Data]?

    var attachments: [Attachment] { tests.flatMap { $0.attachments ?? [] } }

    /// Older versions saved the time too, so a day could shift in another country.
    mutating func useWholeDays() {
        for index in profiles.indices { profiles[index].birthDate = profiles[index].birthDate.asDay }
        for index in tests.indices { tests[index].date = tests[index].date.asDay }
        intakes = intakes?.map { intake in
            var intake = intake
            intake.start = intake.start.asDay
            intake.end = intake.end?.asDay
            return intake
        }
    }
}

enum Num {
    static func text(_ value: Double, locale: Locale = .current) -> String {
        let size = abs(value)
        // Just above 1 the third digit counts, as in a specific gravity of 1.015.
        let digits = size == 0 ? 0 : size < 1.1 ? 3 : size < 10 ? 2 : size < 1000 ? 1 : 0
        return value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(locale))
    }

    /// Reads "14,8", "14.8", "7,500", "2,50,000" and "1.234,5".
    static func parse(_ raw: String, commaDecimal: Bool) -> Double? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "," || $0 == ".") }) else { return nil }
        let commas = text.filter { $0 == "," }.count
        let dots = text.filter { $0 == "." }.count

        if commas > 0 && dots > 0 {
            if text.lastIndex(of: ",")! > text.lastIndex(of: ".")! {
                text = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            } else {
                text = text.replacingOccurrences(of: ",", with: "")
            }
        } else if commas > 1 {
            text = text.replacingOccurrences(of: ",", with: "")
        } else if dots > 1 {
            text = text.replacingOccurrences(of: ".", with: "")
        } else if commas == 1 {
            let isThousands = !commaDecimal && looksLikeThousands(text, separator: ",")
            text = text.replacingOccurrences(of: ",", with: isThousands ? "" : ".")
        }
        guard let value = Double(text), value.isFinite else { return nil }
        return value
    }

    static func looksLikeThousands(_ text: String, separator: Character) -> Bool {
        let parts = text.split(separator: separator, omittingEmptySubsequences: false)
        return parts.count == 2 && parts[1].count == 3 && (1...3).contains(parts[0].count) && !parts[0].hasPrefix("0")
    }
}
