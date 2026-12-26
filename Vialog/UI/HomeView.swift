import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @State private var showsSettings = false

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let latest = store.latest(for: profile)
                VStack(alignment: .leading, spacing: 16) {
                    if store.data.profiles.count > 1 { ProfileSwitcher() }
                    if latest.isEmpty {
                        EmptyNote(title: "No results yet", symbol: "drop", text: "Tap the plus button to type in a blood test or scan a report.")
                    } else {
                        summary(latest, profile: profile)
                        assessment(latest, profile: profile)
                        attention(latest)
                        systems(latest)
                    }
                    tools(profile)
                    reminders(profile)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle(store.profile?.name ?? "Vialog")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    private func summary(_ latest: [HistoryPoint], profile: Profile) -> some View {
        let rated = latest.filter { $0.evaluation.status != .unknown }
        let good = rated.filter { $0.evaluation.status == .normal }
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(good.count) of \(rated.count)").font(.system(size: 56, weight: .bold)).contentTransition(.numericText())
            Text("latest values in range").font(.headline)
            if let date = store.tests(for: profile).first?.date {
                Text("Last test \(date.formatted(date: .long, time: .omitted))").font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func assessment(_ latest: [HistoryPoint], profile: Profile) -> some View {
        if let overview = Overview.of(latest, profile: profile) {
            NavigationLink { OverviewView() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Assessment").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    Text(overview.title).font(.title3.bold()).foregroundStyle(overview.urgent.isEmpty ? Color.primary : Color.outside)
                    Text(overview.text).font(.subheadline)
                    Text("General information, not medical advice.").font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .card()
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func attention(_ latest: [HistoryPoint]) -> some View {
        let outside = latest.filter { $0.evaluation.status.isOutside }
        VStack(alignment: .leading, spacing: 14) {
            Text("Worth a look").font(.headline)
            if outside.isEmpty {
                Text("Nothing is outside its range.").foregroundStyle(.secondary)
            }
            ForEach(outside) { point in
                NavigationLink { MarkerDetailView(markerID: point.marker.id) } label: { ResultRow(point: point) }
                    .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func systems(_ latest: [HistoryPoint]) -> some View {
        let groups = BodySystem.allCases.compactMap { system -> (system: BodySystem, points: [HistoryPoint])? in
            let points = latest.filter { $0.marker.system == system }
            return points.isEmpty ? nil : (system, points)
        }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
            ForEach(groups, id: \.system) { group in
                let rated = group.points.filter { $0.evaluation.status != .unknown }
                let good = rated.filter { $0.evaluation.status == .normal }
                NavigationLink { MarkersView(system: group.system) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(group.system.label).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Text(rated.isEmpty ? "\(group.points.count) without a range" : "\(good.count) of \(rated.count) in range")
                            .font(.subheadline)
                    }
                    .card(tint: group.system.tint, radius: 22)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tools(_ profile: Profile) -> some View {
        let taking = store.intakes(for: profile).filter { $0.isActive(on: .now) }
        return VStack(alignment: .leading, spacing: 16) {
            NavigationLink { IntakesView() } label: {
                toolRow("What you take", symbol: "pills", detail: taking.isEmpty ? "Add supplements and medicines" : taking.map(\.name).joined(separator: ", "))
            }
            NavigationLink { NextTestsView() } label: {
                let next = NextTests.list(store.latest(for: profile), profile: profile, intakes: store.intakes(for: profile))
                toolRow("What to test next", symbol: "calendar.badge.clock", detail: next.isEmpty ? "Nothing to suggest right now" : next.map(\.title).joined(separator: ", "))
            }
            NavigationLink { SummaryView() } label: {
                toolRow("Doctor summary", symbol: "stethoscope", detail: "A PDF with what is outside its range, and your questions")
            }
        }
        .buttonStyle(.plain)
        .card()
    }

    private func toolRow(_ title: String, symbol: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func reminders(_ profile: Profile) -> some View {
        let upcoming = store.data.reminders.filter { $0.profileID == profile.id }.sorted { $0.date < $1.date }
        if !upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Reminders").font(.headline)
                ForEach(upcoming) { reminder in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(reminder.title)
                            Text(reminder.date.formatted(date: .long, time: .shortened)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Done", systemImage: "checkmark") {
                            Reminders.cancel([reminder])
                            store.update { $0.reminders.removeAll { $0.id == reminder.id } }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.glass)
                    }
                }
            }
            .card()
        }
    }
}

struct ProfileSwitcher: View {
    @Environment(Store.self) private var store
    var body: some View {
        Picker("Person", selection: Binding(
            get: { store.profile?.id },
            set: { id in if let profile = store.data.profiles.first(where: { $0.id == id }) { store.select(profile) } }
        )) {
            ForEach(store.data.profiles) { Text($0.name).tag(Optional($0.id)) }
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
    }
}

struct ResultRow: View {
    @Environment(Store.self) private var store
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    let point: HistoryPoint

    var body: some View {
        let unit = store.displayUnit(point.marker)
        let status = point.evaluation.status
        let scale = RangeScale(point.evaluation)
        let normal = point.evaluation.range.map { "Normal \($0.map(unit.fromBase).text())" }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(point.marker.name).fontWeight(.medium)
                Spacer()
                Text(point.evaluation.text(in: unit)).font(.title3.bold())
                if !point.evaluation.isWordOnly { Text(unit.symbol).font(.footnote) }
            }
            HStack {
                Text(point.evaluation.isWordOnly ? status.label : point.evaluation.label).fontWeight(.semibold).foregroundStyle(scale?.zone.textColor ?? status.color)
                Spacer()
                // The bar prints the limits itself.
                if scale == nil, let normal { Text(normal).foregroundStyle(.secondary) }
            }
            .font(.footnote)
            if let scale {
                RangeBar(scale: scale, unit: unit, style: barStyle)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(normal ?? "")
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
