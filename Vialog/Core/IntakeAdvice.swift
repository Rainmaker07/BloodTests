import Foundation

/// How the latest results fit what someone takes. Fixed rules, not medically reviewed.
/// It never names a dose for a shortage and never tells anyone to stop a medicine.
struct IntakeAdvice: Identifiable, Hashable {
    /// In the order they are shown.
    enum Verdict: Int, CaseIterable {
        case caution, review, consider, wait, unseen, fine, notNeeded

        func title(_ basis: Basis) -> String {
            switch self {
            case .caution: return tr("Please check")
            case .review: return tr("Ask about your dose")
            case .consider: return tr("Worth considering")
            case .wait: return tr("Too early to tell")
            case .unseen:
                switch basis {
                case .results: return tr("Not clear from your results")
                case .intakes: return tr("No result yet")
                case .diet: return tr("Harder to get on your diet")
                case .person: return tr("Good to know")
                }
            case .fine: return tr("Fits your results")
            case .notNeeded: return tr("No reason to take these now")
            }
        }
    }

    /// Where a recommendation comes from, so the page never claims results that do not exist.
    enum Basis: CaseIterable {
        case intakes, results, diet, person

        var title: String {
            switch self {
            case .intakes: return tr("Based on what you take")
            case .results: return tr("Based on your results")
            case .diet: return tr("Based on your diet")
            case .person: return tr("Based on your age, sex and background")
            }
        }
    }

    let id: String
    let title: String
    let basis: Basis
    let verdict: Verdict
    let text: String
    /// A whole short line for the closed row, so nothing there is cut off. Warnings have none, as they always show all their text.
    var summary = ""
    /// The status of the result the advice is about, if there is one.
    var status: RangeStatus?
    var steps: [String] = []
    /// The marker to open, if there is a result.
    var markerID: String?
    /// The name to fill in when someone already takes it.
    var suggestion: String?
    /// What sex, age or background add to it.
    var factors: [PersonalFactor] = []

    /// Changes with a new result, so a hidden note comes back when there is something new to say.
    func key(_ latest: [HistoryPoint]) -> String {
        let date = markerID.flatMap { id in latest.first { $0.marker.id == id }?.test.date }
        return "intake|\(id)|\(verdict.rawValue)|\(date.map { String(Int($0.timeIntervalSince1970 / 86_400)) } ?? "")"
    }

    private struct Nutrient {
        let id: String
        let name: String
        /// The newest one counts.
        let markerIDs: [String]
        /// Other supplements that contain it.
        var alsoIn: [String] = []
        /// Weeks until a new test can show an effect.
        let weeks: Int
        let low: String
        let high: String
        var fine = ""
        var fineStep = ""
        /// The next step in a few words, for the closed row.
        let lowStep: String
        let highStep: String
    }

