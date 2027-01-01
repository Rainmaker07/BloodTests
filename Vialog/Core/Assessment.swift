import Foundation

struct AdviceLink: Hashable {
    let title: String
    let url: URL

    init(_ title: String, _ url: String) {
        self.title = title
        self.url = URL(string: url)!
    }

    /// Opened in Safari when tapped. The app itself loads nothing.
    static let all: [String: AdviceLink] = [
        "labs": AdviceLink("MedlinePlus: understand your lab results", "https://medlineplus.gov/lab-tests/how-to-understand-your-lab-results/"),
        "iron": AdviceLink("NHS: iron deficiency anaemia", "https://www.nhs.uk/conditions/iron-deficiency-anaemia/"),
        "cholesterol": AdviceLink("NHS: lower your cholesterol", "https://www.nhs.uk/conditions/high-cholesterol/how-to-lower-your-cholesterol/"),
        "sugar": AdviceLink("CDC: prevent type 2 diabetes", "https://www.cdc.gov/diabetes/prevention-type-2/prediabetes-prevent-type-2.html"),
        "diagnosis": AdviceLink("ADA: diabetes diagnosis", "https://diabetes.org/about-diabetes/diagnosis"),
        "b12": AdviceLink("NIH: vitamin B12", "https://ods.od.nih.gov/factsheets/VitaminB12-Consumer/"),
        "folate": AdviceLink("NIH: folate", "https://ods.od.nih.gov/factsheets/Folate-Consumer/"),
        "vegan": AdviceLink("NHS: the vegan diet", "https://www.nhs.uk/live-well/eat-well/how-to-eat-a-balanced-diet/the-vegan-diet/"),
        "vegan_supplements": AdviceLink("Vegan Society: supplements", "https://www.vegansociety.com/node/129421"),
        "vitamin_d": AdviceLink("NIH: vitamin D", "https://ods.od.nih.gov/factsheets/VitaminD-Consumer/"),
        "potassium": AdviceLink("NIH: potassium", "https://ods.od.nih.gov/pdf/factsheets/Potassium-Consumer.pdf"),
        "uric": AdviceLink("Mayo Clinic: gout diet", "https://www.mayoclinic.org/healthy-lifestyle/nutrition-and-healthy-eating/in-depth/gout-diet/art-20048524"),
        "liver": AdviceLink("MSD Manual: fatty liver", "https://www.msdmanuals.com/professional/hepatic-and-biliary-disorders/approach-to-the-patient-with-liver-disease/metabolic-dysfunction-associated-steatotic-liver-disease-masld"),
        "thyroid": AdviceLink("MedlinePlus: thyroid diseases", "https://medlineplus.gov/thyroiddiseases.html"),
        "clotting": AdviceLink("MSD Manual: clotting disorders", "https://www.msdmanuals.com/professional/hematology-and-oncology/coagulation-disorders/overview-of-coagulation-disorders"),
        "ranges": AdviceLink("MSD Manual: lab ranges", "https://www.msdmanuals.com/professional/resources/normal-laboratory-values/laboratory-reference-ranges")
    ]
}

/// What a low or high value can mean and what usually helps. The texts are in advice.txt.
struct Advice: Hashable {
    let meaning: String
    let steps: [String]
    let link: AdviceLink

    /// As written in the file, with the parts for every sex and diet.
    struct Entry: Hashable {
        let meaning: String
        let steps: String
        let link: AdviceLink

        func advice(for audience: Audience) -> Advice {
            Advice(meaning: audience.text(meaning), steps: audience.steps(steps), link: link)
        }
    }

    static let entries: [String: Entry] = {
        var entries: [String: Entry] = [:]
        for line in Catalog.lines(of: "advice") {
            for (key, entry) in parseLine(line) ?? [] { entries[key] = entry }
        }
        return entries
    }()

