import Foundation

enum Diet: String, Codable, CaseIterable, Identifiable {
    case vegan, vegetarian, pescetarian, indianVegetarian, none
    var id: String { rawValue }

    var label: String {
        switch self {
        case .vegan: return tr("Vegan")
        case .vegetarian: return tr("Vegetarian")
        case .pescetarian: return tr("Pescetarian")
        case .indianVegetarian: return tr("Indian vegetarian")
        case .none: return tr("No preference")
        }
    }

    var explanation: String {
        switch self {
        case .vegan: return tr("No animal foods.")
        case .vegetarian: return tr("No meat or fish. Eggs and dairy are fine.")
        case .pescetarian: return tr("No meat. Fish, eggs and dairy are fine.")
        case .indianVegetarian: return tr("No meat, fish or eggs. Dairy is fine.")
        case .none: return tr("All foods can be suggested.")
        }
    }

    /// "Getting enough on a vegan diet"
    var phrase: String {
        switch self {
        case .vegan: return tr("a vegan diet")
        case .vegetarian: return tr("a vegetarian diet")
        case .pescetarian: return tr("a pescetarian diet")
        case .indianVegetarian: return tr("an Indian vegetarian diet")
        case .none: return tr("your diet")
        }
    }
}

extension Profile {
    /// Vegan until something else is chosen, so animal foods are never suggested by accident.
    var eating: Diet { diet ?? .vegan }
    var audience: Audience { Audience(sex: sex, diet: eating) }
}

/// Fits a text to one person. "[f:...]" is only for women, "[meat:...]" only for people who eat meat.
/// Several tags are separated by commas, and one match is enough.
struct Audience: Hashable {
    let sex: Sex
    let diet: Diet

    static let allTags: Set<String> = ["f", "m", "meat", "fish", "nofish", "egg", "dairy", "plant", "vegan", "veg", "indian", "pesc"]

    var tags: Set<String> {
        let food: Set<String>
        switch diet {
        case .vegan: food = ["vegan", "plant", "nofish"]
        case .vegetarian: food = ["veg", "plant", "nofish", "egg", "dairy"]
        case .pescetarian: food = ["pesc", "plant", "fish", "egg", "dairy"]
        case .indianVegetarian: food = ["indian", "plant", "nofish", "dairy"]
        case .none: food = ["meat", "fish", "egg", "dairy"]
        }
        return food.union([sex == .female ? "f" : "m"])
    }

    func text(_ raw: String) -> String {
        let mine = tags
        var result = ""
        var rest = Substring(raw)
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            result += String(rest[..<open])
            let segment = rest[rest.index(after: open)..<close]
            if let colon = segment.firstIndex(of: ":") {
                let wanted = segment[..<colon].split(separator: ",").map(String.init)
                if wanted.contains(where: { mine.contains($0) }) { result += String(segment[segment.index(after: colon)...]) }
            }
            rest = rest[rest.index(after: close)...]
        }
        return (result + String(rest)).trimmingCharacters(in: .whitespaces)
    }

    /// Steps are separated by semicolons, also inside a segment. Those that do not apply disappear.
    func steps(_ raw: String) -> [String] {
        text(raw).components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// A nutrient that is harder to get on some diets, and how to get enough. The texts are in diet.txt.
struct DietGuide: Identifiable, Hashable {
    let id: String
    let name: String
    let markerIDs: [String]
    let text: String
    let steps: [String]
    let link: AdviceLink

    private static let lines: [String] = Catalog.lines(of: "diet")

    /// Only the nutrients that matter for this person's diet.
    static func all(for audience: Audience) -> [DietGuide] { byAudience[audience] ?? [] }

    /// Read once for each sex and diet, as many screens ask for them again and again.
    private static let byAudience: [Audience: [DietGuide]] = Dictionary(uniqueKeysWithValues: Sex.allCases.flatMap { sex in
        Diet.allCases.map { diet in
            let audience = Audience(sex: sex, diet: diet)
            return (audience, lines.compactMap { parseLine($0, for: audience) })
        }
    })

    static func about(_ markerID: String, for audience: Audience) -> DietGuide? {
        all(for: audience).first { $0.markerIDs.contains(markerID) }
    }

    /// id | name | marker ids | text | steps | link. Nil if the text is empty for this diet.
    static func parseLine(_ line: String, for audience: Audience) -> DietGuide? {
        let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 6, let link = AdviceLink.all[fields[5]] else { return nil }
        let text = audience.text(fields[3])
        let steps = audience.steps(fields[4])
        guard !text.isEmpty, !steps.isEmpty else { return nil }
        return DietGuide(id: fields[0], name: fields[1], markerIDs: fields[2].components(separatedBy: ",").filter { !$0.isEmpty },
                         text: text, steps: steps, link: link)
    }
}
