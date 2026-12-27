import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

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

struct TestEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let test: BloodTest?

    @State private var date = Date.now
    @State private var country = LabCountry.germany
    @State private var place = ""
    @State private var title = ""
    @State private var note = ""
    @State private var fasting = false
    @State private var isPregnant = false
    @State private var cycleDay = 0
    @State private var drafts: [DraftResult] = []
    @State private var attachments: [Attachment] = []
    /// Scanned here but not saved yet.
    @State private var originals: [UUID: Data] = [:]
    @AppStorage("keepsReports") private var keepsReports = true
    @State private var isReady = false

    @State private var picksMarker = false
    @State private var showsCamera = false
    @State private var showsPhotos = false
    @State private var showsFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isScanning = false
    @State private var message: String?
    @State private var asksToDiscard = false
    @State private var pickedDate = false
    @State private var duplicate: BloodTest?
    @State private var asksAboutDuplicate = false

    /// Set once someone picks another person here.
    @State private var personID: UUID?
    /// The pages just scanned, or those kept with the test.
    @State private var pages: [Data] = []
    @State private var showsPages = false
    private struct UnreadRow: Identifiable, Hashable {
        let text: String
        var id: String { text }
    }
    @State private var unread: [UnreadRow] = []
    @State private var pickedRow: UnreadRow?
    /// What the last scan read, to export if something is missing.
    @State private var importReport: ImportReport?
    @State private var showsImportReport = false

    /// A saved test stays with its person, whoever is selected.
    private var profile: Profile? {
        store.data.profiles.first { $0.id == personID } ?? test.flatMap(store.owner) ?? store.profile
    }

    var body: some View {
        NavigationStack {
            Form {
                if store.data.profiles.count > 1 {
                    Section {
                        Picker("Person", selection: Binding(get: { profile?.id }, set: { personID = $0 })) {
                            ForEach(store.data.profiles) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                Section {
                    DatePicker("Date", selection: Binding(get: { date }, set: { date = $0; pickedDate = true }), in: ...max(Date.now, date), displayedComponents: .date)
                    Picker("Lab country", selection: $country) { ForEach(LabCountry.allCases) { Text($0.label).tag($0) } }
                    TextField("Place, such as the lab, clinic or city", text: $place)
                    Toggle("Fasting", isOn: $fasting)
                    if profile?.sex == .female {
                        Toggle("Pregnant at the time", isOn: $isPregnant)
                        if !isPregnant {
                            Picker("Day of the cycle", selection: $cycleDay) {
                                Text("Not given").tag(0)
                                ForEach(1...60, id: \.self) { Text("Day \($0)").tag($0) }
                            }
                        }
                    }
                    TextField("Title (optional)", text: $title)
                    TextField("Notes, such as illness or medication", text: $note, axis: .vertical)
                } footer: {
                    Text("The country sets the usual units, which you can change for each value.")
                }
                Section("Scan a report") {
                    if isScanning {
                        HStack { ProgressView(); Text("Reading on this phone") }
                    } else {
                        if DocumentCamera.isAvailable { Button("Camera", systemImage: "camera") { showsCamera = true } }
                        Button("Photos", systemImage: "photo") { showsPhotos = true }
                        Button("PDF or image file", systemImage: "doc") { showsFiles = true }
                    }
                    if let importReport, !isScanning {
                        Button("Check what was read", systemImage: "doc.text.magnifyingglass") { showsImportReport = true }
                            .sheet(isPresented: $showsImportReport) { ImportReportView(report: importReport) }
                    }
                    Toggle("Keep the original report", isOn: $keepsReports)
                    ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                        Label("\(attachment.label) \(index + 1)", systemImage: attachment.symbol)
                    }
                    .onDelete { attachments.remove(atOffsets: $0) }
                    if !pages.isEmpty || !attachments.isEmpty {
                        Toggle("Show the report while checking", isOn: $showsPages)
                    }
                }
                Section {
                    ForEach($drafts) { $draft in
                        if let marker = store.marker(draft.markerID) {
                            DraftRow(draft: $draft, marker: marker, profile: profile, date: date, country: country,
                                     used: Set(drafts.map(\.markerID)).subtracting([draft.markerID]))
                        }
                    }
                    .onDelete { drafts.remove(atOffsets: $0) }
                    Button("Add a marker", systemImage: "plus") { picksMarker = true }
                } header: {
                    Text("Results")
                } footer: {
                    Text("Tap a name if the scan picked the wrong marker. Swipe a result to remove it.")
                }
                if !unread.isEmpty {
                    Section {
                        ForEach(unread) { row in
                            Button { pickedRow = row } label: {
                                Text(row.text).font(.subheadline).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                            }
                        }
                        .onDelete { unread.remove(atOffsets: $0) }
                    } header: {
                        Text("Rows that were not read")
                    } footer: {
                        Text("These look like results, but the marker is not known. Tap a row to choose it. These rows are not saved.")
                    }
                }
            }
            .formBackground()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top) {
                if showsPages, !pages.isEmpty {
                    ReportPreview(pages: pages)
                        .frame(height: 240)
                        .background(.regularMaterial)
                        .clipShape(.rect(cornerRadius: 20))
                        .padding(.horizontal, 12)
                        .accessibilityLabel("The scanned report")
                }
            }
            .onChange(of: showsPages) {
                guard showsPages, pages.isEmpty else { return }
                let kept = store.reports.contents(of: attachments)
                pages = attachments.compactMap { kept[$0.fileName] }
            }
            .navigationTitle(test == nil ? tr("Add blood test") : tr("Edit blood test"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if drafts.isEmpty { dismiss() } else { asksToDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(drafts.isEmpty || isScanning) }
            }
            .confirmationDialog("Close without saving?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
            }
            .confirmationDialog("This test may already be saved", isPresented: $asksAboutDuplicate, titleVisibility: .visible, presenting: duplicate) { _ in
                Button("Save anyway") { save(evenIfDuplicate: true) }
            } message: { other in
                Text("The test from \(other.date.formatted(date: .long, time: .omitted)) has the same values.")
            }
            .alert("Please check", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
        .interactiveDismissDisabled(!drafts.isEmpty)
        .onAppear(perform: fill)
        .sheet(isPresented: $picksMarker) {
            MarkerPicker(used: Set(drafts.map(\.markerID))) { drafts.append(DraftResult(marker: $0, country: country)) }
        }
        .sheet(item: $pickedRow) { row in
            MarkerPicker(used: Set(drafts.map(\.markerID))) { add($0, from: row) }
        }
        .fullScreenCover(isPresented: $showsCamera) {
            DocumentCamera { images in
                scan { images.map(ReportSource.picture) }
            }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $showsPhotos, selection: $photos, maxSelectionCount: 10, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            scan {
                var sources: [ReportSource] = []
                for item in items {
                    if let data = try await item.loadTransferable(type: Data.self) { sources.append(.file(data)) }
                }
                return sources
            }
        }
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.pdf, .image]) { result in
            scan {
                [.file(try Data(picked: result.get()))]
            }
        }
    }

    private func fill() {
        guard !isReady else { return }
        isReady = true
        if let test {
            date = test.date
            country = test.country
            place = test.place ?? ""
            title = test.title
            note = test.note
            fasting = test.fasting
            isPregnant = test.isPregnant == true
            cycleDay = test.cycleDay ?? 0
            drafts = test.results.map(DraftResult.init)
            attachments = test.attachments ?? []
        } else if let profile = store.profile, let last = store.tests(for: profile).first {
            country = last.country
        }
        if test == nil { isPregnant = profile?.expects == true }
    }

    private func scan(_ load: @escaping @MainActor () async throws -> [ReportSource]) {
        isScanning = true
        Task { @MainActor in
            defer { isScanning = false }
            do {
                let sources = try await load()
                guard !sources.isEmpty else { throw ReportScanner.Failure.unreadable }
                let report = try await ReportScanner.read(sources)
                let lines = report.lines, country = country, markers = store.allMarkers, sex = profile?.sex
                let (read, info) = await Task.detached(priority: .userInitiated) {
                    (LabParser.read(lines, country: country, sex: sex, markers: markers), ReportInfo.find(in: lines))
                }.value
                importReport = ImportReport(lines: lines, sources: report.sources, country: country, sex: sex, markers: markers,
                                            names: store.data.profiles.map(\.name), version: Bundle.main.version)
                let found = read.results
                let new = found.filter { result in !drafts.contains { $0.markerID == result.markerID } }
                drafts += new.map(DraftResult.init)
                unread += read.unread.map(UnreadRow.init).filter { !unread.contains($0) }
                pages += report.originals.map(\.data)
                showsPages = true
                for original in report.originals where keepsReports {
                    let attachment = Attachment(kind: original.kind)
                    originals[attachment.id] = original.data
                    attachments.append(attachment)
                }
                let unsure = new.filter { $0.warning != nil }.count
                if found.isEmpty {
                    message = tr("No known markers were found. Try a flat, well-lit photo, or type the values in.")
                } else {
                    message = tr("Found \(new.count) new results. \(unsure == 0 ? "" : tr("\(unsure) need a closer look. "))\(use(info))Compare every value with your report before saving.")
                }
                if !read.unread.isEmpty {
                    message = (message ?? "") + tr(" \(read.unread.count) \(read.unread.count == 1 ? tr("row was") : tr("rows were")) not read. You find them below the results.")
                }
                if report.skippedPages > 0 {
                    message = (message ?? "") + tr(" Only the first \(ReportScanner.maximumPages) pages of a document are read. \(report.skippedPages) were left out.")
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    /// Reads the number, unit and range of a row once a person said what it is.
    private func add(_ marker: Marker, from row: UnreadRow) {
        if let parsed = LabParser.parse(row.text, as: marker, country: country) {
            drafts.append(DraftResult(parsed))
        } else {
            drafts.append(DraftResult(marker: marker, country: country))
        }
        unread.removeAll { $0 == row }
    }

    /// Fills in the printed date and lab, but never replaces what a person entered. Returns a sentence about it.
    private func use(_ info: ReportInfo) -> String {
        guard test == nil else { return "" }
        if place.isEmpty, let found = info.place { place = found }
        guard !pickedDate else { return "" }
        guard let printed = info.date else { return tr("No date was found, so please set it yourself. ") }
        date = printed
        pickedDate = true
        return tr("The date was set to \(printed.formatted(date: .long, time: .omitted)). ")
    }

    private func save(evenIfDuplicate: Bool = false) {
        guard let profile else { return }
        for index in drafts.indices {
            if let marker = store.marker(drafts[index].markerID) { drafts[index].recheck(marker) }
        }
        if let unsure = drafts.first(where: { $0.warning != nil }) {
            message = tr("\(store.marker(unsure.markerID)?.name ?? tr("A result")) still needs checking. Correct it, or tap \"Looks right\".")
            return
        }
        var results: [LabResult] = []
        for draft in drafts {
            guard let result = draft.result() else {
                message = tr("\(store.marker(draft.markerID)?.name ?? tr("A result")) has a missing or invalid number.")
                return
            }
            results.append(result)
        }
        var saved = test ?? BloodTest(profileID: profile.id, date: date, country: country)
        saved.profileID = profile.id
        saved.date = date
        saved.country = country
        let trimmedPlace = place.trimmingCharacters(in: .whitespaces)
        saved.place = trimmedPlace.isEmpty ? nil : trimmedPlace
        saved.title = title.trimmingCharacters(in: .whitespaces)
        saved.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.fasting = fasting
        let isFemale = profile.sex == .female
        saved.isPregnant = isFemale && isPregnant ? true : nil
        saved.cycleDay = isFemale && !isPregnant && cycleDay > 0 ? cycleDay : nil
        saved.results = results
        saved.attachments = attachments.isEmpty ? nil : attachments
        if test == nil, !evenIfDuplicate, let other = store.duplicate(of: saved) {
            duplicate = other
            asksAboutDuplicate = true
            return
        }
        do {
            for attachment in attachments {
                if let data = originals[attachment.id] { try store.reports.write(data, for: attachment) }
            }
        } catch {
            message = tr("The original report could not be kept. \(error.localizedDescription)")
            return
        }
        if store.save(saved) {
            // Shows the person the new test was added for.
            if test == nil, profile.id != store.profile?.id { store.select(profile) }
            store.reports.delete((test?.attachments ?? []).filter { !attachments.contains($0) })
            dismiss()
        }
    }
}

private struct DraftRow: View {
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
                ForEach(BodySystem.allCases) { system in
                    let markers = store.allMarkers.filter { marker in
                        marker.system == system && !used.contains(marker.id)
                            && (search.isEmpty || ([marker.name] + marker.aliases).contains { $0.localizedCaseInsensitiveContains(search) })
                    }
                    if !markers.isEmpty {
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
                        Text("A new unit is also used for results already saved. Their numbers do not change. Used in \(store.uses(of: marker.id)) tests.")
                    }
                }
            }
            .confirmationDialog("Delete \(trimmed) and its results in \(marker.map { store.uses(of: $0.id) } ?? 0) tests?", isPresented: $asksToDelete, titleVisibility: .visible) {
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
                        custom.range = range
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
