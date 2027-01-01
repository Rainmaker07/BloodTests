import QuickLook
import SwiftUI

struct TestsView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let tests = store.tests(for: profile)
                LazyVStack(spacing: 14) {
                    if tests.isEmpty {
                        EmptyNote(title: tr("No tests yet"), symbol: "calendar", text: tr("Each blood test you add appears here, newest first."))
                    }
                    ForEach(tests) { test in
                        NavigationLink { TestDetailView(testID: test.id) } label: {
                            TimelineCard(test: test, profile: profile, isNewest: test.id == tests.first?.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("Tests")
        .toolbar {
            PersonMenu()
            if let profile = store.profile, store.tests(for: profile).count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { CompareView() } label: { Label("Compare tests", systemImage: "tablecells") }
                }
            }
        }
    }
}

private struct TimelineCard: View {
    @Environment(Store.self) private var store
    let test: BloodTest
    let profile: Profile
    let isNewest: Bool

    var body: some View {
        let points = store.points(in: test, profile: profile)
        let outside = points.filter { $0.evaluation.status.isOutside }
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(isNewest ? Color.brand : .clear)
                .stroke(Color.brand, lineWidth: 2)
                .frame(width: 14, height: 14)
                .padding(.top, 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(test.date.formatted(date: .long, time: .omitted)).font(isNewest ? .title2.bold() : .headline)
                if !test.title.isEmpty { Text(test.title).font(.subheadline) }
                // Values the app works out itself are not markers of the report.
                let count = points.filter { !$0.result.isCalculated }.count
                Text("\(test.location), \(count == 1 ? tr("1 marker") : tr("\(count) markers")), \(outside.isEmpty ? tr("all in range") : tr("\(outside.count) outside range"))")
                    .font(.subheadline).foregroundStyle(.secondary)
                if isNewest {
                    ForEach(outside.prefix(4)) { point in ChangeRow(point: point, previous: store.previous(to: point, profile: profile)) }
                        .padding(.top, 6)
                }
            }
            .card()
        }
    }
}

/// "Ferritin 27 → 22 µg/L"
struct ChangeRow: View {
    @Environment(Store.self) private var store
    let point: HistoryPoint
    let previous: HistoryPoint?

    var body: some View {
        let unit = store.displayUnit(point.marker)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(point.marker.name)
            Spacer()
            if let previous {
                Text(previous.evaluation.text(in: unit)).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("changed to")
            }
            Text(point.evaluation.text(in: unit)).bold().foregroundStyle(point.evaluation.status.isOutside ? Color.outside : .primary)
            if !point.evaluation.isWordOnly { Text(unit.symbol).font(.footnote) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct TestDetailView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let testID: UUID
    @State private var isEditing = false
    @State private var asksToDelete = false
    @State private var pdf: SharedFile?
    @State private var shownReport: URL?

    var body: some View {
        ScrollView {
            if let test = store.test(testID), let profile = store.owner(of: test) {
                let points = store.points(in: test, profile: profile)
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !test.title.isEmpty { Text(test.title).font(.headline) }
                        Text(test.fasting ? tr("\(test.location), fasting") : test.location).foregroundStyle(.secondary)
                        if test.isPregnant == true { Text("Taken in pregnancy. Automatic ranges are off for this test.").font(.subheadline) }
                        if let day = test.cycleDay { Text("Day \(day) of the cycle").font(.subheadline) }
                        if !test.note.isEmpty { Text(test.note) }
                    }
                    if let attachments = test.attachments, !attachments.isEmpty { originals(attachments) }
                    let outside = points.filter { $0.evaluation.status.isOutside }
                    if !outside.isEmpty { section(tr("Outside range"), outside, profile: profile) }
                    ForEach(BodySystem.allCases) { system in
                        let rest = points.filter { $0.marker.system == system && !$0.evaluation.status.isOutside }
                        if !rest.isEmpty { section(system.label, rest, profile: profile) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .navigationTitle(test.date.formatted(date: .abbreviated, time: .omitted))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("More", systemImage: "ellipsis") {
                            Button("Edit", systemImage: "pencil") { isEditing = true }
                            Button("Share as PDF", systemImage: "square.and.arrow.up") { share(test, profile: profile, points: points) }
                            Button("Delete", systemImage: "trash", role: .destructive) { asksToDelete = true }
                        }
                    }
                }
                .sheet(isPresented: $isEditing) { TestEditor(test: test) }
                // Moved to the other person, so it no longer belongs on this list.
                .onChange(of: profile.id) { dismiss() }
                .confirmationDialog("Delete this test and its results?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    Button("Delete test", role: .destructive) {
                        store.delete(test)
                        dismiss()
                    }
                }
            }
        }
        .background(AppBackground())
        .quickLookPreview($shownReport)
        .sheet(item: $pdf) { file in
            ShareSheet(url: file.url).onDisappear { try? FileManager.default.removeItem(at: file.url) }
        }
    }

    private func originals(_ attachments: [Attachment]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Original report").font(.headline)
            ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                Button { shownReport = store.reports.url(attachment) } label: {
                    Label("\(attachment.label) \(index + 1)", systemImage: attachment.symbol)
                }
            }
        }
        .card()
    }

    private func section(_ title: String, _ points: [HistoryPoint], profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.headline)
            ForEach(points) { point in
                NavigationLink { MarkerDetailView(markerID: point.marker.id) } label: {
                    ResultRow(point: point, note: before(point, profile: profile))
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func before(_ point: HistoryPoint, profile: Profile) -> String? {
        store.previous(to: point, profile: profile).map { tr("Before: \($0.evaluation.text(in: store.displayUnit(point.marker)))") }
    }

    private func share(_ test: BloodTest, profile: Profile, points: [HistoryPoint]) {
        let rows = points.map { point in
            let unit = point.marker.unit(point.result.unit) ?? point.marker.baseUnit
            return ReportRow(
                name: point.marker.name + (point.result.isCalculated ? tr(" (calculated)") : ""),
                value: point.evaluation.isWordOnly ? point.evaluation.text(in: unit) : "\(point.result.valueText) \(unit.symbol)",
                range: point.evaluation.range?.map(unit.fromBase).text() ?? "",
                status: point.evaluation.status
            )
        }
        do { pdf = SharedFile(url: try ReportPDF.make(profile: profile, test: test, rows: rows)) } catch { store.saveError = error.localizedDescription }
    }
}