    /// marker ids | low or high | meaning | steps | link
    static func parseLine(_ line: String) -> [(key: String, entry: Entry)]? {
        let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 5, let side = RangeStatus(rawValue: fields[1]), side.isOutside,
              !fields[2].isEmpty, !fields[3].isEmpty, let link = AdviceLink.all[fields[4]] else { return nil }
        let entry = Entry(meaning: fields[2], steps: fields[3], link: link)
        return fields[0].components(separatedBy: ",").map { (key: key($0, side), entry: entry) }
    }

    /// Low values of these lead to tips about iron, which do not fit iron overload.
    static let ironMarkers: Set<String> = ["ferritin", "iron", "tsat", "hemoglobin", "hematocrit", "rbc", "mcv", "mch", "mchc"]
    static var ironOverloadStep: String { tr("You entered hemochromatosis, so ask your doctor before you eat more iron, add vitamin C or take iron") }

    static func of(_ markerID: String, _ side: RangeStatus, for audience: Audience) -> Advice? {
        entries[key(markerID, side)]?.advice(for: audience)
    }

    private static func key(_ markerID: String, _ side: RangeStatus) -> String { "\(markerID) \(side.rawValue)" }
}

/// General information about one result or a group of results. Fixed texts chosen by rules, never a diagnosis.
struct Assessment: Identifiable, Hashable {
    let id: String
    let title: String
    let text: String
    var steps: [String] = []
    var links: [AdviceLink] = []
    /// Set for values far enough out that a doctor should be asked quickly.
    var warning: String?
    /// The markers this is about.
    var markerIDs: [String] = []
    /// Set if the person's diet makes this nutrient harder to get.
    var dietNote: String?
    /// How to get enough of it. Empty if the steps above already say so.
    var dietSteps: [String] = []
    /// What sex, age or background change about this result.
    var factors: [PersonalFactor] = []

    static func disclaimer(for audience: Audience) -> String {
        audience.text(tr("This is general information, not medical advice or a diagnosis. Vialog does not know your symptoms, medicines[f:, medical history or whether you are pregnant][m: or medical history]. Talk to your doctor before you act on it, and never stop a medicine on your own."))
    }

    // MARK: One marker

    static func of(_ point: HistoryPoint, previous: HistoryPoint?, profile: Profile) -> Assessment {
        let age = profile.age(on: point.test.date)
        var assessment = general(point, previous: previous, profile: profile)
        if point.test.isPregnant != true { assessment.factors = PersonalFactor.of([point.marker.id], status: concern(point, age: age) ?? point.evaluation.status, profile: profile, age: age) }
        return assessment
    }

