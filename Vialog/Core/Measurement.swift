import Foundation

/// Something measured at home, next to the blood values.
struct BodyValue: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case bloodPressure, weight, waist
        var id: String { rawValue }
        var label: String {
            switch self {
            case .bloodPressure: return tr("Blood pressure")
            case .weight: return tr("Weight")
            case .waist: return tr("Waist")
            }
        }
        var unit: String {
            switch self {
            case .bloodPressure: return "mmHg"
            case .weight: return "kg"
            case .waist: return "cm"
            }
        }
        /// Anything else is a typing error.
        var plausible: ClosedRange<Double> {
            switch self {
            case .bloodPressure: return 50...300
            case .weight: return 2...400
            case .waist: return 20...250
            }
        }
        var symbol: String {
            switch self {
            case .bloodPressure: return "heart"
            case .weight: return "scalemass"
            case .waist: return "ruler"
            }
        }
    }

    var id = UUID()
    var profileID: UUID
    var kind: Kind
    var date: Date
    /// The upper number for blood pressure.
    var value: Double
    /// The lower number for blood pressure.
    var second: Double?

    var text: String {
        let first = Num.text(value)
        return second.map { "\(first)/\(Num.text($0))" } ?? first
    }

    var isValid: Bool {
        guard kind.plausible.contains(value) else { return false }
        guard kind == .bloodPressure else { return true }
        return second.map { $0 >= 30 && $0 < value } ?? false
    }
}

/// What a home measurement means, by UK guidance (NICE NG136, NG133 and NG246). For adults only.
struct BodyNote: Hashable {
    enum Level { case fine, look, urgent }
    let level: Level
    let title: String
    let text: String
    var link: AdviceLink?

    static func of(_ item: BodyValue, profile: Profile) -> BodyNote? {
        guard profile.age(on: item.date) >= 18 else { return nil }
        switch item.kind {
        case .bloodPressure: return pressure(item, isPregnant: profile.expects)
        case .weight: return weight(item, profile: profile)
        case .waist: return waist(item, profile: profile)
        }
    }

    private static func pressure(_ item: BodyValue, isPregnant: Bool) -> BodyNote {
        let upper = item.value, lower = item.second ?? 0
        let link = AdviceLink("NICE: high blood pressure", "https://www.nice.org.uk/guidance/ng136")
        if isPregnant, upper >= 140 || lower >= 90 {
            return BodyNote(level: .urgent, title: tr("High in pregnancy"), text: tr("Contact your midwife, maternity unit or doctor today. With a bad headache, trouble seeing, pain below the ribs or sudden swelling, go to hospital or call 112 (999 in the UK)."),
                            link: AdviceLink("NHS: high blood pressure in pregnancy", "https://www.nhs.uk/pregnancy/related-conditions/complications/high-blood-pressure/"))
        }
        if upper >= 180 || lower >= 120 {
            return BodyNote(level: .urgent, title: tr("Very high"), text: tr("Sit quietly for a few minutes and measure again. If it stays this high, contact a doctor today. With chest pain, shortness of breath, confusion, weakness or trouble seeing or speaking, call 112 (999 in the UK) now."), link: link)
        }
        if upper >= 135 || lower >= 85 {
            return BodyNote(level: .look, title: tr("High for a value at home"), text: tr("One reading says little. UK guidance uses the average of several days, measured twice in the morning and twice in the evening. If that average is 135/85 or more, see your doctor."), link: link)
        }
        if upper < 90 || lower < 60 {
            return BodyNote(level: .look, title: tr("Low"), text: tr("This is often harmless. Talk to a doctor if you feel dizzy or faint, or take blood pressure medicine."))
        }
        return BodyNote(level: .fine, title: tr("Not high"), text: tr("Below the limit of 135/85 that is used for values measured at home."), link: link)
    }

    private static let obesityLink = AdviceLink("NICE: overweight and obesity", "https://www.nice.org.uk/guidance/ng246")

    private static func weight(_ item: BodyValue, profile: Profile) -> BodyNote? {
        guard let height = profile.heightCm, height > 100, !profile.expects else { return nil }
        let bmi = item.value / (height / 100 * height / 100)
        // Risks start at a lower weight with these backgrounds.
        let earlier: Set<Background> = [.southAsian, .eastAsian, .southeastAsian, .middleEastern, .black]
        let isEarlier = !earlier.isDisjoint(with: profile.backgrounds ?? [])
        let over = isEarlier ? 23.0 : 25, obese = isEarlier ? 27.5 : 30
        let name = bmi < 18.5 ? tr("underweight") : bmi < over ? tr("a healthy weight") : bmi < obese ? tr("overweight") : tr("obesity")
        let isFine = bmi >= 18.5 && bmi < over
        var text = tr("Your BMI is \(bmi.formatted(.number.precision(.fractionLength(1)))), which counts as \(name) for adults.")
        if isEarlier { text += tr(" With your background, lower limits apply (23 and 27.5), because risks start at a lower weight.") }
        text += tr(" BMI does not tell muscle from fat, so look at your waist too.")
        if !isFine { text += tr(" Your doctor can tell you what it means for you.") }
        return BodyNote(level: isFine ? .fine : .look, title: tr("BMI \(bmi.formatted(.number.precision(.fractionLength(1))))"), text: text, link: obesityLink)
    }

    private static func waist(_ item: BodyValue, profile: Profile) -> BodyNote? {
        guard let height = profile.heightCm, height > 100, !profile.expects else { return nil }
        let ratio = item.value / height
        let isFine = ratio < 0.5
        let share = ratio.formatted(.number.precision(.fractionLength(2)))
        return BodyNote(level: isFine ? .fine : .look, title: tr("Waist to height \(share)"),
                        text: isFine ? tr("Your waist is less than half your height, as UK guidance advises.")
                            : tr("UK guidance advises keeping the waist below half the height. At 0.5 or more, the risk of diabetes and heart disease is increased, and at 0.6 or more it is high."),
                        link: obesityLink)
    }
}
