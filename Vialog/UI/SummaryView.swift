import SwiftUI
import UIKit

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
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 48
        let width = page.width - 2 * margin
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y = margin
            func attributes(_ size: CGFloat, _ bold: Bool, _ color: UIColor) -> [NSAttributedString.Key: Any] {
                [.font: UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color]
            }
            func height(_ text: String, _ size: CGFloat, _ bold: Bool) -> CGFloat {
                ceil((text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                     attributes: attributes(size, bold, .black), context: nil).height)
            }
            /// Starts a new page if the next `needed` points do not fit.
            func reserve(_ needed: CGFloat) {
                if y + needed > page.height - margin - 24 {
                    context.beginPage()
                    y = margin
                }
            }
            func draw(_ text: String, size: CGFloat = 10.5, bold: Bool = false, color: UIColor = .black, gap: CGFloat = 3) {
                let needed = height(text, size, bold)
                reserve(needed)
                (text as NSString).draw(with: CGRect(x: margin, y: y, width: width, height: needed), options: [.usesLineFragmentOrigin, .usesFontLeading],
                                        attributes: attributes(size, bold, color), context: nil)
                y += needed + gap
            }
            func heading(_ text: String) {
                y += 12
                // Never leaves a heading alone at the bottom.
                reserve(70)
                draw(text, size: 14, bold: true, gap: 6)
            }
            func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

            context.beginPage()
            draw("Blood test summary", size: 22, bold: true, gap: 6)
            draw(summary.person)
            draw(summary.period)
            draw("Created on \(day(.now))", color: .darkGray)

            if !summary.questions.isEmpty {
                heading("Questions")
                for (index, question) in summary.questions.enumerated() { draw("\(index + 1). \(question)", size: 11.5) }
            }
            heading("Outside their range")
            if summary.outside.isEmpty { draw("None of the latest values.") }
            for row in summary.outside {
                reserve(48)
                draw("\(row.name): \(row.latest), \(row.status.lowercased())", size: 11.5, bold: true, gap: 1)
                draw("Range \(row.range). Tested \(day(row.date)).", gap: 1)
                draw(row.earlier.isEmpty ? "No earlier result." : "Before: \(row.earlier.joined(separator: ", "))", color: .darkGray, gap: 8)
            }
            heading("Supplements and medicines")
            if summary.taking.isEmpty { draw("None entered.") }
            for item in summary.taking { draw(item) }
            if includesNormal, !summary.normal.isEmpty {
                heading("Other latest values")
                for row in summary.normal { draw("\(row.name): \(row.latest) (\(row.status == RangeStatus.normal.label ? row.range : "no range"), \(day(row.date)))", size: 9.5, gap: 2) }
            }
            y += 12
            draw("Entered by hand or scanned in Vialog. Please check against the original lab reports.", size: 9, color: .darkGray)
        }
        let url = URL.temporaryDirectory.appending(path: "Blood test summary \(Date.now.formatted(.iso8601.year().month().day())).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}