    private static func general(_ point: HistoryPoint, previous: HistoryPoint?, profile: Profile) -> Assessment {
        let id = point.marker.id
        let evaluation = point.evaluation
        let warning = Warning.text(for: point)
        let age = profile.age(on: point.test.date)
        guard age >= 18 else {
            return Assessment(id: id, title: evaluation.status.label,
                              text: tr("Children and teenagers need different ranges and advice. Please go through this result with a doctor."),
                              warning: warning, markerIDs: [id])
        }
        if point.test.isPregnant == true {
            return Assessment(id: id, title: evaluation.status.label,
                              text: tr("This test was taken in pregnancy. Many values change then, for example hemoglobin, albumin, alkaline phosphatase, D-dimer, cholesterol and white cells, so the usual ranges and advice do not fit. Please go through this result with your doctor or midwife."),
                              links: [AdviceLink("Review: lab values in pregnancy", "https://pmc.ncbi.nlm.nih.gov/articles/PMC6295771/")], warning: warning, markerIDs: [id])
        }
        let side = concern(point, age: age)
        // A high value needs no advice on getting more.
        let guide = side == .high || point.evaluation.status == .high ? nil : DietGuide.about(id, for: profile.audience).flatMap { profile.skips($0) ? nil : $0 }
        var parts: [String] = []
        if let band = SugarBand.of(point) { parts.append(band.text(isInLabRange: evaluation.status == .normal)) }
        if evaluation.finding == .borderline, evaluation.status == .high {
            parts.append(tr("The result is borderline, so it is neither clearly positive nor clearly negative."))
        }
        let value = evaluation.isWordOnly ? nil : Optional(evaluation.value + 1e-9)
        let isSugar = ["glucose", "glucose_random", "hba1c"].contains(id)
        let notFasting = id == "glucose_random" || (id == "glucose" && !point.test.fasting)
        if evaluation.isKnownDiabetes, isSugar {
            parts.append(tr("With diabetes, compare this with the goal you agreed with your doctor, not with the range for healthy people."))
        } else if notFasting, let value, value >= 200 {
            parts.append(tr("A sugar of 200 mg/dL (11.1 mmol/L) or more after eating is in the range used to diagnose diabetes when there are also symptoms, so see a doctor soon."))
        } else if id == "glucose", notFasting, let value, value >= 100 {
            parts.append(tr("This test is not marked as fasting. If you had not eaten for at least 8 hours, switch on Fasting in the test, because lower limits apply then."))
        }
        if id == "hba1c", side == .high, !evaluation.isKnownDiabetes {
            parts.append(tr("Low iron stores can make HbA1c read higher than it is, so have ferritin checked if in doubt."))
        }
        if side == .high, let value, (id == "lpa" && value <= 125 + 1e-6) || (id == "lpa_mass" && value <= 50 + 1e-6) {
            parts.append(tr("This is in the grey zone, from 75 to 125 nmol/L or 30 to 50 mg/dL, where your other risks decide how much it matters."))
        }
        guard let side else {
            if id == "ferritin", evaluation.status == .normal, let value, value < 30 {
                parts.append(tr("This is within the range but low-normal. Many doctors see low iron stores below 30 µg/L, so ask your doctor if you are tired or losing hair."))
            } else if evaluation.status == .normal {
                parts.append(tr("This result is within the range used here. Nothing needs to change because of this value alone."))
                if ["ldl", "nonhdl", "cholesterol", "apob"].contains(id) {
                    parts.append(tr("With diabetes, heart disease or a high heart risk, your goal can be lower."))
                }
            } else {
                parts.append(tr("There is no range to compare this result with. What it means depends on your situation, so please ask your doctor."))
            }
            if let change = trend(point, previous: previous) { parts.append(change) }
            return Assessment(id: id, title: evaluation.status == .normal ? tr("In range") : tr("No range"), text: parts.joined(separator: " "),
                              links: [guide?.link].compactMap { $0 }, warning: warning, markerIDs: [id],
                              dietNote: guide?.text, dietSteps: guide?.steps ?? [])
        }
        var advice = Advice.of(id, side, for: profile.audience)
        if evaluation.isKnownDiabetes, isSugar, side == .high, let general = advice {
            advice = Advice(meaning: tr("Your blood sugar is above the range for people without diabetes."),
                            steps: [tr("Talk to your doctor if it is above your goal"), tr("Do not change a medicine or insulin dose on your own")], link: general.link)
        }
        if side == .low, profile.has(.hemochromatosis), Advice.ironMarkers.contains(id), let general = advice {
            advice = Advice(meaning: general.meaning, steps: [Advice.ironOverloadStep], link: general.link)
        }
        parts.append(advice?.meaning ?? tr("This result is \(side == .low ? tr("below") : tr("above")) the range used here. Small differences like this often have no meaning. Ask your doctor if it stays that way or you have symptoms."))
        if let change = trend(point, previous: previous) { parts.append(change) }
        var links = [advice?.link].compactMap { $0 }
        if SugarBand.of(point) != nil, let diagnosis = AdviceLink.all["diagnosis"] { links.append(diagnosis) }
        return Assessment(id: id, title: evaluation.status == side ? evaluation.words ?? side.label : tr("Worth a look"), text: parts.joined(separator: " "),
                          steps: advice?.steps ?? [], links: links, warning: warning, markerIDs: [id], dietNote: guide?.text)
    }

    /// Low or high if the result deserves attention. Also true for sugar values a lab still prints as normal.
    static func concern(_ point: HistoryPoint, age: Int) -> RangeStatus? {
        if point.evaluation.status.isOutside { return point.evaluation.status }
        return age >= 18 && SugarBand.of(point) != nil ? .high : nil
    }

