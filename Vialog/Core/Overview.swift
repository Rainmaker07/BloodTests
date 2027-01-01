import Foundation

/// Reads the latest results together. Fixed rules for well-known combinations, never a diagnosis.
struct Overview {
    let title: String
    let text: String
    let urgent: [Assessment]
    /// Several results that fit together.
    let patterns: [Assessment]
    /// Results that need a look and belong to no combination.
    let others: [Assessment]
    let goodSystems: [BodySystem]
    let note: String
    /// Nutrients that are harder to get on this person's diet. Low ones first, then those without a result.
    let diet: [DietItem]

    struct DietItem: Identifiable, Hashable {
        enum State: Int { case low, untested, fine, notMeasured }
        let guide: DietGuide
        let state: State
        /// The markers that are low.
        let low: [String]
        var id: String { guide.id }

        var label: String {
            switch state {
            case .low: return tr("Low: \(low.joined(separator: ", "))")
            case .untested: return tr("No recent result")
            case .fine: return tr("Your result is in range")
            case .notMeasured: return tr("Not shown by a usual blood test")
            }
        }
    }

    /// Older results say little about today.
    static let maximumAge = 365
    /// Results are only read together if they are from about the same time.
    static let maximumGap = 92

    /// Without results that are more than a year older than the newest test.
    static func recent(_ latest: [HistoryPoint]) -> [HistoryPoint] {
        guard let newest = latest.map(\.test.date).max() else { return [] }
        return latest.filter { days(from: $0.test.date, to: newest) <= maximumAge }
    }

    /// `latest` holds the newest result of every marker. Nil without any result to rate.
    static func of(_ latest: [HistoryPoint], profile: Profile, today: Date = .now) -> Overview? {
        guard let newest = latest.map(\.test.date).max() else { return nil }
        let recent = Self.recent(latest)
        let isOld = days(from: newest, to: today) > maximumAge
        let rated = recent.filter { $0.evaluation.status != .unknown }
        guard !rated.isEmpty else { return nil }
        let age = profile.age(on: newest)
        let concerns = recent.filter { Assessment.concern($0, age: age) != nil }
        let isPregnant = profile.expects || recent.contains { $0.test.isPregnant == true }
        let patterns = age >= 18 && !isPregnant ? Patterns(recent, profile: profile).all : []
        let covered = Set(patterns.flatMap(\.markerIDs))
        let assessed = concerns.map { Assessment.named($0, profile: profile) }
        let urgent = isOld ? [] : recent.filter { Warning.text(for: $0) != nil }.map { Assessment.named($0, profile: profile) }
        let urgentIDs = Set(urgent.map(\.id))
        let good = rated.count - rated.filter { $0.evaluation.status.isOutside }.count

        let title: String
        if !urgent.isEmpty { title = tr("Please contact a doctor") }
        else if concerns.isEmpty { title = tr("Everything is in range") }
        else if good * 4 >= rated.count * 3 { title = tr("Mostly in range") }
        else { title = tr("Several results need a look") }

        var text = tr("\(good) of \(rated.count) rated results are in range.")
        if let first = patterns.first {
            text += patterns.count == 1 ? tr(" One group of results fits together: \(first.title.asNoun).") : tr(" \(patterns.count) groups of results fit together.")
        }
        var notes: [String] = []
        if concerns.contains(where: { !urgentIDs.contains($0.marker.id) }), rated.count >= 10 {
            notes.append(tr("Ranges are set so that about 1 in 20 healthy people falls outside. With many tests, one or two values slightly outside are common."))
        }
        if concerns.isEmpty { notes.append(tr("Normal results do not rule out every illness. See a doctor if you have symptoms.")) }
        if isOld { notes.append(tr("Your newest test is more than a year old, so things may have changed. Ask your doctor for a new one.")) }
        let left = latest.count - recent.count
        if left > 0 { notes.append(tr("\(left) \(left == 1 ? tr("result was") : tr("results were")) left out because \(left == 1 ? tr("it is") : tr("they are")) more than a year older than your newest test.")) }
        if isPregnant { notes.append(tr("Many values change in pregnancy, so results are not read together here. Go through them with your doctor or midwife.")) }
        if age < 18 { notes.append(tr("Children and teenagers need different ranges and advice, so results are not read together here.")) }

        let concernIDs = Set(concerns.map(\.marker.id))
        let goodSystems = BodySystem.allCases.filter { system in
            let points = rated.filter { $0.marker.system == system }
            return !points.isEmpty && !points.contains { concernIDs.contains($0.marker.id) }
        }
        return Overview(title: title, text: text, urgent: urgent, patterns: patterns,
                        others: assessed.filter { !covered.contains($0.id) && !urgentIDs.contains($0.id) },
                        goodSystems: goodSystems, note: notes.joined(separator: " "),
                        diet: age >= 18 && !isPregnant ? dietItems(recent, profile: profile) : [])
    }

