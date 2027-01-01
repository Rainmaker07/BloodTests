import Foundation

/// A dose picked from lists. It is saved as text, such as "1000 µg daily", so older data stays as it is.
struct Dose: Equatable {
    enum Unit: String, CaseIterable, Identifiable {
        case microgram, milligram, gram, iu, milliliter, drops, tablets, capsules
        var id: String { rawValue }

        var label: String {
            switch self {
            case .microgram: return "µg"
            case .milligram: return "mg"
            case .gram: return "g"
            case .iu: return tr("IU")
            case .milliliter: return "ml"
            case .drops: return tr("drops")
            case .tablets: return tr("tablets")
            case .capsules: return tr("capsules")
            }
        }

        var singular: String {
            switch self {
            case .drops: return tr("drop")
            case .tablets: return tr("tablet")
            case .capsules: return tr("capsule")
            default: return label
            }
        }

        /// In both languages, as the phone's language can change after saving. Folded.
        fileprivate var spellings: [String] {
            switch self {
            case .microgram: return ["ug", "mcg"]
            case .milligram: return ["mg"]
            case .gram: return ["g"]
            case .iu: return ["iu", "ie", "i.u.", "i.e."]
            case .milliliter: return ["ml"]
            case .drops: return ["drops", "drop", "tropfen"]
            case .tablets: return ["tablets", "tablet", "tabletten", "tablette"]
            case .capsules: return ["capsules", "capsule", "kapseln", "kapsel"]
            }
        }
    }

    enum Every: String, CaseIterable, Identifiable {
        case daily, twiceDaily, otherDay, weekly
        var id: String { rawValue }

        var label: String {
            switch self {
            case .daily: return tr("daily")
            case .twiceDaily: return tr("twice a day")
            case .otherDay: return tr("every other day")
            case .weekly: return tr("once a week")
            }
        }

        fileprivate var spellings: [String] {
            switch self {
            case .daily: return ["daily", "a day", "taglich", "am tag"]
            case .twiceDaily: return ["twice a day", "twice daily", "zweimal taglich", "zweimal am tag"]
            case .otherDay: return ["every other day", "jeden zweiten tag"]
            case .weekly: return ["once a week", "weekly", "einmal pro woche", "einmal in der woche", "wochentlich"]
            }
        }
    }

    /// As typed, so "2,5" stays "2,5".
    var amount = ""
    var unit: Unit
    var every = Every.daily

    var text: String {
        let number = amount.trimmingCharacters(in: .whitespaces)
        return number.isEmpty ? "" : "\(number) \(number == "1" ? unit.singular : unit.label) \(every.label)"
    }

    init(amount: String = "", unit: Unit, every: Every = .daily) {
        self.amount = amount
        self.unit = unit
        self.every = every
    }

    /// Nil if the text says more than a dose, so nothing a person wrote is ever lost.
    init?(_ text: String) {
        let row = LabParser.fold(text).trimmingCharacters(in: .whitespaces)
        guard let number = row.prefixMatch(of: #/\d+(?:[.,]\d+)?/#) else { return nil }
        var rest = row[number.range.upperBound...].trimmingCharacters(in: .whitespaces)
        let units = Unit.allCases.flatMap { unit in unit.spellings.map { (unit, $0) } }.sorted { $0.1.count > $1.1.count }
        guard let found = units.first(where: { rest == $0.1 || rest.hasPrefix($0.1 + " ") }) else { return nil }
        rest = String(rest.dropFirst(found.1.count)).trimmingCharacters(in: .whitespaces)
        var often = Every.daily
        if !rest.isEmpty {
            guard let match = Every.allCases.first(where: { $0.spellings.contains(rest) }) else { return nil }
            often = match
        }
        self.init(amount: String(number.output), unit: found.0, every: often)
    }

    /// The unit labels of this supplement usually use.
    static func usualUnit(for substanceID: String?) -> Unit {
        switch substanceID {
        case "b12", "folic_acid", "iodine", "selenium", "biotin", "vitamin_k", "vitamin_d", "thyroxine": return .microgram
        case "creatine": return .gram
        default: return .milligram
        }
    }
}

/// A usual dose for one person, from published reference values and their latest results.
/// Fixed rules, not medically reviewed. Medicines never get one.
struct DoseSuggestion: Equatable {
    /// Nil if no amount should be suggested.
    var dose: Dose?
    var reason: String
    /// The most a day from supplements or in total, as a warning.
    var limit: String?
    var source: String?
    var link: URL?
    /// True only if a result from the last year was looked at, so the page never claims one that does not exist.
    var usesResults = false

    private static let efsaLimits = ("EFSA: upper intake levels", "https://www.efsa.europa.eu/sites/default/files/2024-05/ul-summary-report.pdf")

