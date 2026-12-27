import Foundation

enum BodySystem: String, CaseIterable, Identifiable {
    case blood, heart, sugar, liver, kidneys, thyroid, vitamins, salts, hormones, immune, clotting, screening, urine, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .blood: return tr("Blood and iron")
        case .heart: return tr("Heart")
        case .sugar: return tr("Sugar")
        case .liver: return tr("Liver")
        case .kidneys: return tr("Kidneys")
        case .thyroid: return tr("Thyroid")
        case .vitamins: return tr("Vitamins")
        case .salts: return tr("Minerals")
        case .hormones: return tr("Hormones")
        case .immune: return tr("Inflammation")
        case .clotting: return tr("Clotting")
        case .screening: return tr("Screening")
        case .urine: return tr("Urine")
        case .custom: return tr("Your own")
        }
    }
}

struct UnitOption: Hashable {
    let symbol: String
    let factor: Double
    let offset: Double
    func toBase(_ value: Double) -> Double { value * factor + offset }
    func fromBase(_ value: Double) -> Double { (value - offset) / factor }
}

struct RangeRule: Hashable {
    let sex: Sex?
    let ages: ClosedRange<Int>
    let range: ValueRange
}

struct Marker: Identifiable, Hashable {
    let id: String
    let name: String
    let system: BodySystem
    /// The first unit is the base unit used for comparing and charting.
    let units: [UnitOption]
    let rules: [RangeRule]
    let ukUnit: String?
    let aliases: [String]
    let info: String

    var baseUnit: UnitOption { units[0] }

    func unit(_ symbol: String) -> UnitOption? { units.first { $0.symbol == symbol } }

    func usualUnit(in country: LabCountry) -> UnitOption {
        if country == .uk, let ukUnit, let option = unit(ukUnit) { return option }
        return baseUnit
    }

    /// Built-in ranges cover adults only.
    func automaticRange(sex: Sex, age: Int) -> ValueRange? {
        rules.first { ($0.sex == nil || $0.sex == sex) && $0.ages.contains(age) }?.range
    }
}

extension Marker {
    /// Described in words only, such as the color of urine.
    var isDescribed: Bool { id == "u_color" || id == "u_appearance" }

    /// Markers that are easily mixed up share a word: "Fasting glucose" and "Glucose, not fasting".
    func isSimilar(to other: Marker) -> Bool {
        let common: Set<String> = ["total", "free", "direct", "share", "cells", "acid", "vitamin", "count", "with", "time", "value"]
        func words(_ name: String) -> Set<String> {
            Set(name.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 3 }).subtracting(common)
        }
        return id != other.id && !words(Catalog.englishName(id) ?? name).isDisjoint(with: words(Catalog.englishName(other.id) ?? other.name))
    }

    init(custom: CustomMarker) {
        self.init(
            id: custom.id, name: custom.name, system: .custom,
            units: [UnitOption(symbol: custom.unit, factor: 1, offset: 0)],
            rules: custom.range.isEmpty ? [] : [RangeRule(sex: nil, ages: 0...150, range: custom.range)],
            ukUnit: nil, aliases: [], info: tr("A marker you added, with your own range.")
        )
    }
}

enum Catalog {
    static let markers: [Marker] = lines(of: "markers").compactMap(parseLine)

    static let byID: [String: Marker] = Dictionary(markers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// The names in English, whatever the phone's language is.
    private static let englishNames = Dictionary(uniqueKeysWithValues: english("markers").map { line -> (String, String) in
        let fields = line.components(separatedBy: "|")
        return (fields[0].trimmingCharacters(in: .whitespaces), fields[1])
    })

    static func englishName(_ markerID: String) -> String? { englishNames[markerID] }

    /// The lines of one of the app's own text files, without comments, in the phone's language.
    static func lines(of name: String) -> [String] {
        guard AppLanguage.isGerman, let texts = Translation.german[name] else { return english(name) }
        return texts.applied(to: english(name))
    }

    static func english(_ name: String) -> [String] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "txt"), let text = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("\(name).txt is missing")
            return []
        }
        return dataLines(text)
    }

    static func dataLines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    static func parse(_ text: String) -> [Marker] { dataLines(text).compactMap(parseLine) }

    /// id | name | system | units | ranges | UK unit | aliases | info
    static func parseLine(_ line: String) -> Marker? {
        let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 8, let system = BodySystem(rawValue: fields[2]) else { return nil }
        let units = split(fields[3]).compactMap(parseUnit)
        let rules = split(fields[4]).compactMap(parseRule)
        guard !units.isEmpty, units.count == split(fields[3]).count, rules.count == split(fields[4]).count else { return nil }
        return Marker(
            id: fields[0], name: fields[1], system: system, units: units, rules: rules,
            ukUnit: fields[5].isEmpty ? nil : fields[5], aliases: split(fields[6]), info: fields[7]
        )
    }

    private static func split(_ text: String) -> [String] {
        text.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "g/L*0.1" or "mmol/mol*0.09148+2.152"
    private static func parseUnit(_ text: String) -> UnitOption? {
        let parts = text.components(separatedBy: "*")
        if parts.count == 1 { return UnitOption(symbol: text, factor: 1, offset: 0) }
        guard parts.count == 2 else { return nil }
        let numbers = parts[1].components(separatedBy: "+")
        guard let factor = Double(numbers[0]), factor > 0 else { return nil }
        let offset = numbers.count > 1 ? Double(numbers[1]) : 0
        guard let offset else { return nil }
        return UnitOption(symbol: parts[0], factor: factor, offset: offset)
    }

    /// "4-10", "-130", "40-", "m:13.5-17.5", "f50-150:15-300"
    private static func parseRule(_ text: String) -> RangeRule? {
        var sex: Sex?
        var ages = 18...150
        var body = text
        if let colon = text.firstIndex(of: ":") {
            var who = String(text[..<colon])
            body = String(text[text.index(after: colon)...])
            if who.hasPrefix("m") { sex = .male; who.removeFirst() }
            else if who.hasPrefix("f") { sex = .female; who.removeFirst() }
            if !who.isEmpty {
                let limits = who.components(separatedBy: "-").compactMap { Int($0) }
                guard limits.count == 2, limits[0] <= limits[1] else { return nil }
                ages = limits[0]...limits[1]
            }
        }
        let limits = body.components(separatedBy: "-")
        guard limits.count == 2 else { return nil }
        let range = ValueRange(low: Double(limits[0]), high: Double(limits[1]))
        guard !range.isEmpty else { return nil }
        if let low = range.low, let high = range.high, low >= high { return nil }
        return RangeRule(sex: sex, ages: ages, range: range)
    }
}
