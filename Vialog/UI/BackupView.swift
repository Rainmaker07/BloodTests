import SwiftUI
import UniformTypeIdentifiers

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
            Button(tr("Replace with \(data.profiles.count == 1 ? tr("1 person") : tr("\(data.profiles.count) people")) and \(data.tests.count == 1 ? tr("1 test") : tr("\(data.tests.count) tests"))"), role: .destructive) {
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
