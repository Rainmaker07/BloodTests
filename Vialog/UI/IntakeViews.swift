import SwiftUI

/// The Supplements tab: what the selected person takes, and how it fits their results.
struct IntakesView: View {
    @Environment(Store.self) private var store
    /// A name to start with.
    private struct NewIntake: Identifiable {
        let name: String
        var id: String { name }
    }

    @State private var edited: Intake?
    @State private var added: NewIntake?

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let all = store.intakes(for: profile)
                let latest = store.latest(for: profile)
                let advice = IntakeAdvice.list(latest, profile: profile, intakes: all)
                let done = advice.filter { profile.hasDiscussed($0.key(latest)) }
                VStack(alignment: .leading, spacing: 16) {
                    if all.isEmpty {
                        EmptyNote(title: tr("Nothing added yet"), symbol: "pills", text: tr("Add the supplements and medicines you take. Their start appears on the charts, so you can see what changed."))
                    }
                    section(tr("Taking now"), all.filter { $0.isActive(on: .now) }, profile: profile)
                    recommendations(advice.filter { !done.contains($0) }, latest: latest, profile: profile, hasTests: !store.tests(for: profile).isEmpty)
                    if !done.isEmpty { discussed(done, latest: latest, profile: profile) }
                    section(tr("Planned or stopped"), all.filter { !$0.isActive(on: .now) }, profile: profile)
                    Label(profile.audience.text(tr("General information, not medical advice. Ask your doctor or pharmacist before you start a supplement[f:, above all if you are pregnant or breastfeeding]. Never start, stop or change a medicine without your doctor.[vegan: Capsules can contain gelatin, so check that a product is vegan.]")), systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("What you take")
        .toolbar { PersonMenu() }
        .sheet(item: $added) { IntakeEditor(intake: nil, suggestion: $0.name) }
        .sheet(item: $edited) { IntakeEditor(intake: $0) }
    }

    @ViewBuilder
    private func recommendations(_ advice: [IntakeAdvice], latest: [HistoryPoint], profile: Profile, hasTests: Bool) -> some View {
        if profile.age(on: .now) < 18 {
            Text("Recommendations are made for adults only. Please ask a doctor.").foregroundStyle(.secondary)
        } else if !hasTests {
            Text("\(profile.name) has no test results yet. Add a blood test to see how the values fit what \(profile.name) takes.").foregroundStyle(.secondary)
        }
        if profile.expects { Text("You entered that you are pregnant, so only warnings are shown.").foregroundStyle(.secondary) }
        ForEach(IntakeAdvice.Basis.allCases, id: \.self) { basis in
            let items = advice.filter { $0.basis == basis }
            if !items.isEmpty {
                Text(basis.title).font(.title2.bold()).padding(.top, 8)
                cards(items, basis: basis, latest: latest, profile: profile)
            }
        }
    }

    private func cards(_ advice: [IntakeAdvice], basis: IntakeAdvice.Basis, latest: [HistoryPoint], profile: Profile) -> some View {
        ForEach(IntakeAdvice.Verdict.allCases, id: \.self) { verdict in
            let items = advice.filter { $0.verdict == verdict }
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Label(verdict.title(basis), systemImage: verdict.symbol).font(.headline).foregroundStyle(verdict.color)
                    ForEach(items) { item in
                        IntakeAdviceRow(item: item, onAdd: { added = NewIntake(name: $0) }) { mark(item, true, latest: latest, profile: profile) }
                    }
                }
                .card()
            }
        }
    }

    private func discussed(_ items: [IntakeAdvice], latest: [HistoryPoint], profile: Profile) -> some View {
        DisclosureGroup("Discussed (\(items.count))") {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).fontWeight(.semibold)
                            Text(item.text).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("Show again") { mark(item, false, latest: latest, profile: profile) }.font(.subheadline)
                    }
                }
                Text("A note comes back after a year, or when a new result changes it.").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
        }
        .card()
    }

    private func mark(_ item: IntakeAdvice, _ isDone: Bool, latest: [HistoryPoint], profile: Profile) {
        var changed = profile
        changed.setDiscussed(item.key(latest), isDone)
        withAnimation { store.save(changed) }
    }

    @ViewBuilder
    private func section(_ title: String, _ intakes: [Intake], profile: Profile) -> some View {
        if !intakes.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text(title).font(.headline)
                ForEach(intakes) { intake in
                    Button { edited = intake } label: { IntakeRow(intake: intake, audience: profile.audience, showsEffect: false) }.buttonStyle(.plain)
                }
            }
            .card()
        }
    }
}

