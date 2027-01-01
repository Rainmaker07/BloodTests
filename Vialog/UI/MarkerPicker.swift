import SwiftUI

struct MarkerPicker: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let used: Set<String>
    /// The marker being corrected, if any. Easily confused ones are then listed first.
    var current: Marker?
    let onPick: (Marker) -> Void
    @State private var search = ""
    @State private var addsCustom = false

    var body: some View {
        NavigationStack {
            List {
                Button("Create your own marker", systemImage: "plus") { addsCustom = true }
                if let current, search.isEmpty {
                    let similar = store.allMarkers.filter { $0.isSimilar(to: current) && !used.contains($0.id) }
                    if !similar.isEmpty { Section("Similar to \(current.name)") { ForEach(similar) { row($0) } } }
                }
                // Searched once, not again for every group.
                let matches = Dictionary(grouping: store.allMarkers.filter { marker in
                    !used.contains(marker.id) && (search.isEmpty || ([marker.name] + marker.aliases).contains { $0.localizedCaseInsensitiveContains(search) })
                }, by: \.system)
                ForEach(BodySystem.allCases) { system in
                    if let markers = matches[system] {
                        Section(system.label) {
                            ForEach(markers) { row($0) }
                        }
                    }
                }
                if !used.isEmpty {
                    Text("Markers already in this test are not listed. Remove the other result first if you need one of them.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .formBackground()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name in English or German")
            .navigationTitle("Choose a marker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } }
            .sheet(isPresented: $addsCustom) {
                CustomMarkerEditor { marker in
                    onPick(marker)
                    dismiss()
                }
            }
        }
    }

    private func row(_ marker: Marker) -> some View {
        Button {
            onPick(marker)
            dismiss()
        } label: {
            HStack {
                LabeledContent(marker.name, value: marker.units[0].symbol).foregroundStyle(.primary)
                if marker.id == current?.id { Image(systemName: "checkmark").foregroundStyle(Color.brand).accessibilityLabel("Selected") }
            }
        }
    }
}

struct CustomMarkerEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Nil for a new one.
    let marker: CustomMarker?
    let onSave: (Marker) -> Void
    @State private var name: String
    @State private var unit: String
    @State private var low: String
    @State private var high: String
    @State private var asksToDelete = false

    init(marker: CustomMarker? = nil, onSave: @escaping (Marker) -> Void = { _ in }) {
        self.marker = marker
        self.onSave = onSave
        _name = State(initialValue: marker?.name ?? "")
        _unit = State(initialValue: marker?.unit ?? "")
        _low = State(initialValue: marker?.range.low.map { Num.text($0) } ?? "")
        _high = State(initialValue: marker?.range.high.map { Num.text($0) } ?? "")
    }

    private func usedIn(_ count: Int) -> String { count == 1 ? tr("Used in 1 test.") : tr("Used in \(count) tests.") }

    private func deleteQuestion(_ name: String) -> String {
        let count = marker.map { store.uses(of: $0.id) } ?? 0
        return count == 1 ? tr("Delete \(name) and its result in 1 test?") : tr("Delete \(name) and its results in \(count) tests?")
    }

    var body: some View {
        let range = ValueRange(lowText: low, highText: high, commaDecimal: true)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Unit, such as mg/L", text: $unit).textInputAutocapitalization(.never).autocorrectionDisabled()
                Section("Normal range (optional)") {
                    TextField("From", text: $low).keyboardType(.decimalPad)
                    TextField("To", text: $high).keyboardType(.decimalPad)
                }
                if let marker {
                    Section {
                        Button("Delete this marker", role: .destructive) { asksToDelete = true }
                    } footer: {
                        Text("A new unit is also used for results already saved. Their numbers do not change. \(usedIn(store.uses(of: marker.id)))")
                    }
                }
            }
            .confirmationDialog(deleteQuestion(trimmed), isPresented: $asksToDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let marker { store.delete(marker) }
                    dismiss()
                }
            }
            .formBackground()
            .navigationTitle("Your own marker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let range else { return }
                        var custom = marker ?? CustomMarker(name: trimmed, unit: "", range: range)
                        custom.name = trimmed
                        custom.unit = unit.trimmingCharacters(in: .whitespaces)
                        // Unchanged text keeps the exact stored numbers, which the text has rounded.
                        if marker.map({ low != ($0.range.low.map { Num.text($0) } ?? "") || high != ($0.range.high.map { Num.text($0) } ?? "") }) ?? true { custom.range = range }
                        if store.save(custom) {
                            dismiss()
                            onSave(Marker(custom: custom))
                        }
                    }
                    .disabled(trimmed.isEmpty || range == nil)
                }
            }
        }
    }
}
