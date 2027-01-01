import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    @State private var editedProfile: Profile?
    @State private var addsProfile = false
    @State private var addsReminder = false
    @State private var icon = UIApplication.shared.alternateIconName

    var body: some View {
        NavigationStack {
            Form {
                people
                appearance
                data
                more
            }
            .formBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $editedProfile) { ProfileEditor(profile: $0) }
            .sheet(isPresented: $addsProfile) { ProfileEditor(profile: nil) }
            .sheet(isPresented: $addsReminder) { ReminderEditor() }
        }
    }

    private var people: some View {
        Section("People") {
            ForEach(Array(store.data.profiles.enumerated()), id: \.element.id) { index, profile in
                Button { editedProfile = profile } label: { PersonRow(profile: profile, color: index % 2 == 0 ? .brand : .purple) }
            }
            Button("Add a person", systemImage: "plus") { addsProfile = true }
        }
    }

    private var appearance: some View {
        Section {
            Picker(selection: Binding(
                get: { store.data.displayCountry },
                set: { country in store.update { $0.displayCountry = country; $0.displayUnits = [:] } }
            )) {
                ForEach([LabCountry.germany, .uk, .india]) { Text($0.label).tag($0) }
            } label: {
                Label("Units", systemImage: "ruler").labelStyle(SettingIcon(color: .blue))
            }
            NavigationLink { RangeBarSettings() } label: {
                LabeledContent { Text(barStyle.label) } label: {
                    Label("Range bar", systemImage: "slider.horizontal.below.rectangle").labelStyle(SettingIcon(color: .green))
                }
            }
            NavigationLink { AppIconSettings(chosen: $icon) } label: {
                LabeledContent { Text(AppIconSettings.label(of: icon)) } label: {
                    Label("App icon", systemImage: "app.badge").labelStyle(SettingIcon(color: .brand))
                }
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Changing the units resets units you chose for single markers.")
        }
    }

    private var data: some View {
        Section("Privacy and data") {
            LockToggle(iconColor: .green)
            NavigationLink { SharingSettings() } label: {
                Label("Share with another phone", systemImage: "square.and.arrow.up").labelStyle(SettingIcon(color: .blue))
            }
            NavigationLink { BackupView() } label: {
                Label("Backup and restore", systemImage: "archivebox").labelStyle(SettingIcon(color: .orange))
            }
            NavigationLink { ExportSettings() } label: {
                Label("Export as a table", systemImage: "tablecells").labelStyle(SettingIcon(color: .gray))
            }
        }
    }

    private var more: some View {
        Section("More") {
            Button { addsReminder = true } label: {
                Label("Add a retest reminder", systemImage: "bell").labelStyle(SettingIcon(color: .red)).foregroundStyle(Color.primary)
            }
            if !store.data.customMarkers.isEmpty {
                NavigationLink { OwnMarkerSettings() } label: {
                    LabeledContent { Text("\(store.data.customMarkers.count)") } label: {
                        Label("Your own markers", systemImage: "plus").labelStyle(SettingIcon(color: .purple))
                    }
                }
            }
            NavigationLink { AboutRanges() } label: {
                Label("About ranges", systemImage: "info").labelStyle(SettingIcon(color: .gray))
            }
        }
    }
}

/// A white symbol on a coloured square, to find a setting at a glance.
private struct SettingIcon: LabelStyle {
    let color: Color
    @ScaledMetric var size: CGFloat = 29

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: size / 4, style: .continuous))
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

private struct PersonRow: View {
    let profile: Profile
    let color: Color
    @ScaledMetric var size: CGFloat = 34

    var body: some View {
        HStack(spacing: 12) {
            Text(profile.name.prefix(1).uppercased())
                .font(.headline).foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(profile.name).fontWeight(.semibold).foregroundStyle(Color.primary)
                Text("\(profile.sex.label), \(profile.age(on: .now))").font(.footnote).foregroundStyle(Color.primary.opacity(0.6))
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary.opacity(0.3))
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Turns the lock on or off, after checking that Face ID or the passcode works.
struct LockToggle: View {
    /// The colour of the square behind the symbol in Settings. Without one, only the symbol shows.
    var iconColor: Color?
    @AppStorage(AppLock.settingKey) private var isOn = false

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in
            Task { if await AppLock.authenticate(on ? tr("Turn on the lock") : tr("Turn off the lock")) { isOn = on } }
        })) {
            // The style has to sit on the label itself, as a toggle does not pass it on in a form.
            if let iconColor {
                Label("Lock with Face ID", systemImage: "faceid").labelStyle(SettingIcon(color: iconColor))
            } else {
                Label("Lock with Face ID", systemImage: "faceid")
            }
        }
    }
}
