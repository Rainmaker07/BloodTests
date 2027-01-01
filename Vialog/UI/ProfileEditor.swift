import SwiftUI

struct ProfileEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let profile: Profile?
    @State private var name = ""
    @State private var sex = Sex.female
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -35, to: .now) ?? .now
    @State private var diet = Diet.vegan
    @State private var backgrounds: Set<Background> = []
    @State private var conditions: Set<Condition> = []
    @State private var isPregnant = false
    @State private var height = ""
    @State private var isReady = false
    @State private var asksToDelete = false

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Picker("Sex", selection: $sex) { ForEach(Sex.allCases) { Text($0.label).tag($0) } }
                    DatePicker("Date of birth", selection: $birthDate, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Height in cm") { TextField("Optional", text: $height).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                } footer: {
                    Text("Sex and age set the automatic ranges. You can replace any range with your own.")
                }
                Section {
                    Picker("Diet", selection: $diet) { ForEach(Diet.allCases) { Text($0.label).tag($0) } }
                } footer: {
                    Text("\(diet.explanation) Food suggestions in the assessments follow this.")
                }
                Section {
                    NavigationLink {
                        BackgroundPicker(chosen: $backgrounds)
                    } label: {
                        LabeledContent("Ethnic background", value: backgrounds.isEmpty ? tr("Not given")
                            : Background.allCases.filter(backgrounds.contains).map(\.label).joined(separator: ", "))
                    }
                } footer: {
                    Text("Optional. Some blood values and risks differ between groups. This adds notes to your results, but never changes a range. It stays on your phone, and is part of a backup or of a person you share.")
                }
                Section {
                    if sex == .female { Toggle("Pregnant now", isOn: $isPregnant) }
                    NavigationLink {
                        ConditionPicker(chosen: $conditions)
                    } label: {
                        LabeledContent("Known illnesses", value: conditions.isEmpty ? tr("None given")
                            : Condition.allCases.filter(conditions.contains).map(\.label).joined(separator: ", "))
                    }
                } footer: {
                    Text(sex == .female ? tr("Optional. In pregnancy, the automatic ranges and most suggestions are switched off, because they do not fit.") : tr("Optional. Adds notes and warnings that fit an illness a doctor has found."))
                }
                if profile != nil { Button("Delete this person", role: .destructive) { asksToDelete = true } }
            }
            .formBackground()
            .navigationTitle(profile == nil ? tr("New person") : tr("Edit person"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = profile ?? Profile(name: trimmed, sex: sex, birthDate: birthDate)
                        saved.name = trimmed
                        saved.sex = sex
                        saved.birthDate = birthDate
                        saved.diet = diet
                        saved.backgrounds = backgrounds.isEmpty ? nil : Background.allCases.filter(backgrounds.contains)
                        saved.isPregnant = sex == .female && isPregnant ? true : profile?.isPregnant == nil ? nil : false
                        saved.conditions = conditions.isEmpty ? (profile?.conditions == nil ? nil : []) : Condition.allCases.filter(conditions.contains)
                        saved.heightCm = Num.parse(height, commaDecimal: true).flatMap { (40...250).contains($0) ? $0 : nil }
                        store.save(saved)
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .confirmationDialog("Delete this person and all their tests?", isPresented: $asksToDelete, titleVisibility: .visible) {
                Button("Delete everything for \(trimmed)", role: .destructive) {
                    guard let profile else { return }
                    Reminders.cancel(store.data.reminders.filter { $0.profileID == profile.id })
                    dismiss()
                    store.delete(profile)
                }
            }
            .onAppear {
                // Coming back from the background page must not undo changes.
                guard let profile, !isReady else { return }
                isReady = true
                name = profile.name
                sex = profile.sex
                birthDate = profile.birthDate
                diet = profile.eating
                backgrounds = Set(profile.backgrounds ?? [])
                conditions = Set(profile.conditions ?? [])
                isPregnant = profile.expects
                height = profile.heightCm.map { Num.text($0) } ?? ""
            }
        }
    }
}

/// Several can be chosen, as many people have more than one background.
struct BackgroundPicker: View {
    @Binding var chosen: Set<Background>

    var body: some View {
        Form {
            Section {
                ForEach(Background.allCases) { background in
                    Toggle(background.label, isOn: Binding(
                        get: { chosen.contains(background) },
                        set: { isOn in
                            if isOn { chosen.insert(background) } else { chosen.remove(background) }
                        }
                    ))
                }
            } footer: {
                Text("Choose all that fit your parents and grandparents, or none if you prefer not to say. The notes describe averages of large groups and can be wrong for one person.")
            }
        }
        .formBackground()
        .navigationTitle("Ethnic background")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ConditionPicker: View {
    @Binding var chosen: Set<Condition>

    var body: some View {
        Form {
            Section {
                ForEach(Condition.allCases) { condition in
                    Toggle(condition.label, isOn: Binding(
                        get: { chosen.contains(condition) },
                        set: { isOn in if isOn { chosen.insert(condition) } else { chosen.remove(condition) } }
                    ))
                }
            } footer: {
                Text("Only choose what a doctor has diagnosed. It stays on your phone, and is part of a backup or of a person you share.")
            }
        }
        .formBackground()
        .navigationTitle("Known illnesses")
        .navigationBarTitleDisplayMode(.inline)
    }
}
