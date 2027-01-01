import Foundation

/// A limit published by a medical body, in the marker's base unit.
struct Guideline {
    let source: String
    let male: ValueRange
    let female: ValueRange
    let note: String

    init(_ source: String, male: ValueRange, female: ValueRange? = nil, note: String) {
        self.source = source
        self.male = male
        self.female = female ?? male
        self.note = note
    }

    /// Only markers with an agreed published limit. Most others have none: each lab measures its own healthy population.
    static let byMarker: [String: Guideline] = [
        "hemoglobin": Guideline("WHO 2024", male: ValueRange(low: 13, high: nil), female: ValueRange(low: 12, high: nil),
                                note: tr("Lower values count as anemia.[f: Pregnancy uses other limits.]")),
        "ferritin": Guideline("WHO 2020", male: ValueRange(low: 15, high: 200), female: ValueRange(low: 15, high: 150),
                              note: tr("For healthy adults. Inflammation raises ferritin.")),
        "glucose": Guideline("ADA 2026", male: ValueRange(low: nil, high: 100), note: tr("Fasting. Prediabetes starts at 100 mg/dL.")),
        "hba1c": Guideline("ADA 2026", male: ValueRange(low: nil, high: 5.7), note: tr("Prediabetes starts at 5.7 percent.")),
        "ldl": Guideline("ESC/EAS", male: ValueRange(low: nil, high: 116),
                         note: tr("Goal for people at low heart risk. At higher risk it is 100, 70 or 55 mg/dL.")),
        "nonhdl": Guideline("ESC/EAS", male: ValueRange(low: nil, high: 146),
                            note: tr("The LDL goal for low heart risk plus 30 mg/dL. At higher risk it is lower.")),
        "psa": Guideline("S3 2025", male: ValueRange(low: nil, high: 3), female: ValueRange(low: nil, high: nil),
                         note: tr("From 3 ng/mL, German guidelines ask for a follow-up.")),
        "egfr": Guideline("KDIGO 2024", male: ValueRange(low: 60, high: nil),
                          note: tr("Below 60 for over three months points to kidney disease. From 60 to 89 is usually fine without other signs."))
    ]
}

/// Compares the range printed on a report with the published or typical one. It never changes a result's status.
struct RangeCheck: Equatable {
    struct Limit: Equatable {
        let isUpper: Bool
        let lab: Double
        let reference: Double
        /// A body such as "WHO 2024", or nil for the app's typical adult range.
        let source: String?
        let isSimilar: Bool
    }

    let limits: [Limit]
    /// What the result would be with the reference limits.
    let referenceStatus: RangeStatus
    let labStatus: RangeStatus
    let note: String?

    var differences: [Limit] { limits.filter { !$0.isSimilar } }
    var isInLine: Bool { differences.isEmpty }
    var changesStatus: Bool { !isInLine && referenceStatus != labStatus }

    /// `lab` and `value` are in the marker's base unit. Nil when there is nothing to compare.
    static func of(lab: ValueRange, value: Double, marker: Marker, sex: Sex, age: Int) -> RangeCheck? {
        // Published limits here are for adults.
        let guideline = age >= 18 ? Guideline.byMarker[marker.id] : nil
        let published = sex == .male ? guideline?.male : guideline?.female
        let typical = marker.automaticRange(sex: sex, age: age)
        let reference = ValueRange(low: published?.low ?? typical?.low, high: published?.high ?? typical?.high)

        func limit(_ lab: Double?, _ reference: Double?, _ published: Double?, isUpper: Bool, width: Double?) -> Limit? {
            guard let lab, let reference else { return nil }
            // Labs normally differ a little: 20 % of the range's width, or 10 % of a single limit.
            let tolerance = width.map { $0 * 0.2 } ?? abs(reference) * 0.1
            return Limit(isUpper: isUpper, lab: lab, reference: reference, source: published == nil ? nil : guideline?.source,
                         isSimilar: abs(lab - reference) <= tolerance + 1e-9)
        }
        var width: Double?
        if let low = reference.low, let high = reference.high { width = high - low }
        let limits = [
            limit(lab.low, reference.low, published?.low, isUpper: false, width: width),
            limit(lab.high, reference.high, published?.high, isUpper: true, width: width)
        ].compactMap { $0 }
        guard !limits.isEmpty else { return nil }

        // Limits the report does not print are left out, so they cannot change the status.
        let compared = ValueRange(low: lab.low == nil ? nil : reference.low, high: lab.high == nil ? nil : reference.high)
        return RangeCheck(limits: limits, referenceStatus: compared.status(of: value), labStatus: lab.status(of: value), note: guideline?.note)
    }

    func summary(unit: UnitOption, locale: Locale = .current) -> String {
        guard !isInLine else {
            let sources = Set(limits.compactMap(\.source)).sorted()
            return sources.isEmpty ? tr("Lab range is in line with typical adult limits") : tr("Lab range is in line with \(sources.joined(separator: ", ")) limits")
        }
        var parts = differences.map { limit -> String in
            let direction = limit.lab > limit.reference ? tr("higher") : tr("lower")
            let origin = limit.source.map { tr("the \($0) limit") } ?? tr("the typical limit")
            return tr("The lab's \(limit.isUpper ? tr("upper limit") : tr("lower limit")) is \(direction) than \(origin) of \(Num.text(unit.fromBase(limit.reference), locale: locale)) \(unit.symbol).")
        }
        if changesStatus { parts.append(tr("By that limit this result would be: \(referenceStatus.label).")) }
        return parts.joined(separator: " ")
    }
}
