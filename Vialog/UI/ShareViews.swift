import SwiftUI
import UniformTypeIdentifiers

/// A file another phone sent, already read into memory.
struct IncomingFile: Identifiable {
    let id = UUID()
    let data: Data

    init(data: Data) { self.data = data }

    /// Reads the file and removes the copy iOS puts into the app's inbox.
    init(url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        data = try Data(contentsOf: url)
        if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
    }
}

/// Makes the encrypted file for one person and shows its code.
struct SharePersonView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let profile: Profile
    @State private var code = PersonFile.newCode()
    @State private var file: SharedFile?
    @State private var includesReports = false
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Your partner gets \(profile.name) with all tests, supplements and medicines in their own Vialog. Send the file again after a new test, and only what changed is added.")
                }
                Section {
                    Text(code).font(.system(.title, design: .monospaced).bold()).textSelection(.enabled)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(code.map(String.init).joined(separator: " "))
                } header: {
                    Text("Code")
                } footer: {
                    Text("The other phone asks for this code. Tell it in person or on the phone, not in the same message as the file.")
                }
                if !attachments.isEmpty {
                    Section {
                        Toggle("Include original reports", isOn: $includesReports)
                    } footer: {
                        Text("Adds \(store.reports.size(of: attachments).formatted(.byteCount(style: .file))). Reports can show an address or insurance number.")
                    }
                }
                Section {
                    Button(action: share) {
                        HStack {
                            Label("Send file", systemImage: "square.and.arrow.up")
                            if isWorking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isWorking)
                } footer: {
                    Text(error ?? "Choose AirDrop, then your partner's phone. The other phone needs this version of Vialog or a newer one.")
                        .foregroundStyle(error == nil ? Color.secondary : Color.outside)
                }
            }
            .formBackground()
            .navigationTitle("Share \(profile.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $file) { file in
                ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
            }
        }
    }

    private var attachments: [Attachment] { store.tests(for: profile).flatMap { $0.attachments ?? [] } }

    private func share() {
        let files = includesReports ? store.reports.contents(of: attachments) : nil
        let person = PersonFile(profile: profile, data: store.data, reportFiles: files), code = code
        isWorking = true
        error = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                let contents = try await Task.detached { try person.encrypted(code: code) }.value
                // No name in the file name, as it can show up on other screens.
                let day = Date.now.formatted(.iso8601.year().month().day())
                let url = URL.temporaryDirectory.appending(path: "Vialog \(day).\(PersonFile.fileExtension)")
                try contents.write(to: url, options: [.atomic, .completeFileProtection])
                file = SharedFile(url: url)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// Opens a received person and adds it to this phone.
struct ReceivePersonView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let file: IncomingFile
    @State private var code = ""
    @State private var person: PersonFile?
    /// Nil adds a new person.
    @State private var target: UUID?
    @State private var isWorking = false
    @State private var error: String?
    @State private var result: PersonFile.Counts?

    var body: some View {
        NavigationStack {
            Form {
                if let result, let person {
                    Section {
                        Label("\(person.profile.name) is up to date", systemImage: "checkmark.circle.fill").foregroundStyle(Color.inRange)
                        LabeledContent("New tests", value: "\(result.added)")
                        LabeledContent("Updated tests", value: "\(result.updated)")
                        LabeledContent("Already here", value: "\(result.unchanged)")
                    }
                } else if let person {
                    preview(person)
                } else {
                    Section {
                        TextField("Code", text: $code)
                            .font(.system(.title3, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .onSubmit(open)
                        Button(action: open) {
                            HStack {
                                Text("Open")
                                if isWorking { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(PersonFile.clean(code).isEmpty || isWorking)
                    } footer: {
                        Text(error ?? "The sender sees this code in Vialog. You can leave out the dashes.")
                            .foregroundStyle(error == nil ? Color.secondary : Color.outside)
                    }
                }
            }
            .formBackground()
            .navigationTitle("Received person")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if result == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                } else {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            }
        }
        .interactiveDismissDisabled(isWorking)
    }

    @ViewBuilder
    private func preview(_ person: PersonFile) -> some View {
        let known = person.match(in: store.data)
        Section {
            LabeledContent("Name", value: person.profile.name)
            LabeledContent("Tests", value: "\(person.tests.count)")
            LabeledContent("Supplements and medicines", value: "\(person.intakes.count)")
        }
        Section {
            if known == nil, !store.data.profiles.isEmpty {
                Picker("Add as", selection: $target) {
                    Text("New person").tag(UUID?.none)
                    ForEach(store.data.profiles) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            Button(known == nil ? "Add" : "Update \(known?.name ?? "")") { add(person, known: known) }
        } footer: {
            Text(error ?? (known == nil
                ? "If this person is already on your phone, choose them under \"Add as\". A test entered on both phones is kept only once."
                : "New tests are added and changed ones updated. Nothing is deleted."))
                .foregroundStyle(error == nil ? Color.secondary : Color.outside)
        }
    }

    private func open() {
        let contents = file.data, code = code
        guard !isWorking, !PersonFile.clean(code).isEmpty else { return }
        isWorking = true
        error = nil
        Task { @MainActor in
            defer { isWorking = false }
            do {
                person = try await Task.detached { try PersonFile.open(contents, code: code) }.value
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func add(_ person: PersonFile, known: Profile?) {
        do {
            result = try store.add(person, as: known?.id ?? target)
            if result == nil { error = store.saveError }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