    private static func trend(_ point: HistoryPoint, previous: HistoryPoint?) -> String? {
        guard let previous, !point.evaluation.isWordOnly, !previous.evaluation.isWordOnly else { return nil }
        let before = previous.evaluation.status
        let now = point.evaluation.status
        guard before != .unknown, now != .unknown else { return nil }
        if before.isOutside, now == .normal { return tr("Your result before this one was outside its range, so this is an improvement.") }
        if before == .normal, now.isOutside { return tr("Your result before this one was in range, so this is a change.") }
        if before == now, now.isOutside { return tr("Your result before this one was \(now.label.lowercasedFirst) too, so it is worth asking your doctor about it.") }
        return nil
    }
}

/// Sugar limits of the American Diabetes Association for adults.
enum SugarBand {
    case prediabetes, diabetes

    static func of(_ point: HistoryPoint) -> SugarBand? {
        // Pregnancy has its own sugar test and limits.
        guard !point.evaluation.isWordOnly, point.test.isPregnant != true, !point.evaluation.isKnownDiabetes else { return nil }
        let value = point.evaluation.value + 1e-9
        switch point.marker.id {
        case "hba1c": return value >= 6.5 ? .diabetes : value >= 5.7 ? .prediabetes : nil
        case "glucose" where point.test.fasting: return value >= 126 ? .diabetes : value >= 100 ? .prediabetes : nil
        default: return nil
        }
    }

    func text(isInLabRange: Bool) -> String {
        switch self {
        case .prediabetes: return isInLabRange
            ? tr("Your lab counts this as normal, but it is in the range the American Diabetes Association calls prediabetes.")
            : tr("This is in the range the American Diabetes Association calls prediabetes.")
        case .diabetes: return (isInLabRange ? tr("Your lab counts this as normal, but it is in the range used to diagnose diabetes.") : tr("This is in the range used to diagnose diabetes."))
            + tr(" Without clear symptoms, a diagnosis needs a second test. If you already have diabetes, compare it with the goal you agreed with your doctor.")
        }
    }
}

/// Values that should not wait. Deliberately few, in each marker's base unit.
enum Warning {
    private static let limits: [String: (low: Double?, high: Double?)] = [
        "potassium": (2.8, 6), "sodium": (125, 155), "calcium": (1.9, 3), "hemoglobin": (8, nil), "platelets": (50, 1000),
        "neutrophils": (1, nil), "wbc": (1.5, 30), "glucose": (54, 250), "glucose_random": (54, 300), "egfr": (30, nil),
        "triglycerides": (nil, 1000), "inr": (nil, 5), "crp": (nil, 100), "ck": (nil, 5000), "alt": (nil, 500), "ast": (nil, 500),
        "bilirubin": (nil, 5), "magnesium": (0.4, nil), "phosphate": (0.32, nil), "lactate": (nil, 4)
    ]
    /// Any value above the range counts for these.
    private static let alwaysHigh: Set<String> = ["troponin_t", "troponin_i"]

    static func text(for point: HistoryPoint, today: Date = .now) -> String? {
        let id = point.marker.id
        guard !point.evaluation.isWordOnly else { return nil }
        let value = point.evaluation.value
        let limit = limits[id]
        let isFar = limit?.low.map { value < $0 } == true || limit?.high.map { value >= $0 } == true
        guard isFar || (alwaysHigh.contains(id) && point.evaluation.status == .high) else { return nil }
        let age = Overview.days(from: point.test.date, to: today)
        let day = point.test.date.formatted(date: .abbreviated, time: .omitted)
        if age > Overview.maximumAge {
            return tr("This value was far outside the usual range on \(day). That is more than a year ago, so ask your doctor for a new test soon, unless it was checked since then.")
        }
        if age > 30 {
            return tr("This value was far outside the usual range on \(day). First check that it was entered correctly. If nobody has looked at it since then, contact a doctor today. If you feel seriously ill, call 112 (999 in the UK).")
        }
        return tr("This value is far outside the usual range. First check that it was entered correctly. If it is new and nobody has explained it to you, contact a doctor today. If you feel seriously ill, call 112 (999 in the UK).")
    }
}