    private static let nutrients = [
        Nutrient(id: "b12", name: tr("Vitamin B12"), markerIDs: ["holotc", "b12"], alsoIn: ["multivitamin", "b_complex"], weeks: 12,
                 low: tr("[vegan:Everyone who eats vegan needs vitamin B12 as a supplement or from foods with it added. ]Ask your doctor how much you need now, because a shortage is treated with a higher dose."),
                 high: tr("This is common with a supplement and usually harmless. Mention it to your doctor."),
                 fine: tr("[vegan:Keep taking it. On a vegan diet you need it all the time.]"),
                 fineStep: tr("[vegan:Keep taking it (vegan diet)]"), lowStep: tr("Ask your doctor how much you need"), highStep: tr("Mention it to your doctor")),
        Nutrient(id: "iron", name: tr("Iron"), markerIDs: ["ferritin"], weeks: 12,
                 low: tr("Iron tablets can help when a test shows low stores. Ask your doctor about the dose and the cause."),
                 high: tr("Too much iron is harmful, and ferritin also rises with inflammation. Ask your doctor soon whether you still need it."),
                 fine: tr("Ask your doctor how long to go on, because iron is usually taken only until the stores are full."),
                 fineStep: tr("Ask how long to go on"), lowStep: tr("Ask your doctor about tablets"), highStep: tr("Ask whether you still need it")),
        Nutrient(id: "vitamin_d", name: tr("Vitamin D"), markerIDs: ["vitamin_d"], alsoIn: ["multivitamin"], weeks: 12,
                 low: tr("A supplement is the usual way to raise it, above all from autumn to spring. Ask your doctor or pharmacist about the dose.[vegan: Vitamin D2 and vitamin D3 from lichen are vegan.]"),
                 high: tr("Too much can raise calcium in your blood. Ask your doctor soon whether to take less or pause it."),
                 lowStep: tr("Ask about a supplement"), highStep: tr("Ask whether to take less")),
        Nutrient(id: "folic_acid", name: tr("Folic acid"), markerIDs: ["folate"], alsoIn: ["multivitamin", "b_complex"], weeks: 12,
                 low: tr("Have vitamin B12 checked before you take it, because folic acid can hide a lack of vitamin B12."),
                 high: tr("This is common with a supplement. Ask your doctor whether you still need it."),
                 lowStep: tr("Have vitamin B12 checked first"), highStep: tr("Ask whether you still need it")),
        Nutrient(id: "zinc", name: tr("Zinc"), markerIDs: ["zinc"], alsoIn: ["multivitamin"], weeks: 12,
                 low: tr("Ask your doctor whether a supplement for a limited time makes sense. An infection or a meal before the test can lower the value too."),
                 high: tr("Ask your doctor whether to take less or pause it. Too much zinc can cause a lack of copper."),
                 lowStep: tr("Ask whether a supplement makes sense"), highStep: tr("Ask whether to take less")),
        Nutrient(id: "selenium", name: tr("Selenium"), markerIDs: ["selenium"], alsoIn: ["multivitamin"], weeks: 12,
                 low: tr("Ask your doctor about a small dose. The step between enough and too much is small."),
                 high: tr("Too much selenium is harmful. Ask your doctor soon whether to pause it."),
                 lowStep: tr("Ask about a small dose"), highStep: tr("Ask whether to pause it")),
        Nutrient(id: "magnesium", name: tr("Magnesium"), markerIDs: ["magnesium"], weeks: 8,
                 low: tr("Ask your doctor about a supplement and the cause. With weak kidneys, take it only if your doctor agrees."),
                 high: tr("Magnesium can build up when the kidneys are weak. Ask your doctor soon whether to pause it."),
                 lowStep: tr("Ask about a supplement and the cause"), highStep: tr("Ask whether to pause it"))
    ]

    static func list(_ latest: [HistoryPoint], profile: Profile, intakes: [Intake], today: Date = .now) -> [IntakeAdvice] {
        // Doses and ranges for children are different, so only a doctor should advise here.
        guard profile.age(on: today) >= 18 else { return [] }
        let reader = Reader(latest, profile: profile, intakes: intakes, today: today)
        var found = cautions(takes: reader.takes, side: reader.recentSide, points: reader.points, isSparing: reader.takesPotassiumSparing)
        found += personalCautions(takes: reader.takes, profile: profile)
        if let warning = reader.allopurinolWarning { found.append(warning) }
        // In pregnancy, needs and ranges are different, so only warnings are shown.
        if profile.expects { return found }
        found += nutrients.compactMap(reader.advice(for:))
        // Nutrients a usual blood test does not show, but the diet makes harder to get.
        for guide in reader.guides where ["omega3", "iodine", "calcium"].contains(guide.id) && !reader.takes(guide.id) && !profile.unsuitable.contains(guide.id) {
            found.append(IntakeAdvice(id: guide.id, title: guide.name, basis: .diet, verdict: .unseen, text: guide.text, summary: tr("See how to get enough"), steps: guide.steps,
                                      suggestion: Substance.all.first { $0.id == guide.id }?.name))
        }
        return found.enumerated().sorted { ($0.element.verdict.rawValue, $0.offset) < ($1.element.verdict.rawValue, $1.offset) }.map(\.element)
    }

