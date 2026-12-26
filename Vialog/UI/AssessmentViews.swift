import SwiftUI

struct DisclaimerNote: View {
    var body: some View {
        Label(Assessment.disclaimer, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
    }
}

/// The text, steps and links of one assessment, without its title.
struct AssessmentBody: View {
    let assessment: Assessment

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let warning = assessment.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill").fontWeight(.semibold).foregroundStyle(Color.outside)
            }
            Text(assessment.text)
            if !assessment.steps.isEmpty {
                Text("What you can do").font(.subheadline.bold())
                ForEach(assessment.steps, id: \.self) { step in
                    Label(step, systemImage: "checkmark.circle").font(.subheadline)
                }
            }
            ForEach(assessment.links, id: \.self) { link in
                Link(destination: link.url) { Label(link.title, systemImage: "safari") }.font(.subheadline)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown on a marker's own page.
struct AssessmentCard: View {
    let assessment: Assessment

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Assessment").font(.headline)
            AssessmentBody(assessment: assessment)
            DisclaimerNote()
        }
        .card()
    }
}

/// All latest results read together.
struct OverviewView: View {
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            if let profile = store.profile, let overview = Overview.of(store.latest(for: profile), profile: profile) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(overview.title).font(.title2.bold())
                        Text(overview.text)
                        DisclaimerNote()
                    }
                    .card()
                    section("Needs attention first", overview.urgent)
                    section("Results that fit together", overview.patterns)
                    section(overview.patterns.isEmpty ? "Worth a look" : "Also worth a look", overview.others)
                    if !overview.goodSystems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Looking good").font(.headline)
                            ForEach(overview.goodSystems) { system in
                                Label(system.label, systemImage: "checkmark.circle.fill").foregroundStyle(Color.inRange)
                            }
                        }
                        .card()
                    }
                    if !overview.note.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Good to know").font(.headline)
                            Text(overview.note)
                            if let link = AdviceLink.all["ranges"] {
                                Link(destination: link.url) { Label(link.title, systemImage: "safari") }.font(.subheadline)
                            }
                        }
                        .card()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            } else {
                EmptyNote(title: "Nothing to assess yet", symbol: "text.magnifyingglass", text: "Add a test with at least one result that has a normal range.")
                    .padding(.horizontal, 20)
            }
        }
        .background(AppBackground())
        .navigationTitle("Assessment")
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [Assessment]) -> some View {
        if !items.isEmpty {
            Text(title).font(.title3.bold()).padding(.top, 6)
            ForEach(items) { AssessmentRow(assessment: $0) }
        }
    }
}

private struct AssessmentRow: View {
    @Environment(Store.self) private var store
    let assessment: Assessment
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: $isOpen) {
                VStack(alignment: .leading, spacing: 12) {
                    AssessmentBody(assessment: assessment)
                    ForEach(assessment.markerIDs, id: \.self) { id in
                        if let marker = store.marker(id) {
                            NavigationLink { MarkerDetailView(markerID: id) } label: { Label("Open \(marker.name)", systemImage: "chart.xyaxis.line") }
                                .font(.subheadline)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            } label: {
                Text(assessment.title).font(.headline).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            }
            if !isOpen, assessment.warning != nil {
                Label("Far outside the usual range. Tap to read more.", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.outside)
            }
        }
        .card()
    }
}
