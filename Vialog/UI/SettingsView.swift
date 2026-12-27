import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    @State private var editedProfile: Profile?
    @State private var addsProfile = false
    @State private var addsReminder = false
    @State private var icon = UIApplication.shared.alternateIconName

    var body: some View {
        NavigationStack {
            Form {
                people
                appearance
                data
                more
            }
            .formBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $editedProfile) { ProfileEditor(profile: $0) }
            .sheet(isPresented: $addsProfile) { ProfileEditor(profile: nil) }
            .sheet(isPresented: $addsReminder) { ReminderEditor() }
        }
    }

    private var people: some View {
        Section("People") {
            ForEach(Array(store.data.profiles.enumerated()), id: \.element.id) { index, profile in
                Button { editedProfile = profile } label: { PersonRow(profile: profile, color: index % 2 == 0 ? .brand : .purple) }
            }
            Button("Add a person", systemImage: "plus") { addsProfile = true }
        }
    }

    private var appearance: some View {
        Section {
            Picker(selection: Binding(
                get: { store.data.displayCountry },
                set: { country in store.update { $0.displayCountry = country; $0.displayUnits = [:] } }
            )) {
                ForEach([LabCountry.germany, .uk, .india]) { Text($0.label).tag($0) }
            } label: {
                Label("Units", systemImage: "ruler").labelStyle(SettingIcon(color: .blue))
            }
            NavigationLink { RangeBarSettings() } label: {
                LabeledContent { Text(barStyle.label) } label: {
                    Label("Range bar", systemImage: "slider.horizontal.below.rectangle").labelStyle(SettingIcon(color: .green))
                }
            }
            NavigationLink { AppIconSettings(chosen: $icon) } label: {
                LabeledContent { Text(AppIconSettings.label(of: icon)) } label: {
                    Label("App icon", systemImage: "app.badge").labelStyle(SettingIcon(color: .brand))
                }
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Changing the units resets units you chose for single markers.")
        }
    }

    private var data: some View {
        Section("Privacy and data") {
            LockToggle(iconColor: .green)
            NavigationLink { SharingSettings() } label: {
                Label("Share with another phone", systemImage: "square.and.arrow.up").labelStyle(SettingIcon(color: .blue))
            }
            NavigationLink { BackupView() } label: {
                Label("Backup and restore", systemImage: "archivebox").labelStyle(SettingIcon(color: .orange))
            }
            NavigationLink { ExportSettings() } label: {
                Label("Export as a table", systemImage: "tablecells").labelStyle(SettingIcon(color: .gray))
            }
        }
    }

    private var more: some View {
        Section("More") {
            Button { addsReminder = true } label: {
                Label("Add a retest reminder", systemImage: "bell").labelStyle(SettingIcon(color: .red)).foregroundStyle(Color.primary)
            }
            if !store.data.customMarkers.isEmpty {
                NavigationLink { OwnMarkerSettings() } label: {
                    LabeledContent { Text("\(store.data.customMarkers.count)") } label: {
                        Label("Your own markers", systemImage: "plus").labelStyle(SettingIcon(color: .purple))
                    }
                }
            }
            NavigationLink { AboutRanges() } label: {
                Label("About ranges", systemImage: "info").labelStyle(SettingIcon(color: .gray))
            }
        }
    }
}

/// A white symbol on a coloured square, to find a setting at a glance.
private struct SettingIcon: LabelStyle {
    let color: Color
    @ScaledMetric var size: CGFloat = 29

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: size / 4, style: .continuous))
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

private struct PersonRow: View {
    let profile: Profile
    let color: Color
    @ScaledMetric var size: CGFloat = 34

