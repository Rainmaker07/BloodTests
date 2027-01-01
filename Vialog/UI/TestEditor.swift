import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var scanTask: Task<Void, Never>?
    /// "Page 2 of 12", once there is more than one.
    @State private var scanPage: (page: Int, total: Int)?
    /// Everything as first shown, to ask before discarding only if something changed.
    @State private var untouched: Snapshot?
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
                    Text("The country sets the usual units, which you can change for each value. Switch on Fasting if you had not eaten for at least 8 hours, as the sugar limits depend on it.")
                }
                Section("Scan a report") {
                    if isScanning {
                        HStack {
                            ProgressView()
                            if let scanPage, scanPage.total > 1 {
                                Text("Reading page \(scanPage.page) of \(scanPage.total)")
                            } else {
                                Text("Reading on this phone")
                            }
                            Spacer()
                            Button("Stop") { scanTask?.cancel() }.buttonStyle(.borderless)
                        }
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
                    Button("Cancel", role: .cancel) { if hasChanges { asksToDiscard = true } else { close() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(drafts.isEmpty || isScanning) }
            }
            .confirmationDialog("Close without saving?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { close() }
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
        .interactiveDismissDisabled(hasChanges || isScanning)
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

    /// What a person can change here.
    private struct Snapshot: Equatable {
        var date: Date, country: LabCountry, texts: [String], flags: [Bool], cycleDay: Int, personID: UUID?
        var rows: [[String]], attachments: [Attachment]
    }

    private var snapshot: Snapshot {
        Snapshot(date: date, country: country, texts: [place, title, note], flags: [fasting, isPregnant], cycleDay: cycleDay, personID: personID,
                 rows: drafts.map { [$0.markerID, $0.value, $0.unit, $0.low, $0.high, $0.finding?.rawValue ?? "", $0.bound?.rawValue ?? "", $0.text ?? ""] },
                 attachments: attachments)
    }

    private var hasChanges: Bool { untouched.map { $0 != snapshot } ?? false }

    private func close() {
        scanTask?.cancel()
        dismiss()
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
        untouched = snapshot
    }

    private func scan(_ load: @escaping @MainActor () async throws -> [ReportSource]) {
        isScanning = true
        scanPage = nil
        scanTask = Task { @MainActor in
            defer { isScanning = false }
            do {
                let sources = try await load()
                guard !sources.isEmpty else { throw ReportScanner.Failure.unreadable }
                let report = try await ReportScanner.read(sources) { page, total in
                    Task { @MainActor in scanPage = (page, total) }
                }
                let lines = report.lines, country = country, markers = store.allMarkers, sex = profile?.sex
                let (read, info) = await Task.detached(priority: .userInitiated) {
                    (LabParser.read(lines, country: country, sex: sex, markers: markers), ReportInfo.find(in: lines))
                }.value
                try Task.checkCancellation()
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
                    let found = new.count == 1 ? tr("Found 1 new result.") : tr("Found \(new.count) new results.")
                    let closer = unsure == 0 ? "" : unsure == 1 ? tr("1 needs a closer look.") + " " : tr("\(unsure) need a closer look.") + " "
                    message = "\(found) \(closer)\(use(info))" + tr("Compare every value with your report before saving.")
                }
                if !read.unread.isEmpty {
                    message = (message ?? "") + tr(" \(read.unread.count) \(read.unread.count == 1 ? tr("row was") : tr("rows were")) not read. You find them below the results.")
                }
                if report.skippedPages > 0 {
                    message = (message ?? "") + tr(" Only the first \(ReportScanner.maximumPages) pages of a document are read. \(report.skippedPages) were left out.")
                }
            } catch is CancellationError {
                // Stopped by the person, so there is nothing to report.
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