private extension IntakeAdvice.Verdict {
    var symbol: String {
        switch self {
        case .caution: return "exclamationmark.triangle.fill"
        case .review: return "stethoscope"
        case .consider: return "lightbulb"
        case .wait: return "clock"
        case .unseen: return "eye.slash"
        case .fine: return "checkmark.circle.fill"
        case .notNeeded: return "minus.circle"
        }
    }

    var color: Color {
        switch self {
        case .caution: return .outside
        case .fine: return .inRange
        default: return .primary
        }
    }
}

/// Open from the start, and can be folded down to one line. Warnings are always shown in full.
private struct IntakeAdviceRow: View {
    let item: IntakeAdvice
    let onAdd: (String) -> Void
    let onDiscussed: () -> Void
    @State private var isOpen = true

    private var name: some View {
        Text(item.title).fontWeight(.semibold).foregroundStyle(Color.primary)
    }

    @ViewBuilder private var statusLabel: some View {
        if item.verdict != .caution, let status = item.status {
            Text(status.label).font(.caption.weight(.bold)).foregroundStyle(status.color)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(status.color.opacity(0.15), in: Capsule())
        }
    }

    var body: some View {
        let isWarning = item.verdict == .caution
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                if !isWarning { Text(item.text) }
                FactorNotes(factors: item.factors)
                if !item.steps.isEmpty {
                    Text("How to get enough").bold()
                    ForEach(item.steps, id: \.self) { Label($0, systemImage: "checkmark.circle") }
                }
                if let marker = item.markerID {
                    NavigationLink("See the result") { MarkerDetailView(markerID: marker) }
                }
                if let name = item.suggestion {
                    Button("I already take this", systemImage: "plus") { onAdd(name) }
                }
                Button("I've discussed this", systemImage: "checkmark", action: onDiscussed)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                // Large text puts the label under the name.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { name; statusLabel }
                    VStack(alignment: .leading, spacing: 4) { name; statusLabel }
                }
                if isWarning {
                    Text(item.text).font(.subheadline).foregroundStyle(Color.primary)
                } else if !isOpen {
                    // Not .secondary, which would be a faint shade of the button colour here.
                    Text(item.summary).font(.subheadline).foregroundStyle(Color.primary.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
        }
    }
}

