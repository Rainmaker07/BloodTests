import SwiftUI

struct ReminderEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var date: Date
    @State private var denied = false

    init(title: String = tr("Repeat blood test"), date: Date? = nil) {
        _title = State(initialValue: title)
        _date = State(initialValue: date ?? Calendar.current.date(byAdding: .month, value: 3, to: .now) ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Reminder", text: $title)
                    DatePicker("When", selection: $date, in: Date.now...)
                } footer: {
                    Text(denied ? tr("Notifications are off. Allow them for Vialog in the Settings app, then try again.")
                                : tr("The notification does not show what the reminder is about."))
                }
            }
            .formBackground()
            .navigationTitle("Reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let profile = store.profile else { return }
                        let reminder = Reminder(profileID: profile.id, title: title, date: date)
                        Task {
                            guard await Reminders.schedule(reminder) else { denied = true; return }
                            if store.update({ $0.reminders.append(reminder) }) { dismiss() } else { Reminders.cancel([reminder]) }
                        }
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
