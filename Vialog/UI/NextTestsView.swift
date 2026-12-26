import SwiftUI

struct NextTestsView: View {
    @Environment(Store.self) private var store
    @State private var reminded: NextTest?

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let tests = NextTests.list(store.latest(for: profile), profile: profile, intakes: store.intakes(for: profile))
                VStack(alignment: .leading, spacing: 16) {
                    if tests.isEmpty {
                        EmptyNote(title: tr("Nothing to suggest"), symbol: "checkmark.circle",
                                  text: profile.age(on: .now) < 18 ? tr("Suggestions are made for adults only.")
                                    : profile.expects ? tr("In pregnancy, your doctor or midwife plans your tests.")
                                    : store.tests(for: profile).isEmpty ? tr("Add a blood test to get suggestions based on your results.") : tr("Your latest results give no reason for another test right now."))
                    }
                    ForEach(tests) { test in card(test, profile: profile) }
                    Label("Ideas to discuss with your doctor, not medical advice. Your doctor decides which tests you need.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("What to test next")
        .sheet(item: $reminded) { ReminderEditor(title: $0.reminderTitle, date: $0.due) }
    }

    private func card(_ test: NextTest, profile: Profile) -> some View {
        let isSet = store.data.reminders.contains { $0.profileID == profile.id && $0.title == test.reminderTitle && $0.date > .now }
        return VStack(alignment: .leading, spacing: 10) {
            Text(test.title).font(.headline)
            if test.reason == .urgent {
                Label(test.text, systemImage: "exclamationmark.triangle.fill").fontWeight(.semibold).foregroundStyle(Color.outside)
            } else {
                Text(test.text)
            }
            if isSet {
                Label("Reminder set", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(Color.inRange)
            } else if let due = test.due {
                Button("Remind me around \(due.formatted(date: .abbreviated, time: .omitted))", systemImage: "bell") { reminded = test }
                    .buttonStyle(.glass)
            }
        }
        .card()
    }
}