    static func of(_ substanceID: String, profile: Profile, latest: [HistoryPoint], intakes: [Intake], today: Date = .now) -> DoseSuggestion? {
        guard ["b12", "vitamin_d", "iron", "folic_acid", "iodine", "selenium", "zinc", "calcium", "omega3", "magnesium"].contains(substanceID) else { return nil }
        let age = profile.age(on: today)
        if age < 18 { return none(tr("Doses for children are different. Please ask a doctor.")) }
        if profile.expects { return none(tr("In pregnancy and while breastfeeding, needs are different. Ask your doctor or midwife for the dose.")) }
        if profile.unsuitable.contains(substanceID) { return none(tr("Because of an illness you entered, take this only if your doctor agrees.")) }
        if profile.has(.kidney), ["vitamin_d", "calcium", "selenium", "zinc"].contains(substanceID) {
            return none(tr("With kidney disease, ask your doctor for the dose."))
        }

        let taken = Set(intakes.filter { $0.isActive(on: today) }.flatMap { Substance.allMatching($0.name).map(\.id) })
        var usesResults = false
        /// Only results from the last year, or nil.
        func point(_ ids: [String]) -> HistoryPoint? {
            let found = latest.filter { ids.contains($0.marker.id) && !$0.evaluation.isWordOnly && $0.evaluation.status != .unknown }
                .filter { Overview.isRecent($0, on: today) }
                .max { $0.test.date < $1.test.date }
            if found != nil { usesResults = true }
            return found
        }
        func side(_ ids: [String]) -> RangeStatus? { point(ids).flatMap { Assessment.concern($0, age: age) } }
        let diet = profile.eating
        let vegan = diet == .vegan

        func give(_ amount: String, _ unit: Dose.Unit, _ reason: String, limit: String? = nil, _ source: String, _ link: String) -> DoseSuggestion {
            DoseSuggestion(dose: Dose(amount: amount, unit: unit), reason: reason, limit: limit, source: source, link: URL(string: link))
        }

        func choose() -> DoseSuggestion? {
        switch substanceID {
        case "b12":
            if side(["holotc", "b12"]) == .low {
                return give("1000", .microgram, tr("Your B12 is low. Guidelines use at least 1000 µg a day by mouth when the gut takes it up poorly. Let your doctor decide, as some people need injections."),
                            "NICE NG239: vitamin B12", "https://www.nice.org.uk/guidance/ng239/chapter/Recommendations")
            }
            if !(vegan || diet == .vegetarian || diet == .indianVegetarian), age >= 51 {
                return give("10", .microgram, tr("From about 50 the body takes up B12 from food less well."),
                            "NIH: vitamin B12", "https://ods.od.nih.gov/factsheets/VitaminB12-Consumer/")
            }
            if vegan || diet == .vegetarian || diet == .indianVegetarian {
                return give("10", .microgram, tr("To cover your daily need. 2000 µg once a week is the other common way."),
                            "Vegan Society: supplements", "https://www.vegansociety.com/node/129421")
            }
            return none(tr("On your diet, a supplement is usually not needed unless a test is low."))
        case "vitamin_d":
            if side(["vitamin_d"]) == .high || side(["calcium"]) == .high {
                return none(tr("Your vitamin D or calcium is high. Ask your doctor before you take more."))
            }
            let limit = tr("Do not take more than 100 µg (4000 IU) a day without a doctor.")
            if side(["vitamin_d"]) == .low {
                return give("20", .microgram, tr("Your vitamin D is low. 20 µg (800 IU) is the German reference value when the skin makes none. Your doctor may prescribe more for a while."), limit: limit,
                            "DGE: reference values", "https://www.dge.de/wissenschaft/referenzwerte/")
            }
            if age >= 65 {
                return give("20", .microgram, tr("From 65 the skin makes less, so the German reference value of 20 µg (800 IU) a day applies if you are rarely outdoors."), limit: limit,
                            "DGE: reference values", "https://www.dge.de/wissenschaft/referenzwerte/")
            }
            let allYear = !Set(profile.backgrounds ?? []).isDisjoint(with: [.black, .southAsian])
            return give("10", .microgram, allYear ? tr("10 µg (400 IU) a day, all year round with darker skin.") : tr("10 µg (400 IU) a day from October to March, when the sun is too weak."), limit: limit,
                        "NHS: vitamin D", "https://www.nhs.uk/conditions/vitamins-and-minerals/vitamin-d/")
        case "iron":
            guard side(["ferritin"]) == .low else {
                return none(tr("Take iron only if a test from the last year shows that you need it. Ask for a ferritin test."))
            }
            let apart = taken.contains("thyroxine") ? tr(" Take it at least 4 hours apart from your thyroid tablet.") : ""
            return give("50", .milligram, tr("Your ferritin is low. Guidelines use 50 to 100 mg of iron once a day. Agree it with your doctor, who should also look for the cause.") + apart,
                        "NHS Scotland: iron deficiency", "https://rightdecisions.scot.nhs.uk/media/2295/ida.pdf")
        case "folic_acid":
            let first = side(["holotc", "b12"]) == .low ? tr(" Your B12 is low, so have that treated first.") : ""
            let limit = tr("Do not take more than 1000 µg a day without a doctor.")
            let isHigh = side(["folate"]) == .high
            if profile.sex == .female, age <= 45 {
                let already = isHigh ? tr(" Your folate is already high, so ask your doctor whether you need it on top.") : ""
                return give("400", .microgram, tr("Advised for anyone who could become pregnant.") + already + first, limit: limit, "NHS: folic acid", "https://www.nhs.uk/medicines/folic-acid/")
            }
            if isHigh { return none(tr("Your folate is high. Ask your doctor before you take more.")) }
            if side(["folate"]) == .low {
                return give("400", .microgram, tr("Your folate is low. Ask your doctor, as a shortage is often treated with a higher dose.") + first, limit: limit,
                            "NHS: folic acid", "https://www.nhs.uk/medicines/folic-acid/")
            }
            return none(tr("A supplement is usually not needed unless a test is low."))
        case "iodine":
            guard vegan else { return none(tr("On your diet, ask your doctor whether you need it.")) }
            if ["tsh", "ft4", "ft3"].contains(where: { side([$0]) != nil }) || ["tpo", "tgab", "trab"].contains(where: { side([$0]) == .high }) {
                return none(tr("A thyroid value was outside its range. Ask your doctor before you take iodine."))
            }
            return give("100", .microgram, tr("An adult needs about 150 µg a day. German authorities advise at most 100 µg in a supplement, as food and iodized salt give the rest. With a thyroid condition, ask first."),
                        limit: tr("Do not take more than 600 µg a day in total."), "BfR: iodine in supplements", "https://www.bfr.bund.de/en/release/update-2025-maximum-levels-proposed-for-iodine-in-foods-including-food-supplements/")
        case "selenium":
            if side(["selenium"]) == .high { return none(tr("Your selenium is high. Ask your doctor before you take more.")) }
            guard vegan || diet == .indianVegetarian || side(["selenium"]) == .low else { return none(tr("On your diet, a supplement is usually not needed unless a test is low.")) }
            return give("45", .microgram, tr("The most German authorities advise in a supplement, for diets with little selenium. Skip it if you eat a Brazil nut every day."),
                        limit: tr("Do not take more than 255 µg a day in total."), "BfR: selenium in supplements", "https://www.bfr.bund.de/cm/349/proposed-maximum-levels-for-the-addition-of-selenium-to-foods-including-food-supplements.pdf")
        case "zinc":
            guard side(["zinc"]) == .low else { return none(tr("A supplement is usually not needed unless a test is low.")) }
            return give("6.5", .milligram, tr("Your zinc is low. This is the most German authorities advise in a supplement. Your doctor may advise more for a while."),
                        limit: tr("Do not take more than 25 mg a day in total."), "BfR: zinc in supplements (German)", "https://www.bfr.bund.de/cm/343/hoechstmengenvorschlaege-fuer-zink-in-lebensmitteln-inklusive-nahrungsergaenzungsmitteln.pdf")
        case "calcium":
            if side(["calcium"]) == .high { return none(tr("Your calcium is high. Ask your doctor before you take any.")) }
            guard vegan else { return none(tr("Food usually gives enough. Ask your doctor whether you need it.")) }
            let apart = taken.contains("thyroxine") || taken.contains("iron") ? tr(" Take it at least 4 hours apart from iron or thyroid tablets.") : ""
            return give("500", .milligram, tr("Only to fill the gap if your food falls short of about 1000 mg a day.") + apart,
                        limit: tr("Do not take more than 2500 mg a day in total."), efsaLimits.0, efsaLimits.1)
        case "omega3":
            if taken.contains("blood_thinner") || taken.contains("doac") || taken.contains("antiplatelet") {
                return none(tr("You take a medicine that thins the blood. Ask your doctor first."))
            }
            guard profile.audience.tags.contains("nofish") else { return none(tr("With oily fish once or twice a week, you usually do not need it.")) }
            return give("250", .milligram, tr("EPA and DHA together, the daily amount for healthy adults. Algae oil is vegan."),
                        "EFSA: dietary reference values", "https://www.efsa.europa.eu/en/topics/topic/dietary-reference-values")
        case "magnesium":
            return none(tr("Ask your doctor whether you need it. From supplements, no more than 250 mg a day."))
        default:
            return nil
        }
        }

        var suggestion = choose()
        suggestion?.usesResults = usesResults
        return suggestion
    }

    private static func none(_ reason: String) -> DoseSuggestion { DoseSuggestion(reason: reason) }
}