    /// One person's results next to what they take on one day.
    private struct Reader {
        let profile: Profile
        let audience: Audience
        let age: Int
        let today: Date
        let points: [String: HistoryPoint]
        let guides: [DietGuide]
        /// What is taken now, by substance.
        private var taken: [String: [Intake]] = [:]

        init(_ latest: [HistoryPoint], profile: Profile, intakes: [Intake], today: Date) {
            self.profile = profile
            self.today = today
            audience = profile.audience
            age = profile.age(on: today)
            points = Dictionary(latest.filter { !$0.evaluation.isWordOnly }.map { ($0.marker.id, $0) }, uniquingKeysWith: { first, _ in first })
            guides = DietGuide.all(for: profile.audience)
            for intake in intakes where intake.isActive(on: today) {
                for substance in Substance.allMatching(intake.name) { taken[substance.id, default: []].append(intake) }
            }
        }

        func takes(_ id: String) -> Bool { taken[id] != nil }

        /// Water tablets that keep potassium in the body, unlike most others.
        var takesPotassiumSparing: Bool {
            (taken["diuretic"] ?? []).contains { intake in
                ["spironolact", "eplerenon", "inspra", "amilorid", "triamteren"].contains { intake.name.localizedCaseInsensitiveContains($0) }
            }
        }

        func side(_ id: String) -> RangeStatus? { points[id].flatMap { Assessment.concern($0, age: age) } }

        /// Only results that are still worth a warning today.
        func recentSide(_ id: String) -> RangeStatus? {
            points[id].flatMap { Overview.isRecent($0, on: today) ? side(id) : nil }
        }

        private static func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

        /// Allopurinol can cause a rare but severe skin reaction, more often with one inherited gene variant.
        var allopurinolWarning: IntakeAdvice? {
            let atRisk: Set<Background> = [.eastAsian, .southeastAsian, .black]
            guard !atRisk.isDisjoint(with: profile.backgrounds ?? []),
                  (taken["allopurinol"] ?? []).contains(where: {
                      $0.name.localizedCaseInsensitiveContains("allopurinol") && today.timeIntervalSince($0.start) < 90 * 86_400
                  }) else { return nil }
            return IntakeAdvice(id: "caution_allopurinol", title: tr("New allopurinol"), basis: .person, verdict: .caution,
                                text: tr("With East Asian, Southeast Asian or African ancestry, a gene variant (HLA-B*5801) that can lead to a severe skin reaction is more common. US guidelines suggest a test before the first tablet for some of these groups. Ask your doctor about it. If you get a rash, fever or sore mouth, contact a doctor immediately."))
        }

