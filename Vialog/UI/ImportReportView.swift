import SwiftUI

extension Bundle {
    var version: String {
        "\(infoDictionary?["CFBundleShortVersionString"] ?? "?") (\(infoDictionary?["CFBundleVersion"] ?? "?"))"
    }
}

/// Shows the whole report before anything leaves the phone.
struct ImportReportView: View {
    @Environment(\.dismiss) private var dismiss
    let report: ImportReport
    @State private var showsNumbers = false
    @State private var text = ""
    @State private var file: SharedFile?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Names, addresses, dates and ID numbers are removed where Vialog recognises them. Read it through before you share it. Nothing is sent on its own.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle("Include numbers", isOn: $showsNumbers)
                    if let error { Text(error).foregroundStyle(Color.outside) }
                    if text.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                    // Line by line, so that long reports stay quick.
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Import report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Share report", systemImage: "square.and.arrow.up", action: share).disabled(text.isEmpty) }
            }
            .task(id: showsNumbers) {
                text = ""
                let report = report, shows = showsNumbers
                let made = await Task.detached(priority: .userInitiated) { report.text(showsNumbers: shows) }.value
                if !Task.isCancelled { text = made }
            }
            .sheet(item: $file) { file in
                ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
            }
        }
    }

    private func share() {
        let url = URL.temporaryDirectory.appending(path: "Vialog import report.txt")
        do {
            try Data(text.utf8).write(to: url, options: [.atomic, .completeFileProtection])
            file = SharedFile(url: url)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
