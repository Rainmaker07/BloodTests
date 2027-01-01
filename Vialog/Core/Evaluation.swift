import Foundation

enum RangeOrigin {
    case lab, personal, automatic, none
    var label: String {
        switch self {
        case .lab: return tr("From this lab report")
        case .personal: return tr("Your own range")
        case .automatic: return tr("Automatic, typical adult range")
        case .none: return tr("No range set")
        }
    }
}

/// A result converted to its marker's base unit and compared with the range that applies.
struct Evaluation: Hashable {
    let value: Double
    let range: ValueRange?
    let origin: RangeOrigin
    var finding: Finding?
    /// Set when the report gave words but no number.
    var wordStatus: RangeStatus?
    var bound: Bound?
    /// The result in words, or as printed if it is not a plain number.
    var words: String?
    var printed: String?
    /// The person entered diabetes, so the limits that diagnose it say nothing new.
    var isKnownDiabetes = false
    var isWordOnly: Bool { wordStatus != nil }
    var status: RangeStatus { wordStatus ?? range?.status(of: value, bound: bound) ?? .unknown }
    /// "Non-reactive" if the report says so, else "In range" and the like.
    var label: String { words ?? RangeScale(self)?.zone.label ?? status.label }

    func text(in unit: UnitOption) -> String { isWordOnly ? words ?? "" : printed ?? (bound.map { "\($0.rawValue) " } ?? "") + Num.text(unit.fromBase(value)) }

    /// The report's own range wins, then the personal range, then the built-in one.
    static func of(_ result: LabResult, marker: Marker, profile: Profile, date: Date, isPregnant: Bool = false, isFasting: Bool = true) -> Evaluation {
        if result.isWordOnly == true {
            return Evaluation(value: 0, range: nil, origin: .none, finding: result.finding,
                              wordStatus: result.finding?.status(for: marker.id) ?? .unknown, words: result.finding?.label(for: marker.id) ?? result.text)
        }
        var evaluation = byNumber(result, marker: marker, profile: profile, date: date, isPregnant: isPregnant, isFasting: isFasting)
        evaluation.isKnownDiabetes = profile.has(.diabetes1) || profile.has(.diabetes2)
        evaluation.finding = result.finding
        evaluation.bound = result.bound
        evaluation.words = result.finding?.label(for: marker.id)
        evaluation.printed = result.text
        return evaluation
    }

    private static func byNumber(_ result: LabResult, marker: Marker, profile: Profile, date: Date, isPregnant: Bool, isFasting: Bool) -> Evaluation {
        let unit = marker.unit(result.unit) ?? marker.baseUnit
        let value = unit.toBase(result.value)
        if let lab = result.labRange, !lab.isEmpty {
            return Evaluation(value: value, range: lab.map(unit.toBase), origin: .lab)
        }
        if let own = profile.ranges[marker.id], !own.isEmpty {
            return Evaluation(value: value, range: own, origin: .personal)
        }
        // The built-in ranges do not hold in pregnancy, when many values change.
        if isPregnant, marker.system != .custom { return Evaluation(value: value, range: nil, origin: .none) }
        if var auto = marker.automaticRange(sex: profile.sex, age: profile.age(on: date)) {
            // The fasting limit for sugar does not hold after eating.
            if marker.id == "glucose", !isFasting {
                auto = ValueRange(low: auto.low, high: Catalog.byID["glucose_random"]?.automaticRange(sex: profile.sex, age: profile.age(on: date))?.high)
            }
            return Evaluation(value: value, range: auto, origin: .automatic)
        }
        return Evaluation(value: value, range: nil, origin: .none)
    }
}

struct HistoryPoint: Identifiable, Hashable {
    let test: BloodTest
    let result: LabResult
    let marker: Marker
    let evaluation: Evaluation
    var id: String { result.id }
}

/// Values worked out from others in the same test. Never stored.
enum Calculated {
    static func results(for test: BloodTest) -> [LabResult] {
        func base(_ id: String) -> Double? {
            // Nothing exact can be worked out from "< 0.5".
            guard let result = test.results.first(where: { $0.markerID == id }), result.bound == nil, let marker = Catalog.byID[id],
                  let unit = marker.unit(result.unit) else { return nil }
            return unit.toBase(result.value)
        }
        var found: [LabResult] = []
        func add(_ id: String, _ value: Double) {
            guard value.isFinite, value >= 0, !test.results.contains(where: { $0.markerID == id }),
                  let marker = Catalog.byID[id] else { return }
            found.append(LabResult(id: "\(test.id)-\(id)", markerID: id, value: value, unit: marker.baseUnit.symbol, isCalculated: true))
        }
        if let total = base("cholesterol"), let hdl = base("hdl") { add("nonhdl", total - hdl) }
        if test.fasting, let glucose = base("glucose"), let insulin = base("insulin") { add("homa", glucose * insulin / 405) }
        if let iron = base("iron"), let transferrin = base("transferrin"), transferrin > 0 {
            add("tsat", iron / transferrin * 70.9)
        }
        return found
    }
}