        func advice(for nutrient: Nutrient) -> IntakeAdvice? {
            // The warning about it already says what matters.
            if profile.unsuitable.contains(nutrient.id) { return nil }
            let sources = ([nutrient.id] + nutrient.alsoIn).flatMap { taken[$0] ?? [] }
            let isTaking = !sources.isEmpty
            let names = sources.map(\.name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
            let guide = guides.first { $0.id == nutrient.id }
            let tested = nutrient.markerIDs.compactMap { points[$0] }.filter { $0.evaluation.status != .unknown }.max { $0.test.date < $1.test.date }
            let factors = PersonalFactor.of(tested.map { [$0.marker.id] } ?? nutrient.markerIDs,
                                            status: tested.map { side($0.marker.id) ?? $0.evaluation.status }, profile: profile, age: age)
            func add(_ verdict: Verdict, _ short: String, _ text: String, steps: [String] = [], marker: String? = nil) -> IntakeAdvice {
                IntakeAdvice(id: nutrient.id, title: nutrient.name, basis: marker != nil ? .results : isTaking ? .intakes : guide != nil ? .diet : .person, verdict: verdict, text: text.trimmingCharacters(in: .whitespaces), summary: short, status: marker == nil ? nil : tested?.evaluation.status, steps: steps,
                             markerID: marker, suggestion: isTaking || verdict == .notNeeded ? nil : nutrient.name, factors: factors)
            }

            guard let point = tested else {
                if nutrient.id == "iron", isTaking {
                    return add(.review, tr("Ask for a ferritin test"), tr("You take \(names), but there is no ferritin result. Iron should only be taken when a test shows that you need it, so ask your doctor for one."))
                } else if nutrient.id == "b12", profile.eating == .vegan, !isTaking {
                    return add(.consider, tr("Needed on a vegan diet"), tr("There is no result yet, but you do not need one to start. \(guide?.text ?? "")"), steps: guide?.steps ?? [])
                } else if isTaking {
                    return add(.unseen, tr("No result to compare yet"), tr("You take \(names). There is no result yet, so the app cannot say whether it fits."))
                } else if let guide, ["b12", "vitamin_d"].contains(nutrient.id) {
                    return add(.unseen, tr("Ask your doctor about a test"), tr("There is no result yet. \(guide.text) Ask your doctor about a test."))
                } else if !factors.isEmpty {
                    return add(.consider, tr("Ask your doctor about a test"), tr("There is no result yet."))
                }
                return nil
            }

            let id = point.marker.id
            let testDate = point.test.date
            let result = tr("\(point.marker.name) was \(point.evaluation.status == .normal ? tr("in range") : point.evaluation.status.label.lowercasedFirst) on \(Self.day(testDate)).")
            let old = !Overview.isRecent(point, on: today) ? tr(" That is more than a year ago, so ask for a new test first.") : ""
            /// An old result says little about today, so a new test comes first.
            func step(_ short: String) -> String { old.isEmpty ? short : tr("Ask for a new test first") }
            let start = sources.map(\.start).min() ?? today
            let ready = start.addingTimeInterval(Double(nutrient.weeks) * 7 * 86_400)

            /// Another value from about the same time as this one.
            func sideThen(_ id: String) -> RangeStatus? {
                points[id].flatMap { Overview.days(from: $0.test.date, to: testDate) <= Overview.maximumGap ? side(id) : nil }
            }

            switch side(id) {
            case .low:
                if !isTaking {
                    return add(.consider, step(nutrient.lowStep), "\(result)\(old) \(audience.text(nutrient.low))", steps: guide?.steps ?? [], marker: id)
                } else if testDate < ready {
                    let when = ready > today ? tr("A new test from about \(Self.day(ready)) can show whether it works.") : tr("You have now taken it long enough, so ask for a new test.")
                    let short = ready > today ? tr("Test again from \(Self.day(ready))") : tr("Ask for a new test")
                    return add(.wait, short, tr("\(result) You have taken \(names) since \(Self.day(start)), so that test could not show the full effect. \(when)"), marker: id)
                } else {
                    return add(.review, step(tr("Ask about your dose")), tr("\(result) You had taken \(names) for more than \(nutrient.weeks) weeks by then.\(old) Ask your doctor about the dose, how you take it, and whether your body absorbs it."), marker: id)
                }
            case .high:
                if isTaking {
                    return add(.review, step(nutrient.highStep), tr("\(result) You take \(names).\(old) \(audience.text(nutrient.high))"), marker: id)
                }
            default:
                let inflamed = nutrient.id == "iron" && (sideThen("crp") == .high || sideThen("hscrp") == .high)
                if inflamed {
                    return add(.unseen, tr("Ask your doctor about your iron"), tr("\(result) But CRP was high, and inflammation can make ferritin look better than it is. Ask your doctor about your iron."), marker: id)
                } else if isTaking {
                    let short = audience.text(nutrient.fineStep)
                    return add(.fine, step(short.isEmpty ? tr("Fits what you take") : short), tr("\(result) You take \(names).\(old) \(audience.text(nutrient.fine))"), marker: id)
                } else if nutrient.id == "b12", profile.eating == .vegan {
                    return add(.consider, step(tr("You still need it on a vegan diet")), tr("\(result) But the stores run down slowly, and everyone who eats vegan needs a supplement or enough foods with it added."), steps: guide?.steps ?? [], marker: id)
                } else if nutrient.id == "iron", sideThen("hemoglobin") == .low {
                    return add(.unseen, step(tr("Find the cause before taking iron")), tr("\(result) But hemoglobin was low, so ask your doctor to look for the cause before you take iron."), marker: id)
                } else if nutrient.id == "iron", point.evaluation.value < 30 {
                    return add(.unseen, step(tr("Low-normal stores")), tr("\(result) That is low-normal. Many doctors see low iron stores below 30 µg/L, so ask your doctor if you are tired or losing hair."), marker: id)
                } else if !factors.isEmpty {
                    // In range, but there is still a reason to think about it.
                    return add(.consider, step(tr("See what applies to you")), "\(result)\(old)", marker: id)
                } else {
                    return add(.notNeeded, step(tr("No reason to take it now")), "\(result)\(old)", marker: id)
                }
            }
            return nil
        }
    }

