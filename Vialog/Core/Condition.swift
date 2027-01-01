import Foundation

/// Illnesses a doctor has already found, as far as they change how results or supplements are read. Optional.
enum Condition: String, Codable, CaseIterable, Identifiable {
    case diabetes1, diabetes2, heart, hypertension, kidney, hypothyroid, hyperthyroid, hemochromatosis, celiac

    var id: String { rawValue }

    var label: String {
        switch self {
        case .diabetes1: return tr("Type 1 diabetes")
        case .diabetes2: return tr("Type 2 diabetes")
        case .heart: return tr("Heart disease, or a stroke in the past")
        case .hypertension: return tr("High blood pressure")
        case .kidney: return tr("Chronic kidney disease")
        case .hypothyroid: return tr("Underactive thyroid")
        case .hyperthyroid: return tr("Overactive thyroid")
        case .hemochromatosis: return tr("Hemochromatosis (iron overload)")
        case .celiac: return tr("Celiac disease")
        }
    }
}

extension Profile {
    var expects: Bool { sex == .female && isPregnant == true }
    func has(_ condition: Condition) -> Bool { conditions?.contains(condition) == true }
    /// Nobody with iron overload should be told how to get more iron.
    func skips(_ guide: DietGuide) -> Bool { guide.id == "iron" && has(.hemochromatosis) }

    /// Supplements this person should only take if a doctor agreed, by substance id.
    var unsuitable: Set<String> {
        var found: Set<String> = []
        if has(.hemochromatosis) { found.formUnion(["iron", "vitamin_c", "multivitamin"]) }
        if has(.kidney) { found.formUnion(["potassium", "magnesium"]) }
        if has(.hypothyroid) || has(.hyperthyroid) { found.insert("iodine") }
        return found
    }
}