    private static func dietItems(_ recent: [HistoryPoint], profile: Profile) -> [DietItem] {
        let items = DietGuide.all(for: profile.audience).compactMap { guide -> DietItem? in
            guard !profile.skips(guide) else { return nil }
            guard !guide.markerIDs.isEmpty else { return DietItem(guide: guide, state: .notMeasured, low: []) }
            let points = recent.filter { guide.markerIDs.contains($0.marker.id) && $0.evaluation.status != .unknown }
            let low = points.filter { $0.evaluation.status == .low }.map(\.marker.name)
            if !low.isEmpty { return DietItem(guide: guide, state: .low, low: low) }
            // Someone with a high value should not be told to take more.
            if points.contains(where: { $0.evaluation.status == .high }) { return nil }
            return DietItem(guide: guide, state: points.isEmpty ? .untested : .fine, low: [])
        }
        // Keeps the order of the file within each group.
        return items.enumerated().sorted { ($0.element.state.rawValue, $0.offset) < ($1.element.state.rawValue, $1.offset) }.map(\.element)
    }

    /// Advice only rests on results that are at most a year old on that day.
    static func isRecent(_ point: HistoryPoint, on day: Date) -> Bool {
        day.timeIntervalSince(point.test.date) <= Double(maximumAge) * 86_400
    }

    static func days(from start: Date, to end: Date) -> Int { Int(abs(end.timeIntervalSince(start)) / 86400) }
}

extension Assessment {
    /// Titled "Ferritin: low", for lists.
    static func named(_ point: HistoryPoint, profile: Profile) -> Assessment {
        let one = of(point, previous: nil, profile: profile)
        return Assessment(id: one.id, title: "\(point.marker.name): \(one.title.asNoun)", text: one.text, steps: one.steps, links: one.links,
                          warning: one.warning, markerIDs: one.markerIDs, dietNote: one.dietNote, dietSteps: one.dietSteps, factors: one.factors)
    }
}

private struct Patterns {
    private let points: [String: HistoryPoint]
    private let profile: Profile
    private let audience: Audience