    /// Things that do not fit a pregnancy or an illness the person has entered.
    private static func personalCautions(takes: (String) -> Bool, profile: Profile) -> [IntakeAdvice] {
        var found: [IntakeAdvice] = []
        func add(_ id: String, _ title: String, _ text: String) {
            found.append(IntakeAdvice(id: "caution_\(id)", title: title, basis: .person, verdict: .caution, text: text))
        }
        if profile.expects {
            if takes("ace") { add("pregnant_ace", tr("Blood pressure medicine in pregnancy"), tr("ACE inhibitors and sartans can harm the baby. Contact your doctor today about another medicine. Do not stop on your own.")) }
            if takes("statin") { add("pregnant_statin", tr("Statin in pregnancy"), tr("Statins are usually not taken in pregnancy. Contact your doctor soon and ask what to do.")) }
            if takes("nsaid") { add("pregnant_nsaid", tr("Painkiller in pregnancy"), tr("Ibuprofen, diclofenac and similar painkillers can harm the baby, above all in the second half of pregnancy. Ask your doctor or midwife before you take another one.")) }
            add("pregnant", tr("Supplements in pregnancy"), tr("Your needs are different now, so Vialog makes no other suggestions. Ask your doctor or midwife about folic acid, iodine, iron\(profile.eating == .vegan ? tr(", vitamin B12, vitamin D and omega-3, and tell them that you eat vegan") : tr(" and vitamin D"))."))
        }
        if profile.has(.hemochromatosis), takes("iron") || takes("vitamin_c") || takes("multivitamin") {
            add("hemochromatosis", tr("Hemochromatosis and supplements"), tr("Iron adds to the iron stored in your body, and vitamin C makes you absorb more of it. A multivitamin can contain both. Ask your doctor now whether to go on."))
        }
        if profile.has(.kidney), takes("potassium") || takes("magnesium") {
            add("kidney_minerals", tr("Kidney disease and minerals"), tr("Potassium and magnesium can build up when the kidneys are weak, and that can be dangerous. Ask your doctor now whether to go on."))
        }
        if profile.has(.kidney), takes("nsaid") {
            add("kidney_nsaid", tr("Kidney disease and painkillers"), tr("Ibuprofen, diclofenac and similar painkillers can harm the kidneys further. Ask your doctor or pharmacist for another painkiller."))
        }
        if profile.has(.hypothyroid) || profile.has(.hyperthyroid), takes("iodine") {
            add("thyroid_iodine", tr("Thyroid illness and iodine"), tr("Extra iodine can make some thyroid illnesses worse. Ask your doctor whether you should take it."))
        }
        return found
    }

