import SwiftUI

/// All supplements and medicines of the selected person.
struct IntakesView: View {
    @Environment(Store.self) private var store
    @State private var edited: Intake?
    @State private var isAdding = false

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let all = store.intakes(for: profile)
                VStack(alignment: .leading, spacing: 16) {
                    if all.isEmpty {
                        EmptyNote(title: "Nothing added yet", symbol: "pills", text: "Add the supplements and medicines you take. Their start appears on the charts, so you can see what changed.")
                    }
                    section("Taking now", all.filter { $0.isActive(on: .now) }, profile: profile)
                    section("Planned or stopped", all.filter { !$0.isActive(on: .now) }, profile: profile)
                    Label("General information, not medical advice. Never start, stop or change a medicine without your doctor.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("What you take")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add", systemImage: "plus") { isAdding = true } } }
        .sheet(isPresented: $isAdding) { IntakeEditor(intake: nil) }
        .sheet(item: $edited) { IntakeEditor(intake: $0) }
    }

    @ViewBuilder
    private func section(_ title: String, _ intakes: [Intake], profile: Profile) -> some View {
        if !intakes.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.headline)
                ForEach(intakes) { intake in
                    Button { edited = intake } label: { IntakeRow(intake: intake, audience: profile.audience) }.buttonStyle(.plain)
                }
            }
            .card()
        }
    }
}

struct IntakeRow: View {
    let intake: Intake
    let audience: Audience

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(intake.title).fontWeight(.semibold)
            Text(intake.period).font(.footnote).foregroundStyle(.secondary)
            if let substance = Substance.matching(intake.name) { Text(audience.text(substance.effect)).font(.subheadline) }
            if !intake.note.isEmpty { Text(intake.note).font(.subheadline).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct IntakeEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let intake: Intake?
    @State private var name = ""
    @State private var kind = Intake.Kind.supplement
    @State private var dose = ""
    @State private var start = Date.now
    @State private var isTaking = true
    @State private var end = Date.now
    @State private var note = ""
    @State private var markerIDs: [String] = []
    /// Markers follow the name until someone changes them by hand.
    @State private var choseMarkers = false
    @State private var picksMarker = false
    @State private var asksToDelete = false
    @State private var isReady = false

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let substance = Substance.matching(trimmed)
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Vitamin B12", text: $name)
                    if intake == nil, trimmed.isEmpty { suggestions }
                    Picker("Type", selection: $kind) { ForEach(Intake.Kind.allCases) { Text($0.label).tag($0) } }
                    TextField("Dose, such as 1000 µg daily", text: $dose)
                } footer: {
                    if let substance, let profile = store.profile { Text(profile.audience.text(substance.effect)) }
                }
                Section {
                    DatePicker("Start", selection: $start, displayedComponents: .date)
                    Toggle("Still taking it", isOn: $isTaking)
                    if !isTaking { DatePicker("Last day", selection: $end, in: start..., displayedComponents: .date) }
                } footer: {
                    Text("For a new dose, set a last day here and add it again with the new dose. Then the chart shows both.")
                }
                Section {
                    ForEach(markerIDs, id: \.self) { id in Text(store.marker(id)?.name ?? id) }
                        .onDelete { markerIDs.remove(atOffsets: $0); choseMarkers = true }
                    Button("Add a marker", systemImage: "plus") { picksMarker = true }
                } header: {
                    Text("Show on these charts")
                }
                Section { TextField("Notes (optional)", text: $note, axis: .vertical) }
                if intake != nil { Button("Delete", role: .destructive) { asksToDelete = true } }
            }
            .formBackground()
            .navigationTitle(intake == nil ? "Add" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(trimmed) }.disabled(trimmed.isEmpty) }
            }
            .confirmationDialog("Delete \(trimmed)?", isPresented: $asksToDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let intake { store.delete(intake) }
                    dismiss()
                }
            }
            .sheet(isPresented: $picksMarker) {
                MarkerPicker(used: Set(markerIDs)) { markerIDs.append($0.id); choseMarkers = true }
            }
            .onChange(of: name) { if isReady { follow() } }
            .onAppear(perform: fill)
        }
    }

    private var suggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(["Vitamin B12", "Vitamin D", "Iron", "Omega-3", "Iodine", "Zinc"], id: \.self) { option in
                    Button(option) { name = option }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
        }
    }

    private func follow() {
        guard !choseMarkers else { return }
        let substance = Substance.matching(name)
        markerIDs = substance?.markerIDs ?? []
        if let substance { kind = substance.kind }
    }

    private func fill() {
        guard !isReady else { return }
        if let intake {
            name = intake.name
            kind = intake.kind
            dose = intake.dose
            start = intake.start
            isTaking = intake.end == nil
            end = intake.end ?? .now
            note = intake.note
            markerIDs = intake.markerIDs
            choseMarkers = true
        }
        // The change of name above must not reset the markers.
        Task { @MainActor in isReady = true }
    }

    private func save(_ trimmed: String) {
        guard let profile = store.profile else { return }
        var saved = intake ?? Intake(profileID: profile.id, name: trimmed, start: start)
        saved.name = trimmed
        saved.kind = kind
        saved.dose = dose.trimmingCharacters(in: .whitespaces)
        saved.start = start
        saved.end = isTaking ? nil : max(start, end)
        saved.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.markerIDs = markerIDs
        if store.save(saved) { dismiss() }
    }
}