struct IntakeRow: View {
    let intake: Intake
    let audience: Audience
    /// Off in the list, where the page for the entry explains it.
    var showsEffect = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(intake.title).fontWeight(.semibold)
            Text(intake.period).font(.footnote).foregroundStyle(.secondary)
            if showsEffect, let substance = Substance.matching(intake.name) { Text(audience.text(substance.effect)).font(.subheadline) }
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
    /// Filled in as the name of a new one.
    var suggestion = ""
    @State private var name = ""
    @State private var kind = Intake.Kind.supplement
    @State private var dose = ""
    @State private var picked = Dose(unit: .milligram)
    /// Typed freely instead of picked, as older entries may be.
    @State private var isOwnWords = false
    @State private var start = Date.now
    @State private var isTaking = true
    @State private var end = Date.now
    @State private var note = ""
    @State private var markerIDs: [String] = []
    @State private var reminds = false
    @State private var remindTime = Calendar.current.date(from: DateComponents(hour: 8)) ?? .now
    @State private var denied = false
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
                    doseRows(substance)
                } footer: {
                    if let substance, let profile = store.profile { Text(profile.audience.text(substance.effect)) }
                }
                if kind == .supplement, let substance, let profile = store.profile,
                   let suggested = DoseSuggestion.of(substance.id, profile: profile, latest: store.latest(for: profile), intakes: store.intakes(for: profile)) {
                    suggestionSection(suggested)
                }
                Section {
                    DatePicker("Start", selection: $start, displayedComponents: .date)
                    Toggle("Still taking it", isOn: $isTaking)
                    if !isTaking { DatePicker("Last day", selection: $end, in: start..., displayedComponents: .date) }
                } footer: {
                    Text("For a new dose, set a last day here and add it again with the new dose. Then the chart shows both.")
                }
                if isTaking {
                    Section {
                        Toggle("Remind me every day", isOn: $reminds)
                        if reminds { DatePicker("Time", selection: $remindTime, displayedComponents: .hourAndMinute) }
                    } footer: {
                        Text(reminderNote)
                    }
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
            .navigationTitle(intake == nil ? tr("Add") : tr("Edit"))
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

    @ViewBuilder private func doseRows(_ substance: Substance?) -> some View {
        if isOwnWords {
            TextField("Dose, such as 1000 µg daily", text: $dose)
            Button("Pick from lists") {
                isOwnWords = false
                picked = Dose(dose) ?? Dose(unit: Dose.usualUnit(for: substance?.id))
                dose = picked.text
            }
        } else {
            HStack {
                TextField("Amount", text: Binding { picked.amount } set: { picked.amount = $0; dose = picked.text })
                    .keyboardType(.decimalPad)
                Picker("Unit", selection: Binding { picked.unit } set: { picked.unit = $0; dose = picked.text }) {
                    ForEach(Dose.Unit.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
            }
            Picker("How often", selection: Binding { picked.every } set: { picked.every = $0; dose = picked.text }) {
                ForEach(Dose.Every.allCases) { Text($0.label).tag($0) }
            }
            Button("Write it in own words") { isOwnWords = true }
        }
    }

    private func suggestionSection(_ suggested: DoseSuggestion) -> some View {
        Section {
            if let usual = suggested.dose {
                Text(usual.text).font(.title3.bold())
            }
            Text(suggested.reason)
            if let limit = suggested.limit { Label(limit, systemImage: "exclamationmark.triangle") }
            if let usual = suggested.dose {
                Button("Use this dose", systemImage: "checkmark") {
                    picked = usual
                    isOwnWords = false
                    dose = usual.text
                }
            }
            if let source = suggested.source, let link = suggested.link { Link(source, destination: link) }
        } header: {
            Text(suggested.dose == nil ? tr("About the dose") : tr("Suggested dose"))
        } footer: {
            Text(suggested.usesResults ? tr("From published reference values, your age, sex and diet, and your results of the last year. Not medical advice. Ask your doctor or pharmacist first.")
                 : tr("From published reference values and your age, sex and diet. Not medical advice. Ask your doctor or pharmacist first."))
        }
    }

    private var reminderNote: String {
        if denied { return tr("Notifications are off. Allow them for Vialog in the Settings app, then try again.") }
        if let count = intake?.takenCount(days: 14), intake?.remindAt != nil { return count.of == 1 ? (count.taken == 1 ? tr("Ticked off today.") : tr("Not ticked off yet today.")) : tr("Ticked off on \(count.taken) of the last \(count.of) days.") }
        return tr("Home then shows it to tick off. The notification does not say what it is about.")
    }

    private var suggestions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach([tr("Vitamin B12"), tr("Vitamin D"), tr("Iron"), tr("Omega-3"), tr("Iodine"), tr("Zinc")], id: \.self) { option in
                    Button(option) { name = option }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            }
        }
    }

    private func follow() {
        guard !choseMarkers else { return }
        let substance = Substance.matching(name)
        if !isOwnWords, picked.amount.isEmpty { picked.unit = Dose.usualUnit(for: substance?.id) }
        markerIDs = substance?.markerIDs ?? []
        if let substance { kind = substance.kind }
    }

    private func fill() {
        guard !isReady else { return }
        if let intake {
            name = intake.name
            kind = intake.kind
            dose = intake.dose
            if let known = Dose(dose) { picked = known } else if !dose.isEmpty { isOwnWords = true }
            if dose.isEmpty { picked.unit = Dose.usualUnit(for: Substance.matching(name)?.id) }
            start = intake.start
            isTaking = intake.end == nil
            end = intake.end ?? .now
            note = intake.note
            markerIDs = intake.markerIDs
            if let minutes = intake.remindAt {
                reminds = true
                remindTime = Calendar.current.date(from: DateComponents(hour: minutes / 60, minute: minutes % 60)) ?? remindTime
            }
            choseMarkers = true
        } else if !suggestion.isEmpty {
            name = suggestion
            follow()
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
        let time = Calendar.current.dateComponents([.hour, .minute], from: remindTime)
        saved.remindAt = isTaking && reminds ? (time.hour ?? 8) * 60 + (time.minute ?? 0) : nil
        let entry = saved
        Task {
            if entry.remindAt != nil, !(await Reminders.allow()) { denied = true; return }
            if store.save(entry) { dismiss() }
        }
    }
}
