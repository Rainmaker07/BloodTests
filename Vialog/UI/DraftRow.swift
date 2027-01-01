import SwiftUI

/// One result in the test editor.
struct DraftRow: View {
    @Binding var draft: DraftResult
    let marker: Marker
    let profile: Profile?
    let date: Date
    let country: LabCountry
    /// Markers of the other rows, as each can only appear once in a test.
    let used: Set<String>
    @State private var changesMarker = false
    @FocusState private var editsValue: Bool
    /// Set to type a number for a result that was given in words only.
    @State private var addsNumber = false

    /// The result is in words, such as "Absent", so empty number fields would look like something is missing.
    private var isInWords: Bool { (draft.finding != nil || draft.text != nil) && draft.value.isEmpty && !addsNumber }

    private var check: RangeCheck? {
        guard let profile, let result = draft.result(), let lab = result.labRange, result.isWordOnly != true,
              let unit = marker.unit(result.unit) else { return nil }
        return RangeCheck.of(lab: lab.map(unit.toBase), value: unit.toBase(result.value), marker: marker, sex: profile.sex, age: profile.age(on: date))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { changesMarker = true } label: {
                    HStack(spacing: 5) {
                        Text(marker.name).fontWeight(.medium).multilineTextAlignment(.leading)
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.brand)
                    }
                    .foregroundStyle(Color.primary)
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(marker.name)
                .accessibilityHint("Changes which marker this is")
                Spacer()
                if !marker.isDescribed, !isInWords { number }
            }
            if marker.isDescribed {
                TextField("As printed", text: Binding { draft.text ?? "" } set: { draft.text = $0 })
                    .font(.title3.bold())
                    .accessibilityLabel("\(marker.name) value")
            } else {
                if let text = draft.text { Text("Printed as \(text)").font(.subheadline).foregroundStyle(.secondary) }
                details
            }
            if let warning = draft.warning {
                HStack {
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(Color.outside)
                    Spacer()
                    Button("Looks right") { draft.confirm() }.buttonStyle(.bordered)
                }
                .font(.subheadline)
            }
        }
        .onChange(of: draft.value) {
            draft.warning = nil
            draft.text = nil
        }
        // Checked once typing is done, as "1" on the way to "14.8" is always unusual.
        .onChange(of: editsValue) { if editsValue { addsNumber = true } else { draft.recheck(marker) } }
        .onChange(of: draft.finding) { if draft.finding != nil { draft.warning = nil } }
        .sheet(isPresented: $changesMarker) {
            MarkerPicker(used: used, current: marker) { draft.change(to: $0, country: country) }
        }
    }

    @ViewBuilder private var number: some View {
        Menu(draft.bound?.rawValue ?? "=") {
            Button("Exact value (=)") { draft.bound = nil }
            Button("Less than (<)") { draft.bound = .below }
            Button("More than (>)") { draft.bound = .above }
        }
        .foregroundStyle(draft.bound == nil ? Color.secondary : Color.brand)
        .accessibilityLabel(draft.bound == .below ? tr("Less than") : draft.bound == .above ? tr("More than") : tr("Exact value"))
        TextField("Value", text: $draft.value)
            .focused($editsValue)
            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(.title3.bold()).frame(maxWidth: 110)
            .accessibilityLabel("\(marker.name) value")
        if marker.units.count > 1 {
            Menu(draft.unit) { ForEach(marker.units, id: \.symbol) { option in Button(option.symbol) {
                draft.unit = option.symbol
                draft.recheck(marker)
            } } }
                .accessibilityLabel("Unit, \(draft.unit)")
        } else {
            Text(draft.unit).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var details: some View {
        if Finding.applies(to: marker.id) {
            Picker("Result in words", selection: $draft.finding) {
                Text("Not given").tag(Finding?.none)
                ForEach(Finding.allCases) { Text($0.label(for: marker.id)).tag(Optional($0)) }
            }
            .font(.subheadline)
        }
        if isInWords, draft.low.isEmpty, draft.high.isEmpty {
            Button("Add a number") { addsNumber = true }
                .buttonStyle(.borderless).font(.subheadline)
        } else {
            labRange
        }
    }

    @ViewBuilder private var labRange: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("Lab range").foregroundStyle(.secondary)
                // Shows a one-sided limit the way reports print it: "< 100".
                if let range = ValueRange(lowText: draft.low, highText: draft.high, commaDecimal: true), !range.isEmpty {
                    Text(range.text()).fontWeight(.medium)
                }
            }
            Spacer()
            TextField("From", text: $draft.low).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                .accessibilityLabel("\(marker.name) lab range from")
            Text("to").foregroundStyle(.secondary)
            TextField("To", text: $draft.high).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                .accessibilityLabel("\(marker.name) lab range to")
        }
        .font(.subheadline)
        if let check, let unit = marker.unit(draft.unit) {
            Label(check.summary(unit: unit), systemImage: check.isInLine ? "checkmark.circle" : "info.circle")
                .font(.footnote).foregroundStyle(check.isInLine ? .secondary : .primary)
        } else if !draft.low.isEmpty || !draft.high.isEmpty {
            Label("No typical range to compare this lab range with", systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
