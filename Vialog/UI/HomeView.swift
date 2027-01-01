import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @State private var showsSettings = false
    @State private var showsAll = false

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let latest = store.latest(for: profile)
                // The same results the assessment uses, so both show the same numbers.
                let recent = Overview.recent(latest)
                VStack(alignment: .leading, spacing: 16) {
                    if latest.isEmpty {
                        EmptyNote(title: tr("No results yet"), symbol: "drop", text: tr("Tap the plus button to type in a blood test or scan a report."))
                    } else {
                        assessment(latest, recent: recent, profile: profile)
                        attention(recent, profile: profile, changes: Changes.of(profile, store: store))
                    }
                    today(profile)
                    reminders(profile)
                    tools(profile)
                    if !latest.isEmpty { systems(recent) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle("Overview")
        .toolbar {
            PersonMenu()
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    /// The one thing to know first. Everything else about it is a tap away.
    private func assessment(_ latest: [HistoryPoint], recent: [HistoryPoint], profile: Profile) -> some View {
        let overview = Overview.of(latest, profile: profile)
        let rated = recent.filter { $0.evaluation.status != .unknown }
        let good = rated.filter { $0.evaluation.status == .normal }
        return NavigationLink { OverviewView() } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(overview?.title ?? tr("No values to rate yet")).font(.title2.bold())
                        .foregroundStyle(overview?.urgent.isEmpty == false ? Color.outside : .primary)
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                Text(rated.isEmpty ? tr("None of your results has a range to compare with") : tr("\(good.count) of \(rated.count) latest values in range")).font(.headline)
                if let date = store.tests(for: profile).first?.date {
                    Text("Last test \(date.formatted(date: .long, time: .omitted))").font(.subheadline).foregroundStyle(.secondary)
                }
                Text("Tap for the assessment. Not medical advice.").font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
    }

    /// Values outside their range, those that are new first, and what got better.
    @ViewBuilder
    private func attention(_ latest: [HistoryPoint], profile: Profile, changes: Changes?) -> some View {
        let new = Set((changes?.newlyOutside ?? []).map(\.point.marker.id))
        // The same as the assessment, so prediabetes a lab calls normal is not left out here.
        let outside = latest.filter { Assessment.concern($0, age: profile.age(on: $0.test.date)) != nil }
        let sorted = outside.filter { new.contains($0.marker.id) } + outside.filter { !new.contains($0.marker.id) }
        let better = changes?.backInRange ?? []
        VStack(alignment: .leading, spacing: 14) {
            Text("Worth a look").font(.headline)
            if outside.isEmpty {
                Text("Nothing is outside its range.").foregroundStyle(.secondary)
            }
            ForEach(showsAll ? sorted : Array(sorted.prefix(3))) { point in
                NavigationLink { MarkerDetailView(markerID: point.marker.id) } label: {
                    ResultRow(point: point, note: new.contains(point.marker.id) ? tr("Was in range before") : sugarNote(point))
                }
                .buttonStyle(.plain)
            }
            if sorted.count > 3 {
                Button(showsAll ? tr("Show fewer") : tr("Show all \(sorted.count)")) { withAnimation { showsAll.toggle() } }.font(.subheadline.weight(.semibold))
            }
            if !better.isEmpty {
                Label("Back in range: \(better.map(\.point.marker.name).joined(separator: ", "))", systemImage: "checkmark.circle.fill")
                    .font(.subheadline).foregroundStyle(Color.inRange)
            }
        }
        .card()
    }

    private func sugarNote(_ point: HistoryPoint) -> String? {
        guard !point.evaluation.status.isOutside, let band = SugarBand.of(point) else { return nil }
        return band == .prediabetes ? tr("Prediabetes range") : tr("Diabetes range")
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
                        Text(rated.isEmpty ? tr("\(group.points.count) without a range") : tr("\(good.count) of \(rated.count) in range"))
                            .font(.subheadline)
                    }
                    .card(tint: group.system.tint, radius: 22)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tools(_ profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink { NextTestsView() } label: {
                let next = NextTests.list(store.latest(for: profile), profile: profile, intakes: store.intakes(for: profile))
                toolRow(tr("What to test next"), symbol: "calendar.badge.clock", detail: next.isEmpty ? tr("Nothing to suggest right now") : next.map(\.title).joined(separator: ", "))
            }
            NavigationLink { BodyView() } label: {
                let last = BodyValue.Kind.allCases.compactMap { kind in store.bodyValues(for: profile, kind).last.map { "\($0.text) \(kind.unit)" } }
                toolRow(tr("Body values"), symbol: "heart.text.square", detail: last.isEmpty ? tr("Blood pressure, weight and waist") : last.joined(separator: ", "))
            }
            NavigationLink { SummaryView() } label: {
                toolRow(tr("Doctor summary"), symbol: "stethoscope", detail: tr("A PDF with what is outside its range, and your questions"))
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

    /// What has a daily reminder, to tick off.
    @ViewBuilder
    private func today(_ profile: Profile) -> some View {
        let daily = store.intakes(for: profile).filter { $0.remindAt != nil && $0.isActive(on: .now) }.sorted { ($0.remindAt ?? 0) < ($1.remindAt ?? 0) }
        if !daily.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Today").font(.headline)
                ForEach(daily) { intake in
                    let isTaken = intake.wasTaken(on: .now)
                    Button {
                        var changed = intake
                        changed.setTaken(!isTaken, on: .now)
                        store.save(changed)
                    } label: {
                        HStack {
                            Image(systemName: isTaken ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isTaken ? Color.inRange : .secondary)
                            Text(intake.title).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(isTaken ? tr("Taken") : tr("Not taken yet"))
                }
            }
            .card()
        }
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

struct ResultRow: View {
    @Environment(Store.self) private var store
    @AppStorage(BarStyle.settingKey) private var barStyle = BarStyle.sections
    let point: HistoryPoint
    /// A short remark, such as the value before.
    var note: String?

    var body: some View {
        let unit = store.displayUnit(point.marker)
        let status = point.evaluation.status
        let scale = RangeScale(point.evaluation)
        let normal = point.evaluation.range.map { tr("Normal \($0.map(unit.fromBase).text())") }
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
                if let note { Text(note).foregroundStyle(.secondary) }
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
