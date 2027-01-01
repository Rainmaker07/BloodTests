import Foundation

/// One result while it is being typed or checked.
struct DraftResult: Identifiable {
    var id = UUID().uuidString
    var markerID: String
    var value = ""
    var unit: String
    var low = ""
    var high = ""
    var warning: String?
    /// The result in words. Enough on its own if the report gives no number.
    var finding: Finding?
    var bound: Bound?
    /// What was printed if it is not a plain number, such as "0-1" or "Pale yellow".
    var text: String?
    /// The value and unit a person has already checked.
    private var confirmed: String?

    init(marker: Marker, country: LabCountry) {
        markerID = marker.id
        unit = marker.usualUnit(in: country).symbol
    }

    init(_ result: LabResult) {
        id = result.id
        markerID = result.markerID
        value = result.isWordOnly == true ? "" : Self.text(result.value)
        finding = result.finding
        bound = result.bound
        text = result.text
        unit = result.unit
        low = result.labRange?.low.map(Self.text) ?? ""
        high = result.labRange?.high.map(Self.text) ?? ""
        confirmed = key
    }

    init(_ parsed: ParsedResult) {
        markerID = parsed.markerID
        value = parsed.hasNumber ? Self.text(parsed.value) : ""
        finding = parsed.finding
        bound = parsed.bound
        text = parsed.text
        unit = parsed.unit
        low = parsed.labRange?.low.map(Self.text) ?? ""
        high = parsed.labRange?.high.map(Self.text) ?? ""
        warning = parsed.warning
    }

    /// Corrects which marker this is. The value and lab range stay as printed, and are checked again.
    mutating func change(to marker: Marker, country: LabCountry) {
        guard marker.id != markerID else { return }
        markerID = marker.id
        if !Finding.applies(to: marker.id) { finding = nil }
        text = nil
        if marker.unit(unit) == nil {
            unit = marker.usualUnit(in: country).symbol
            warning = tr("Check the unit")
        } else {
            recheck(marker)
        }
    }

    /// Looks for an unlikely value after the marker or unit changed. Other warnings stay until someone checks them.
    mutating func recheck(_ marker: Marker) {
        guard confirmed != key, let option = marker.unit(unit), let number = Num.parse(value, commaDecimal: true) else { return }
        if let problem = LabParser.problem(option.toBase(number), for: marker) {
            warning = problem
        } else if warning == LabParser.unusualValue || warning == LabParser.lostDecimal {
            warning = nil
        }
    }

    private var key: String { "\(markerID) \(value) \(unit)" }

    mutating func confirm() {
        warning = nil
        confirmed = key
    }

    /// Full precision, so editing a test never rounds a saved value.
    private static func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...8)).grouping(.never))
    }

    func result() -> LabResult? {
        // Typed numbers: a single comma is always a decimal comma here, whichever country the lab is in.
        if let finding, value.trimmingCharacters(in: .whitespaces).isEmpty {
            return LabResult(id: id, markerID: markerID, value: 0, unit: unit, finding: finding, isWordOnly: true)
        }
        if let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty, value.trimmingCharacters(in: .whitespaces).isEmpty {
            return LabResult(id: id, markerID: markerID, value: 0, unit: unit, isWordOnly: true, text: text)
        }
        guard let number = Num.parse(value, commaDecimal: true),
              let range = ValueRange(lowText: low, highText: high, commaDecimal: true) else { return nil }
        return LabResult(id: id, markerID: markerID, value: number, unit: unit, labRange: range.isEmpty ? nil : range, finding: finding, bound: bound, text: text)
    }
}