    var body: some View {
        HStack(spacing: 12) {
            Text(profile.name.prefix(1).uppercased())
                .font(.headline).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(profile.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                Text("\(profile.sex.label), \(profile.age(on: .now))").font(.footnote).foregroundStyle(Color.primary.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.3))
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct RangeBarSettings: View {
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    private let exampleUnit = UnitOption(symbol: "", factor: 1, offset: 0)
    private let example = RangeScale(Evaluation(value: 91, range: ValueRange(low: 80, high: 100), origin: .automatic))

    var body: some View {
        Form {
            Section {
                ForEach(BarStyle.allCases) { style in
                    Button { barStyle = style } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(style.label)
                                Spacer()
                                if barStyle == style { Image(systemName: "checkmark").foregroundStyle(Color.brand) }
                            }
                            if let example { RangeBar(scale: example, unit: exampleUnit, style: style).accessibilityHidden(true) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(barStyle == style ? .isSelected : [])
                }
            } footer: {
                Text("Green is the middle of the normal range. Yellow is still normal, but near a limit. Orange is outside.")
            }
        }
        .formBackground()
        .navigationTitle("Range bar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AppIconSettings: View {
    @Binding var chosen: String?

    private static let icons: [(name: String?, label: String)] = [(nil, tr("Two drops")), ("IconDrop", tr("Glass drop")), ("IconVial", tr("Vial"))]

    static func label(of name: String?) -> String { icons.first { $0.name == name }?.label ?? "" }

    var body: some View {
        Form {
            ForEach(Self.icons, id: \.label) { option in
                Button {
                    Task {
                        try? await UIApplication.shared.setAlternateIconName(option.name)
                        chosen = UIApplication.shared.alternateIconName
                    }
                } label: {
                    HStack {
                        Text(option.label).foregroundStyle(Color.primary)
                        Spacer()
                        if chosen == option.name { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                    }
                }
            }
        }
        .formBackground()
        .navigationTitle("App icon")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SharingSettings: View {
    @Environment(Store.self) private var store
    @State private var sharedProfile: Profile?
    @State private var receives = false
    @State private var incoming: IncomingFile?
    @State private var receiveError: String?

    var body: some View {
        Form {
            Section {
                ForEach(store.data.profiles) { profile in
                    Button("Send \(profile.name)", systemImage: "square.and.arrow.up") { sharedProfile = profile }
                }
                Button("Open a received file", systemImage: "square.and.arrow.down") { receives = true }
            } footer: {
                Text(receiveError ?? tr("Sends one person as an encrypted file, for example by AirDrop. The other phone merges it with what it already has."))
                    .foregroundStyle(receiveError == nil ? Color.secondary : Color.outside)
            }
        }
        .formBackground()
        .navigationTitle("Share with another phone")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sharedProfile) { SharePersonView(profile: $0) }
        .sheet(item: $incoming) { ReceivePersonView(file: $0) }
        .fileImporter(isPresented: $receives, allowedContentTypes: [.data]) { result in
            do {
                incoming = try IncomingFile(url: result.get())
                receiveError = nil
            } catch {
                receiveError = error.localizedDescription
            }
        }
    }
}

private struct ExportSettings: View {
    @Environment(Store.self) private var store
    @State private var table: SharedFile?

    var body: some View {
        Form {
            Section {
                ForEach(store.data.profiles) { profile in
                    Button("Table of \(profile.name)'s results", systemImage: "tablecells") {
                        do { table = SharedFile(url: try CSVExport.file(profile: profile, store: store)) } catch { store.saveError = error.localizedDescription }
                    }
                }
            } header: {
                Text("Export for Numbers or Excel")
            } footer: {
                Text("This CSV file is not encrypted. Anyone who gets it can read it.")
            }
        }
        .formBackground()
        .navigationTitle("Export as a table")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $table) { file in
            ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
        }
    }
}

private struct OwnMarkerSettings: View {
    @Environment(Store.self) private var store
    @State private var editedMarker: CustomMarker?

    var body: some View {
        Form {
            ForEach(store.data.customMarkers) { marker in
                Button { editedMarker = marker } label: { LabeledContent(marker.name, value: marker.unit).foregroundStyle(Color.primary) }
            }
        }
        .formBackground()
        .navigationTitle("Your own markers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editedMarker) { CustomMarkerEditor(marker: $0) }
    }
}

private struct AboutRanges: View {
    var body: some View {
        Form {
            Text("Automatic ranges are typical adult values and common decision limits by sex and age. They are not checked against your lab, and do not cover children or pregnancy. The range on your lab report always takes priority.")
            Text("Vialog does not diagnose or recommend treatment.")
        }
        .formBackground()
        .navigationTitle("About ranges")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Turns the lock on or off, after checking that Face ID or the passcode works.
struct LockToggle: View {
    /// The colour of the square behind the symbol in Settings. Without one, only the symbol shows.
    var iconColor: Color?
    @AppStorage(AppLock.settingKey) private var isOn = false

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in
            Task { if await AppLock.authenticate(on ? tr("Turn on the lock") : tr("Turn off the lock")) { isOn = on } }
        })) {
            // The style has to sit on the label itself, as a toggle does not pass it on in a form.
            if let iconColor {
                Label("Lock with Face ID", systemImage: "faceid").labelStyle(SettingIcon(color: iconColor))
            } else {
                Label("Lock with Face ID", systemImage: "faceid")
            }
        }
    }
}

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

struct ReminderEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var date: Date
    @State private var denied = false

    init(title: String = tr("Repeat blood test"), date: Date? = nil) {
        _title = State(initialValue: title)
        _date = State(initialValue: date ?? Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Reminder", text: $title)
                    DatePicker("When", selection: $date, in: Date.now...)
                } footer: {
                    Text(denied ? tr("Notifications are off. Allow them for Vialog in the Settings app, then try again.")
                                : tr("The notification does not show what the reminder is about."))
                }
            }
            .formBackground()
            .navigationTitle("Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let profile = store.profile else { return }
                        let reminder = Reminder(profileID: profile.id, title: title, date: date)
                        Task {
                            guard await Reminders.schedule(reminder) else { denied = true; return }
                            if store.update({ $0.reminders.append(reminder) }) { dismiss() } else { Reminders.cancel([reminder]) }
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// False on the first start, when there is nothing to back up yet.
    var canCreate = true
    @State private var password = ""
    @State private var repeated = ""
    @State private var restorePassword = ""
    @State private var file: BackupFile?
    @State private var includesReports = true
    @State private var exports = false
    @State private var imports = false
    @State private var isWorking = false
    @State private var restored: AppData?
    @State private var asksToReplace = false
    @State private var message: String?

    var body: some View {
        Form {
            if canCreate {
                Section {
                    SecureField("Password", text: $password).textContentType(.newPassword)
                    SecureField("Repeat password", text: $repeated).textContentType(.newPassword)
                    if !store.data.attachments.isEmpty {
                        Toggle("Include original reports (\(store.reports.size(of: store.data.attachments).formatted(.byteCount(style: .file))))", isOn: $includesReports)
                    }
                    Button("Create backup file", action: create)
                        .disabled(password.count < Backup.minimumPasswordLength || password != repeated || isWorking)
                } header: {
                    Text("Back up")
                } footer: {
                    Text("At least \(Backup.minimumPasswordLength) characters. Without the password nobody can open the file, including you.")
                }
            }
            Section {
                SecureField("Backup password", text: $restorePassword).textContentType(.password)
                Button("Choose backup file") { imports = true }.disabled(restorePassword.isEmpty || isWorking)
            } header: {
                Text("Restore")
            } footer: {
                Text("Restoring replaces everything now in the app.")
            }
            if isWorking { HStack { ProgressView(); Text("Working") } }
        }
        .formBackground()
        .navigationTitle(canCreate ? tr("Backup and restore") : tr("Restore a backup"))
        .toolbar { if !canCreate { ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } } } }
        .fileExporter(isPresented: $exports, document: file, contentType: .data,
                      defaultFilename: "Vialog \(Date.now.formatted(.iso8601.year().month().day())).vialog") { result in
            file = nil
            switch result {
            case .success:
                password = ""
                repeated = ""
                message = tr("Backup saved. Keep the password somewhere safe.")
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $imports, allowedContentTypes: [.data], onCompletion: open)
        .confirmationDialog("Replace everything in the app?", isPresented: $asksToReplace, titleVisibility: .visible, presenting: restored) { data in
            Button("Replace with \(data.profiles.count) people and \(data.tests.count) tests", role: .destructive) {
                do {
                    guard try store.restore(data) else { return }
                    restorePassword = ""
                    message = tr("Backup restored.")
                    Task { 
                        await Reminders.rescheduleAll(data.reminders)
                        await Reminders.syncDaily(data.intakes ?? [])
                    }
                } catch {
                    message = error.localizedDescription
                }
            }
        }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func create() {
        var data = store.data
        if includesReports, !data.attachments.isEmpty { data.reportFiles = store.reports.contents(of: data.attachments) }
        let content = data, password = password
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do {
                file = BackupFile(data: try await Task.detached { try Backup.encrypt(content, password: password) }.value)
                exports = true
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func open(_ result: Result<URL, Error>) {
        let password = restorePassword
        isWorking = true
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let contents = try Data(picked: result.get())
                restored = try await Task.detached { try Backup.decrypt(contents, password: password) }.value
                asksToReplace = true
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
