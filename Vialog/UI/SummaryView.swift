import SwiftUI

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// Collects questions and makes the PDF for a doctor visit.
struct SummaryView: View {
    @Environment(Store.self) private var store
    @State private var questions = ""
    @State private var includesNormal = false
    /// The person these questions belong to, as another one can be selected meanwhile.
    @State private var ownerID: UUID?
    @State private var file: SharedFile?
    @State private var error: String?

    var body: some View {
        Form {
            if let profile = store.profile {
                // The questions come in when the PDF is made, so typing stays fast.
                let summary = DoctorSummary.make(profile: profile, store: store, questions: "")
                Section {
                    LabeledContent("Outside their range", value: "\(summary.outside.count)")
                    LabeledContent("Supplements and medicines", value: "\(summary.taking.count)")
                    Toggle("Also list values in range", isOn: $includesNormal)
                } header: {
                    Text(profile.name)
                } footer: {
                    Text("Uses the latest value of each marker, with up to \(DoctorSummary.earlierCount) earlier ones.")
                }
                Section {
                    TextField("One question per line", text: $questions, axis: .vertical).lineLimit(4...12)
                } header: {
                    Text("Your questions")
                } footer: {
                    Text("They are kept until you delete them.")
                }
                Section {
                    Button("Create PDF", systemImage: "doc.richtext") { create(profile) }
                } footer: {
                    if let error { Text(error).foregroundStyle(Color.outside) }
                }
            }
        }
        .formBackground()
        .navigationTitle("Doctor summary")
        .onAppear {
            ownerID = store.profile?.id
            questions = store.profile?.questions ?? ""
        }
        .onDisappear(perform: keepQuestions)
        .sheet(item: $file) { file in
            ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
        }
    }

    private func create(_ profile: Profile) {
        keepQuestions()
        let summary = DoctorSummary.make(profile: profile, store: store, questions: questions)
        do {
            file = SharedFile(url: try SummaryPDF.make(summary, includesNormal: includesNormal))
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func keepQuestions() {
        guard var profile = store.data.profiles.first(where: { $0.id == ownerID }) else { return }
        let text = questions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != profile.questions ?? "" else { return }
        profile.questions = text.isEmpty ? nil : text
        store.save(profile)
    }
}

enum SummaryPDF {
    static func make(_ summary: DoctorSummary, includesNormal: Bool) throws -> URL {
        func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
        return try PDFWriter.write(named: tr("Blood test summary \(Date.now.formatted(.iso8601.year().month().day()))")) { pdf in
            pdf.text(tr("Blood test summary"), size: 22, bold: true, gap: 6)
            pdf.text(summary.person)
            pdf.text(summary.period)
            pdf.text(tr("Created on \(day(.now))"), color: .darkGray)
            if !summary.questions.isEmpty {
                pdf.heading(tr("Questions"))
                for (index, question) in summary.questions.enumerated() { pdf.text("\(index + 1). \(question)", size: 11.5) }
            }
            pdf.heading(tr("Outside their range"))
            if summary.outside.isEmpty { pdf.text(tr("None of the latest values.")) }
            for row in summary.outside {
                pdf.reserve(48)
                pdf.text("\(row.name): \(row.latest), \(row.status.lowercasedFirst)", size: 11.5, bold: true, gap: 1)
                pdf.text(tr("Range \(row.range). Tested \(day(row.date))."), gap: 1)
                pdf.text(row.earlier.isEmpty ? tr("No earlier result.") : tr("Before: \(row.earlier.joined(separator: ", "))"), color: .darkGray, gap: 8)
            }
            if !summary.older.isEmpty {
                pdf.heading(tr("Older results outside their range"))
                for row in summary.older { pdf.text("\(row.name): \(row.latest), \(row.status.lowercasedFirst) (\(day(row.date)))", gap: 2) }
            }
            pdf.heading(tr("Supplements and medicines"))
            if summary.taking.isEmpty { pdf.text(tr("None entered.")) }
            for item in summary.taking { pdf.text(item) }
            if !summary.body.isEmpty {
                pdf.heading(tr("Measured at home"))
                for item in summary.body { pdf.text(item) }
            }
            if includesNormal, !summary.normal.isEmpty {
                pdf.heading(tr("Other latest values"))
                for row in summary.normal {
                    pdf.text("\(row.name): \(row.latest) (\(row.status == RangeStatus.normal.label ? row.range : tr("no range")), \(day(row.date)))", size: 9.5, gap: 2)
                }
            }
            pdf.space(12)
            pdf.text(tr("Entered by hand or scanned in Vialog. Please check against the original lab reports."), size: 9, color: .darkGray)
        }
    }
}
