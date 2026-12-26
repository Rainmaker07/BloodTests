import Foundation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case female, male
    var id: String { rawValue }
    var label: String { self == .female ? "Female" : "Male" }
}

enum LabCountry: String, Codable, CaseIterable, Identifiable {
    case germany, uk, india, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .germany: return "Germany"
        case .uk: return "UK"
        case .india: return "India"
        case .other: return "Other"
        }
    }
    /// German reports write 14,8 where British and Indian ones write 14.8.
    var usesDecimalComma: Bool { self == .germany }
}

enum RangeStatus: String {
    case low, normal, high, unknown
    var label: String {
        switch self {
        case .low: return "Low"
        case .normal: return "In range"
        case .high: return "High"
        case .unknown: return "No range"
        }
    }
    var isOutside: Bool { self == .low || self == .high }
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

    func map(_ transform: (Double) -> Double) -> ValueRange {
        ValueRange(low: low.map(transform), high: high.map(transform))
    }

    func text(locale: Locale = .current) -> String {
        switch (low, high) {
        case let (low?, high?): return "\(Num.text(low, locale: locale)) to \(Num.text(high, locale: locale))"
        case let (low?, nil): return "> \(Num.text(low, locale: locale))"
        case let (nil, high?): return "< \(Num.text(high, locale: locale))"
        default: return "not set"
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
    /// Original reports by file name. Only filled inside a backup file, never in the app's own data.
    var reportFiles: [String: Data]?

    var attachments: [Attachment] { tests.flatMap { $0.attachments ?? [] } }
}

enum Num {
    static func text(_ value: Double, locale: Locale = .current) -> String {
        let size = abs(value)
        let digits = size == 0 ? 0 : size < 1 ? 3 : size < 10 ? 2 : size < 1000 ? 1 : 0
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
