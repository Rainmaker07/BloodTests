import Foundation

/// Family background, as far as it changes how blood values are read. Optional, and several can be chosen.
enum Background: String, Codable, CaseIterable, Identifiable {
    case northernEuropean, southernEuropean, easternEuropean, middleEastern, black, southAsian, eastAsian, southeastAsian, latinAmerican, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .northernEuropean: return tr("Northern, Western or Central European")
        case .southernEuropean: return tr("Southern European (Mediterranean)")
        case .easternEuropean: return tr("Eastern European")
        case .middleEastern: return tr("Middle Eastern or North African")
        case .black: return tr("Black African or Caribbean")
        case .southAsian: return tr("South Asian")
        case .eastAsian: return tr("East Asian")
        case .southeastAsian: return tr("Southeast Asian")
        case .latinAmerican: return tr("Latin American")
        case .other: return tr("Another background")
        }
    }
}

/// A fact about a result that depends on sex, age or background. The texts and sources are in factors.txt.
struct PersonalFactor: Identifiable, Hashable {
    let id: String
    let markerIDs: [String]
    /// "low", "high", "normal", or "none" without a result.
    let results: Set<String>
    let sex: Sex?
    let ages: ClosedRange<Int>
    /// Empty if it applies to every background.
    let backgrounds: Set<Background>
    let text: String
    let source: AdviceLink
    /// Empty if it applies with every illness and without one.
    var conditions: Set<Condition> = []

    static let all: [PersonalFactor] = Catalog.lines(of: "factors").compactMap(parseLine)

    static func parseLine(_ line: String) -> PersonalFactor? {
        let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 9 || fields.count == 10, ["", "f", "m"].contains(fields[3]), !fields[6].isEmpty, URL(string: fields[8]) != nil else { return nil }
        func list(_ text: String) -> [String] { text.components(separatedBy: ",").filter { !$0.isEmpty } }
        let results = Set(list(fields[2]))
        let backgrounds = list(fields[5]).map(Background.init(rawValue:))
        guard !results.isEmpty, results.isSubset(of: ["low", "high", "normal", "none"]), !backgrounds.contains(where: { $0 == nil }) else { return nil }
        let conditions = fields.count == 10 ? list(fields[9]).map(Condition.init(rawValue:)) : []
        guard !conditions.contains(where: { $0 == nil }) else { return nil }
        // Only adults, as children need other ranges and advice.
        var ages = 18...150
        if !fields[4].isEmpty {
            let limits = fields[4].components(separatedBy: "-")
            guard limits.count == 2, let from = Int(limits[0]), let to = limits[1].isEmpty ? 150 : Int(limits[1]), from <= to else { return nil }
            ages = from...to
        }
        return PersonalFactor(id: fields[0], markerIDs: list(fields[1]), results: results,
                              sex: fields[3].isEmpty ? nil : fields[3] == "f" ? .female : .male, ages: ages,
                              backgrounds: Set(backgrounds.compactMap { $0 }), text: fields[6], source: AdviceLink(fields[7], fields[8]),
                              conditions: Set(conditions.compactMap { $0 }))
    }

    /// What applies to one person. `status` is nil without a result.
    static func of(_ markerIDs: [String], status: RangeStatus?, profile: Profile, age: Int) -> [PersonalFactor] {
        let result: String
        switch status {
        case .low: result = "low"
        case .high: result = "high"
        case .normal: result = "normal"
        // Without a range nobody knows what the result means.
        case .unknown: return []
        case nil: result = "none"
        }
        let mine = Set(profile.backgrounds ?? [])
        return all.filter { factor in
            factor.markerIDs.contains(where: markerIDs.contains) && factor.results.contains(result) && factor.ages.contains(age)
                && (factor.sex == nil || factor.sex == profile.sex)
                && (factor.backgrounds.isEmpty || !factor.backgrounds.isDisjoint(with: mine))
                && (factor.conditions.isEmpty || !factor.conditions.isDisjoint(with: profile.conditions ?? []))
        }
    }
}
