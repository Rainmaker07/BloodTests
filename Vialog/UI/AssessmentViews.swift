import SwiftUI

struct DisclaimerNote: View {
    let profile: Profile
    var body: some View {
        Label(Assessment.disclaimer(for: profile.audience), systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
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
            if let note = assessment.dietNote {
                Text("Your diet").font(.subheadline.bold())
                Label(note, systemImage: "leaf").font(.subheadline)
                ForEach(assessment.dietSteps, id: \.self) { step in
                    Label(step, systemImage: "checkmark.circle").font(.subheadline)
                }
            }
            FactorNotes(factors: assessment.factors)
            ForEach(assessment.links, id: \.self) { link in
                Link(destination: link.url) { Label(link.title, systemImage: "safari") }.font(.subheadline)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Facts for this person's sex, age or background, each with its source.
struct FactorNotes: View {
    let factors: [PersonalFactor]

    var body: some View {
        if !factors.isEmpty {
            Text("Your age, sex and background").font(.subheadline.bold())
            ForEach(factors) { factor in
                VStack(alignment: .leading, spacing: 6) {
                    Label(factor.text, systemImage: "person")
                    Link(destination: factor.source.url) { Label(factor.source.title, systemImage: "safari") }
                }
                .font(.subheadline)
            }
        }
    }
}

/// Shown on a marker's own page.
struct AssessmentCard: View {
    let assessment: Assessment
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Assessment").font(.headline)
            AssessmentBody(assessment: assessment)
            DisclaimerNote(profile: profile)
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
                        DisclaimerNote(profile: profile)
                    }
                    .card()
                    section(tr("Needs attention first"), overview.urgent)
                    section(tr("Results that fit together"), overview.patterns)
                    section(overview.patterns.isEmpty ? tr("Worth a look") : tr("Also worth a look"), overview.others)
                    if !overview.diet.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Getting enough on \(profile.eating.phrase)").font(.headline)
                            Text("These nutrients are harder to get on your diet. With some planning you can still get enough. Test your levels before you take high doses.")
                                .font(.subheadline)
                            ForEach(overview.diet) { DietRow(item: $0) }
                            Text("You can change the diet under Settings, People.").font(.footnote).foregroundStyle(.secondary)
                        }
                        .card()
                    }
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
                EmptyNote(title: tr("Nothing to assess yet"), symbol: "text.magnifyingglass", text: tr("Add a test with at least one result that has a normal range."))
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

private struct DietRow: View {
    let item: Overview.DietItem
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.guide.text)
                Text("How to get enough").bold()
                ForEach(item.guide.steps, id: \.self) { Label($0, systemImage: "checkmark.circle") }
                Link(destination: item.guide.link.url) { Label(item.guide.link.title, systemImage: "safari") }
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.guide.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                Text(item.label).font(.footnote).foregroundStyle(item.state == .low ? Color.outside : .secondary)
            }
            .multilineTextAlignment(.leading)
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