    /// Things that do not go well together, and values that speak against something taken.
    private static func cautions(takes: (String) -> Bool, side: (String) -> RangeStatus?, points: [String: HistoryPoint], isSparing: Bool) -> [IntakeAdvice] {
        var found: [IntakeAdvice] = []
        func add(_ id: String, _ title: String, _ text: String, marker: String? = nil) {
            found.append(IntakeAdvice(id: "caution_\(id)", title: title, basis: marker != nil ? .results : .intakes, verdict: .caution, text: text, markerID: marker))
        }
        let thinners = ["blood_thinner", "doac", "heparin", "antiplatelet"].contains(where: takes)
        let pressure = ["ace", "diuretic"].contains(where: takes)

        if side("potassium") == .high, takes("potassium") || takes("ace") || isSparing {
            add("potassium_high", tr("High potassium"), points["potassium"].flatMap { Warning.text(for: $0) }
                ?? tr("Potassium was above its range, and something you take can raise it. Contact your doctor soon. Do not change a medicine on your own."), marker: "potassium")
        } else if takes("potassium"), pressure {
            add("potassium_pressure", tr("Potassium and blood pressure medicine"), tr("Together they can raise potassium to a dangerous level. Ask your doctor or pharmacist now, unless they already agreed to it."))
        }
        if side("calcium") == .high, takes("vitamin_d") || takes("calcium") {
            add("calcium_high", tr("High calcium"), points["calcium"].flatMap { Warning.text(for: $0) }
                ?? tr("Calcium was above its range, and vitamin D and calcium supplements can raise it. Contact your doctor soon and ask whether to pause them."), marker: "calcium")
        }
        if takes("vitamin_k"), takes("blood_thinner") {
            add("vitamin_k", tr("Vitamin K and your blood thinner"), tr("Vitamin K works against warfarin and phenprocoumon. Contact your doctor before you start, stop or change it, because your INR can shift."))
        }
        if takes("nsaid"), thinners {
            add("nsaid_thinner", tr("Painkiller and blood thinner"), tr("Ibuprofen, diclofenac and similar painkillers raise the risk of bleeding with a blood thinner. Ask your doctor or pharmacist today. Do not stop the blood thinner on your own."))
        }
        if takes("nsaid"), pressure {
            add("nsaid_pressure", tr("Painkiller and blood pressure medicine"), tr("Taken together often, they can strain the kidneys. Ask your doctor or pharmacist about another painkiller."))
        }
        if takes("omega3"), thinners {
            add("omega3_thinner", tr("Omega-3 and blood thinner"), tr("High doses of omega-3 may add to the risk of bleeding. Tell your doctor that you take both."))
        }
        if takes("folic_acid"), !takes("b12"), !takes("b_complex"), !takes("multivitamin"), points["b12"] == nil && points["holotc"] == nil || side("b12") == .low || side("holotc") == .low {
            add("folic_b12", tr("Folic acid without vitamin B12"), tr("Folic acid can hide a lack of vitamin B12 while nerves are harmed. Ask your doctor to check vitamin B12."))
        }
        if takes("iodine"), ["tsh", "ft4", "ft3"].contains(where: { side($0) != nil }) || ["tpo", "tgab", "trab"].contains(where: { side($0) == .high }) {
            add("iodine_thyroid", tr("Iodine and your thyroid"), tr("A thyroid value was outside its range. Iodine can make some thyroid conditions worse, so ask your doctor whether you should take it."), marker: "tsh")
        }
        if takes("zinc"), side("copper") == .low {
            add("zinc_copper", tr("Zinc and low copper"), tr("Copper was low, and zinc can cause that. Ask your doctor whether to pause the zinc."), marker: "copper")
        }
        if takes("biotin") {
            add("biotin", tr("Biotin before a blood test"), tr("High doses can make thyroid, heart and vitamin results wrong. Tell the lab, and ask how long before the test to pause it."))
        }
        let minerals = ["iron", "calcium", "magnesium", "zinc", "multivitamin"].filter(takes)
        if takes("thyroxine"), !minerals.isEmpty {
            add("thyroxine", tr("Thyroid tablet and minerals"), tr("Iron, calcium, magnesium and zinc keep the thyroid tablet from being absorbed. Take them at least four hours apart."))
        }
        if takes("iron"), takes("calcium") {
            add("iron_calcium", tr("Iron and calcium"), tr("Calcium makes iron harder to absorb. Take them at different times of the day."))
        }
        return found
    }
}
