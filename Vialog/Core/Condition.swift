import Foundation

/// Illnesses a doctor has already found, as far as they change how results or supplements are read. Optional.
enum Condition: String, Codable, CaseIterable, Identifiable {
    case diabetes1, diabetes2, heart, hypertension, kidney, hypothyroid, hyperthyroid, hemochromatosis, celiac

    var id: String { rawValue }

    var label: String {
        switch self {
        case .diabetes1: return "Type 1 diabetes"
        case .diabetes2: return "Type 2 diabetes"
        case .heart: return "Heart disease, or a stroke in the past"
        case .hypertension: return "High blood pressure"
        case .kidney: return "Chronic kidney disease"
        case .hypothyroid: return "Underactive thyroid"
        case .hyperthyroid: return "Overactive thyroid"
        case .hemochromatosis: return "Hemochromatosis (iron overload)"
        case .celiac: return "Celiac disease"
        }
    }
}

extension Profile {
    var expects: Bool { sex == .female && isPregnant == true }
    func has(_ condition: Condition) -> Bool { conditions?.contains(condition) == true }

    /// Supplements this person should only take if a doctor agreed, by substance id.
    var unsuitable: Set<String> {
        var found: Set<String> = []
        if has(.hemochromatosis) { found.formUnion(["iron", "vitamin_c", "multivitamin"]) }
        if has(.kidney) { found.formUnion(["potassium", "magnesium"]) }
        if has(.hypothyroid) || has(.hyperthyroid) { found.insert("iodine") }
        return found
    }
}