    init(_ latest: [HistoryPoint], profile: Profile) {
        points = Dictionary(latest.map { ($0.marker.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.profile = profile
        audience = profile.audience
    }

    var all: [Assessment] {
        [ironDeficiency, hiddenIronDeficiency, largeRedCells, bloodCounts, sugar, metabolic, cholesterol, thyroid, liver, muscle, gilbert,
         kidneys, clotting, calcium, inflammation].compactMap { $0 }
    }

    // MARK: Helpers

    private func status(_ id: String) -> RangeStatus? { points[id]?.evaluation.status }
    private func isLow(_ id: String) -> Bool { status(id) == .low }
    private func isHigh(_ id: String) -> Bool { status(id) == .high }
    private func isNormal(_ id: String) -> Bool { status(id) == .normal }
    private func amount(_ id: String) -> Double? {
        guard let evaluation = points[id]?.evaluation, !evaluation.isWordOnly else { return nil }
        return evaluation.value
    }

    /// Nil unless the results are from about the same time.
    private func make(_ id: String, _ title: String, _ text: String, markers: [String], steps: [String], links: [String]) -> Assessment? {
        let dates = markers.compactMap { points[$0]?.test.date }
        guard dates.count == markers.count, let first = dates.min(), let last = dates.max(),
              Overview.days(from: first, to: last) <= Overview.maximumGap else { return nil }
        return Assessment(id: "pattern-\(id)", title: title, text: audience.text(text), steps: steps.map(audience.text).filter { !$0.isEmpty }, links: links.compactMap { AdviceLink.all[$0] }, markerIDs: markers,
                          dietNote: markers.lazy.compactMap { isLow($0) ? DietGuide.about($0, for: audience).flatMap { profile.skips($0) ? nil : $0.text } : nil }.first)
    }

    private func steps(_ id: String, _ side: RangeStatus) -> [String] {
        if side == .low, profile.has(.hemochromatosis), Advice.ironMarkers.contains(id) { return [Advice.ironOverloadStep] }
        return Advice.of(id, side, for: audience)?.steps ?? []
    }

    // MARK: Blood

    private var ironDeficiency: Assessment? {
        guard isLow("ferritin") else { return nil }
        let small = ["mcv", "mch"].filter(isLow)
        let others = ["iron", "tsat"].filter(isLow) + ["transferrin", "tibc", "rdw"].filter(isHigh)
        if isLow("hemoglobin") {
            return make("iron", tr("Low iron stores and low hemoglobin"),
                        tr("Low ferritin together with low hemoglobin fits anemia from lack of iron. The cause matters as much as the treatment: it can be the diet, [f:heavy periods, ]poor absorption or slow blood loss."),
                        markers: ["ferritin", "hemoglobin"] + small + others, steps: steps("ferritin", .low), links: ["iron"])
        }
        guard !(small + others).isEmpty else { return nil }
        return make("iron", tr("Several signs of low iron"),
                    tr("Low ferritin and the other values here fit a lack of iron\(isNormal("hemoglobin") ? tr(", while your hemoglobin is still normal") : "")."),
                    markers: ["ferritin"] + small + others, steps: steps("ferritin", .low), links: ["iron"])
    }

    /// Inflammation raises ferritin, so a normal value can hide low stores.
    private var hiddenIronDeficiency: Assessment? {
        guard isLow("tsat"), isHigh("crp"), let ferritin = amount("ferritin"), ferritin < 100, !isLow("ferritin") else { return nil }
        return make("hidden-iron", tr("Low iron may be hidden by inflammation"),
                    tr("Your ferritin is not low, but inflammation pushes it up. Low transferrin saturation with raised CRP means a lack of iron is still possible."),
                    markers: ["tsat", "ferritin", "crp"],
                    steps: [tr("Ask your doctor to look at ferritin again once CRP is normal"), tr("Do not take iron only because of this result")], links: ["iron"])
    }

    private var largeRedCells: Assessment? {
        guard isHigh("mcv") else { return nil }
        let missing = ["b12", "holotc", "folate"].filter(isLow)
        guard let first = missing.first else { return nil }
        let isFolateOnly = first == "folate"
        return make("b12", tr("Large red cells and low \(isFolateOnly ? tr("folate") : missing.contains("folate") ? tr("vitamin B12 and folate") : tr("vitamin B12"))"),
                    tr("These results fit together: without enough vitamin B12 or folate, red cells grow larger than usual."),
                    markers: ["mcv"] + missing + ["hemoglobin"].filter(isLow), steps: steps(first, .low), links: [isFolateOnly ? "folate" : "b12"])
    }

    private var bloodCounts: Assessment? {
        let low = ["hemoglobin", "platelets"].filter(isLow) + (isLow("neutrophils") ? ["neutrophils"] : isLow("wbc") ? ["wbc"] : [])
        guard low.count >= 2 else { return nil }
        return make("counts", tr("More than one type of blood cell is low"),
                    tr("Virus infections, medicines, low vitamin B12 or folate, alcohol and liver or bone marrow conditions can lower several blood cells at once. This should be checked even if you feel well."),
                    markers: low,
                    steps: [tr("See your doctor within the next days for a repeat blood count"), tr("Get medical help the same day if you have a fever, unusual bruises or bleeding")], links: ["labs"])
    }

    // MARK: Sugar and heart

    private var sugar: Assessment? {
        guard let hba1c = points["hba1c"], let glucose = points["glucose"],
              let first = SugarBand.of(hba1c), let second = SugarBand.of(glucose) else { return nil }
        let both = first == .diabetes && second == .diabetes
        return make("sugar", tr("Raised blood sugar in two tests"),
                    both ? tr("HbA1c and fasting glucose are both in the range used to diagnose diabetes. Please see your doctor soon. If you already have diabetes, talk about your goals and treatment.")
                        : tr("HbA1c and fasting glucose are both above the American Diabetes Association's normal limits. At least one is in the prediabetes range. This can often be turned around."),
                    markers: ["hba1c", "glucose"], steps: steps("hba1c", .high), links: ["sugar", "diagnosis"])
    }

    /// Three of the five signs of metabolic syndrome are blood values.
    private var metabolic: Assessment? {
        var signs: [(id: String, name: String)] = []
        // After eating, triglycerides count from a higher limit.
        if let value = amount("triglycerides"), value >= (points["triglycerides"]?.test.fasting == true ? 150 : 175) { signs.append(("triglycerides", tr("raised triglycerides"))) }
        if let value = amount("hdl"), value < (audience.sex == .male ? 40 : 50) { signs.append(("hdl", tr("low HDL cholesterol"))) }
        if let value = amount("glucose"), points["glucose"]?.test.fasting == true, value >= 100 { signs.append(("glucose", tr("raised fasting sugar"))) }
        guard signs.count >= 2 else { return nil }
        let names = signs.map(\.name).joined(separator: signs.count == 2 ? tr(" and ") : ", ")
        let isDiabetic = profile.has(.diabetes1) || profile.has(.diabetes2)
        let risk = isDiabetic ? tr("This raises the risk of heart disease.") : tr("This raises the risk of diabetes and heart disease.")
        return make("metabolic", tr("Signs of a strained metabolism"),
                    tr("You have \(names). These are \(signs.count) of the 5 signs of metabolic syndrome. Doctors call it that when at least 3 of the 5 are present.") + " " + risk + " " + tr("The other signs include waist size and blood pressure."),
                    markers: signs.map(\.id),
                    steps: [tr("Have your blood pressure and waist measured"), tr("Aim for at least 150 minutes of activity a week, such as brisk walking"), tr("If you are overweight, losing 5 to 7 percent of your weight helps with all of these"),
                            tr("Cut down on sugar, sweet drinks, white flour and alcohol"), tr("Ask your doctor about your risk of heart disease and diabetes")], links: ["sugar", "cholesterol"])
    }

    private var cholesterol: Assessment? {
        let high = ["ldl", "nonhdl", "apob", "cholesterol"].filter(isHigh)
        guard high.count >= 2, high != ["nonhdl", "cholesterol"] || !isNormal("ldl") else { return nil }
        var text = tr("These values measure much the same thing: how much cholesterol is carried into the artery walls. Lowering it lowers the risk of heart attack and stroke. The right goal depends on your overall risk.")
        if let ldl = amount("ldl"), ldl >= 190 { text += tr(" An LDL of 190 mg/dL (4.9 mmol/L) or more is often inherited, so ask your doctor about this and about testing close relatives.") }
        if isHigh("tsh") { text += tr(" An underactive thyroid can raise cholesterol, and your TSH is high too.") }
        return make("cholesterol", tr("Raised cholesterol"), text, markers: high, steps: steps("ldl", .high), links: ["cholesterol"])
    }

    // MARK: Thyroid

    private var thyroid: Assessment? {
        let hormones = ["ft4", "ft3"]
        let antibodies = ["tpo", "tgab"].filter(isHigh)
        if isHigh("tsh") {
            if isLow("ft4") {
                return make("thyroid", tr("Signs of an underactive thyroid"), tr("High TSH with low free T4 fits an underactive thyroid. It can usually be treated well with tablets."),
                            markers: ["tsh", "ft4"] + antibodies, steps: [tr("See your doctor soon to talk about treatment")] + steps("tsh", .high).dropFirst(), links: ["thyroid"])
            }
            if isNormal("ft4") {
                return make("thyroid", tr("TSH is high, but free T4 is normal"), tr("This is called a mild or subclinical underactive thyroid. It often returns to normal, and not everyone needs treatment.\(antibodies.isEmpty ? "" : tr(" Your raised thyroid antibodies make it more likely to stay."))"),
                            markers: ["tsh", "ft4"] + antibodies, steps: steps("tsh", .high), links: ["thyroid"])
            }
        }
        if isLow("tsh") {
            let high = hormones.filter(isHigh)
            if !high.isEmpty {
                return make("thyroid", tr("Signs of an overactive thyroid"), tr("Low TSH with high thyroid hormone fits an overactive thyroid or too high a dose of thyroid tablets. Biotin supplements can cause the same picture by disturbing the test."),
                            markers: ["tsh"] + high + ["trab"].filter(isHigh), steps: [tr("See your doctor soon")] + steps("tsh", .low), links: ["thyroid"])
            }
            if isNormal("ft4") {
                return make("thyroid", tr("TSH is low, but free T4 is normal"), tr("This can be a mild overactive thyroid, too high a dose of thyroid tablets or a passing change, for example during illness[f: or pregnancy]."),
                            markers: ["tsh", "ft4"], steps: steps("tsh", .low), links: ["thyroid"])
            }
        }
        return nil
    }

    // MARK: Liver, muscle and kidneys

    private var isFromMuscle: Bool { isHigh("ast") && isHigh("ck") && !isHigh("ggt") }

    private var liver: Assessment? {
        let high = ["alt", "ast", "ggt", "alp", "bilirubin"].filter(isHigh)
        guard high.count >= 2, !isFromMuscle else { return nil }
        var text = tr("More than one liver value is raised, which makes a passing cause less likely than with a single one. Fatty liver, alcohol, medicines and virus infections are common reasons.")
        if high.contains("ggt"), high.contains("alp") { text += tr(" GGT and ALP together can point to the bile ducts.") }
        let isWeak = ["albumin", "quick", "cholinesterase"].contains(where: isLow) || isHigh("inr") || isHigh("pt")
        if isWeak { text += tr(" Another of your values can also change when the liver works less well, so please have this checked soon.") }
        return make("liver", tr("Several raised liver values"), text, markers: high, steps: steps("alt", .high), links: ["liver"])
    }

    private var muscle: Assessment? {
        guard isFromMuscle else { return nil }
        return make("muscle", tr("Raised muscle values"), tr("AST and CK are raised while GGT is not. AST also comes from muscle, so hard exercise or a muscle problem may explain this better than the liver."),
                    markers: ["ast", "ck"] + ["alt"].filter(isHigh), steps: steps("ck", .high), links: ["labs"])
    }

    private var gilbert: Assessment? {
        guard isHigh("bilirubin"), isNormal("alt"), isNormal("alp") || isNormal("ggt"), isNormal("hemoglobin"), !isHigh("bilirubin_direct"),
              let value = amount("bilirubin"), value < 4 else { return nil }
        return make("gilbert", tr("Only bilirubin is raised"), tr("With normal liver values and normal hemoglobin, this is often Gilbert syndrome, a harmless inherited trait. It shows more after fasting, illness or hard exercise."),
                    markers: ["bilirubin", "alt", "hemoglobin"] + ["bilirubin_indirect"].filter(isHigh), steps: [tr("Ask your doctor to confirm it once"), tr("Get medical help quickly if your skin or eyes turn clearly yellow, your urine is dark or you have a fever")], links: ["liver"])
    }

    private var kidneys: Assessment? {
        let others = ["creatinine", "cystatin_c", "urea", "bun", "potassium", "phosphate"].filter(isHigh)
        if isLow("egfr"), !others.isEmpty {
            return make("kidneys", tr("Several kidney values are outside"), tr("These results fit kidneys that filter less than usual. It can be passing, for example after drinking too little. Kidney disease means it lasts for more than three months."),
                        markers: ["egfr"] + others, steps: steps("egfr", .low), links: ["labs"])
        }
        if isHigh("creatinine"), isNormal("egfr") {
            return make("kidneys", tr("Creatinine is high, but eGFR is in range"), tr("The estimated filter rate is still in range. A lot of muscle, [meat:a large meat meal, ]creatine supplements or hard exercise can explain this."),
                        markers: ["creatinine", "egfr"], steps: steps("creatinine", .high), links: ["labs"])
        }
        return nil
    }

    // MARK: Clotting, minerals and inflammation

    private var clotting: Assessment? {
        let second = ["pt"].filter(isHigh) + ["quick"].filter(isLow) + ["inr"].filter(isHigh)
        guard isHigh("aptt"), !second.isEmpty else { return nil }
        var text = tr("Both main clotting tests take longer than usual. Common reasons are blood thinners, low vitamin K and liver disease. A tube that was not filled fully can cause it too. A repeat test shows whether it lasts.")
        if isNormal("inr") { text += tr(" Your INR is still in range, which speaks for a small difference.") }
        if ["albumin", "platelets"].contains(where: isLow) || ["alt", "ast", "bilirubin"].contains(where: isHigh) {
            text += tr(" Some of your other results can also be linked to the liver, so ask about it.")
        }
        return make("clotting", tr("Two clotting tests are prolonged"), text, markers: ["aptt"] + second, steps: steps("aptt", .high), links: ["clotting"])
    }

    private var calcium: Assessment? {
        if isHigh("calcium"), let pth = status("pth"), pth == .high || pth == .normal {
            return make("calcium", tr("High calcium, and parathyroid hormone is not low"), tr("Normally this hormone drops when calcium is high. That it did not can point to an overactive parathyroid gland, which can be treated."),
                        markers: ["calcium", "pth"], steps: steps("calcium", .high), links: ["labs"])
        }
        if isHigh("calcium"), isHigh("vitamin_d") {
            return make("calcium", tr("High calcium and high vitamin D"), tr("Too much vitamin D from supplements can raise calcium. Please have this checked soon."),
                        markers: ["calcium", "vitamin_d"], steps: steps("vitamin_d", .high), links: ["vitamin_d"])
        }
        if isLow("vitamin_d"), isHigh("pth") || isLow("calcium") {
            return make("calcium", tr("Low vitamin D affects other values"), tr("When vitamin D is low, calcium can fall and parathyroid hormone rises to make up for it. Over years this can weaken bones."),
                        markers: ["vitamin_d"] + ["pth"].filter(isHigh) + ["calcium"].filter(isLow), steps: steps("vitamin_d", .low), links: ["vitamin_d"])
        }
        return nil
    }

    private var inflammation: Assessment? {
        let markers = (isHigh("crp") ? ["crp"] : ["hscrp"].filter(isHigh)) + ["esr", "wbc", "neutrophils"].filter(isHigh)
        guard markers.count >= 2, isHigh("crp") || isHigh("hscrp") else { return nil }
        let ferritin = isHigh("ferritin") ? tr(" It can also explain your raised ferritin.") : ""
        return make("inflammation", tr("Signs of inflammation"), tr("Several values show that your body is reacting to something, most often an infection.\(ferritin)"),
                    markers: markers + ["ferritin"].filter(isHigh), steps: steps("crp", .high), links: ["labs"])
    }
}
