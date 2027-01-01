import Charts
import SwiftUI

struct MarkersView: View {
    @Environment(Store.self) private var store
    let system: BodySystem?
    @State private var search = ""

    var body: some View {
        ScrollView {
            if let profile = store.profile {
                let latest = store.latest(for: profile).filter { point in
                    (system == nil || point.marker.system == system)
                        && (search.isEmpty || point.marker.name.localizedCaseInsensitiveContains(search)
                            || point.marker.aliases.contains { $0.localizedCaseInsensitiveContains(search) })
                }
                LazyVStack(alignment: .leading, spacing: 16) {
                    if latest.isEmpty {
                        EmptyNote(title: tr("No markers to show"), symbol: "chart.xyaxis.line", text: tr("Markers appear here once you have a result for them."))
                    }
                    ForEach(BodySystem.allCases) { group in
                        let points = latest.filter { $0.marker.system == group }
                        if !points.isEmpty {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(group.label).font(.headline)
                                ForEach(points) { point in
                                    NavigationLink { MarkerDetailView(markerID: point.marker.id) } label: { ResultRow(point: point) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .card()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .background(AppBackground())
        .navigationTitle(system?.label ?? tr("Markers"))
        .toolbar { if system == nil { PersonMenu() } }
        .searchable(text: $search, prompt: "Find a marker")
    }
}

struct MarkerDetailView: View {
    @Environment(Store.self) private var store
    let markerID: String
    @State private var editsRange = false

    var body: some View {
        ScrollView {
            if let profile = store.profile, let marker = store.marker(markerID) {
                let history = store.history(of: markerID, profile: profile)
                let unit = store.displayUnit(marker)
                let intakes = store.intakes(for: profile).filter { $0.markerIDs.contains(markerID) }
                VStack(alignment: .leading, spacing: 16) {
                    if let last = history.last {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(last.evaluation.text(in: unit)).font(.system(size: last.evaluation.isWordOnly ? 34 : 48, weight: .bold))
                                if !last.evaluation.isWordOnly { Text(unit.symbol).font(.title3) }
                            }
                            Text(last.evaluation.isWordOnly ? last.evaluation.status.label : last.evaluation.label).font(.headline)
                                .foregroundStyle(RangeScale(last.evaluation)?.zone.textColor ?? last.evaluation.status.color)
                        }
                        .accessibilityElement(children: .combine)
                        // Results in words have no place on a chart.
                        let numbers = history.filter { !$0.evaluation.isWordOnly }
                        if !numbers.isEmpty { MarkerChart(history: numbers, unit: unit, intakes: intakes, target: profile.targets?[markerID]).card() }
                        if !last.evaluation.isWordOnly { rangeCard(last, unit: unit, target: profile.targets?[markerID]) }
                        AssessmentCard(assessment: .of(last, previous: history.dropLast().last, profile: profile), profile: profile)
                        if !intakes.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("What you take").font(.headline)
                                ForEach(intakes) { IntakeRow(intake: $0, audience: profile.audience) }
                            }
                            .card()
                        }
                        if last.evaluation.origin == .lab, let lab = last.evaluation.range,
                           let check = RangeCheck.of(lab: lab, value: last.evaluation.value, marker: marker,
                                                     sex: profile.sex, age: profile.age(on: last.test.date)) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Compared with published ranges").font(.headline)
                                Text(check.summary(unit: unit))
                                if let note = check.note { Text(profile.audience.text(note)) }
                                Text("Labs can differ because of their methods. Ask your doctor what applies to you.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .card()
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What it shows").font(.headline)
                        Text(profile.audience.text(marker.info))
                        Text("Ranges differ between labs. This is not medical advice.").font(.footnote).foregroundStyle(.secondary)
                    }
                    .card()
                    if !history.isEmpty { historyCard(history.reversed(), unit: unit) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .navigationTitle(marker.name)
                .toolbar {
                    if marker.units.count > 1 {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu(unit.symbol) {
                                ForEach(marker.units, id: \.symbol) { option in
                                    Button(option.symbol) { store.update { $0.displayUnits[marker.id] = option.symbol } }
                                }
                            }
                            .accessibilityLabel("Unit, \(unit.symbol)")
                        }
                    }
                }
                .sheet(isPresented: $editsRange) { RangeEditor(marker: marker, profile: profile) }
            }
        }
        .background(AppBackground())
    }

    private func rangeCard(_ last: HistoryPoint, unit: UnitOption, target: ValueRange?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Normal range").font(.headline)
                if let range = last.evaluation.range { Text("\(range.map(unit.fromBase).text()) \(unit.symbol)") }
                Text(last.evaluation.origin.label).font(.footnote).foregroundStyle(.secondary)
                if let target {
                    let isReached = target.status(of: last.evaluation.value, bound: last.evaluation.bound) == .normal
                    Label("Your goal: \(target.map(unit.fromBase).text()) \(unit.symbol), \(isReached ? tr("reached") : tr("not reached"))", systemImage: "target")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(isReached ? Color.inRange : .primary).padding(.top, 4)
                }
            }
            Spacer()
            Button("Edit") { editsRange = true }.buttonStyle(.glass)
        }
        .card()
    }

    private func historyCard(_ history: [HistoryPoint], unit: UnitOption) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Results").font(.headline)
            ForEach(history) { point in
                NavigationLink { TestDetailView(testID: point.test.id) } label: { resultRow(point, unit: unit) }.buttonStyle(.plain)
            }
        }
        .card()
    }

    private func resultRow(_ point: HistoryPoint, unit: UnitOption) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(point.test.date.formatted(date: .long, time: .omitted))
                Text(source(point, shown: unit)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(point.evaluation.text(in: unit)).font(.title3.bold())
                .foregroundStyle(point.evaluation.status.isOutside ? Color.outside : .primary)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func source(_ point: HistoryPoint, shown unit: UnitOption) -> String {
        if point.result.isCalculated { return tr("Calculated by Vialog") }
        if point.evaluation.isWordOnly || point.result.unit == unit.symbol { return point.test.location }
        return tr("\(point.test.location), reported as \(point.result.valueText) \(point.result.unit)")
    }
}

struct MarkerChart: View {
    /// Oldest first.
    let all: [HistoryPoint]
    let unit: UnitOption
    var intakes: [Intake] = []
    /// A goal in the marker's base unit.
    var target: ValueRange?
    @State private var showsYear = false
    @State private var touched: Date?

    init(history: [HistoryPoint], unit: UnitOption, intakes: [Intake] = [], target: ValueRange? = nil) {
        all = history
        self.unit = unit
        self.intakes = intakes
        self.target = target
    }

    /// Everything, or the year before the newest result.
    private var lastYear: [HistoryPoint] {
        guard let newest = all.last?.test.date else { return [] }
        return all.filter { Overview.days(from: $0.test.date, to: newest) <= 365 }
    }

    private var history: [HistoryPoint] { showsYear ? lastYear : all }

    /// The result nearest to the finger.
    private var picked: HistoryPoint? {
        touched.flatMap { date in history.min { abs($0.test.date.timeIntervalSince(date)) < abs($1.test.date.timeIntervalSince(date)) } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if lastYear.count < all.count {
                Picker("Period", selection: $showsYear) {
                    Text("1 year").tag(true)
                    Text("All").tag(false)
                }
                .pickerStyle(.segmented)
            }
            // Keeps its place, so the chart does not jump under the finger.
            if all.count > 1 {
                Text(picked.map { "\($0.test.date.formatted(date: .long, time: .omitted)): \($0.evaluation.text(in: unit)) \(unit.symbol)" } ?? tr("Touch the chart to read a value"))
                    .font(.subheadline.weight(picked == nil ? .regular : .semibold))
                    .foregroundStyle(picked == nil ? Color.secondary : .primary)
            }
            chart
        }
    }

    private var chart: some View {
        let values = history.map { unit.fromBase($0.evaluation.value) }
        let range = history.last?.evaluation.range?.map(unit.fromBase)
        let y = yDomain(values, range: range)
        let x = xDomain
        let bandLow = max(range?.low ?? y.lowerBound, y.lowerBound)
        let bandHigh = min(range?.high ?? y.upperBound, y.upperBound)

        return Chart {
            if range != nil, bandLow < bandHigh {
                RectangleMark(
                    xStart: .value("Start", x.lowerBound), xEnd: .value("End", x.upperBound),
                    yStart: .value("Low", bandLow), yEnd: .value("High", bandHigh)
                )
                .foregroundStyle(Color.inRange.opacity(0.18))
                .accessibilityHidden(true)
            }
            ForEach([target?.low, target?.high].compactMap { $0.map(unit.fromBase) }.filter { y.contains($0) }, id: \.self) { goal in
                RuleMark(y: .value("Goal", goal)).foregroundStyle(Color.inRange).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .annotation(position: .top, alignment: .trailing) { Text("Goal").font(.caption2).foregroundStyle(Color.inRange) }
            }
            if let picked {
                RuleMark(x: .value("Date", picked.test.date)).foregroundStyle(Color.brand.opacity(0.5)).accessibilityHidden(true)
            }
            // Where a supplement or medicine was started.
            ForEach(intakes.filter { x.contains($0.start) }) { intake in
                RuleMark(x: .value("Start", intake.start))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .annotation(position: .trailing, alignment: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text(intake.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityLabel("Started \(intake.name)")
            }
            ForEach(history) { point in
                LineMark(x: .value("Date", point.test.date), y: .value("Value", unit.fromBase(point.evaluation.value)))
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("Date", point.test.date), y: .value("Value", unit.fromBase(point.evaluation.value)))
                    .foregroundStyle(point.evaluation.status.isOutside ? Color.outside : Color.brand)
                    .symbolSize(70)
                    .annotation(position: .top) {
                        if history.count <= 6 { Text(Num.text(unit.fromBase(point.evaluation.value))).font(.caption.bold()) }
                    }
            }
        }
        .chartXSelection(value: $touched)
        .chartXScale(domain: x)
        .chartYScale(domain: y)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
        .frame(height: 220)
    }

    private var xDomain: ClosedRange<Date> {
        // A start shortly before the first test still belongs to the picture.
        let tested = history.map(\.test.date)
        let earliest = (tested.min() ?? .now).addingTimeInterval(-120 * 86_400)
        let dates = tested + intakes.map(\.start).filter { $0 >= earliest && $0 <= .now }
        let first = dates.min() ?? .now, last = dates.max() ?? .now
        let padding = max(last.timeIntervalSince(first) * 0.08, 14 * 86_400)
        return first.addingTimeInterval(-padding)...last.addingTimeInterval(padding)
    }

    /// Shows every value and the nearest limits, without squashing the line under a very wide range.
    private func yDomain(_ values: [Double], range: ValueRange?) -> ClosedRange<Double> {
        let lowest = values.min() ?? 0, highest = values.max() ?? 1
        let reach = max(highest - lowest, abs(highest) * 0.25, 0.001)
        var bottom = lowest, top = highest
        if let low = range?.low { bottom = min(bottom, max(low, lowest - reach)); top = max(top, min(low, highest + reach)) }
        if let high = range?.high { top = max(top, min(high, highest + reach)); bottom = min(bottom, max(high, lowest - reach)) }
        let padding = max((top - bottom) * 0.18, reach * 0.1)
        return max(0, bottom - padding)...(top + padding)
    }
}

/// Sets a personal range that replaces the automatic one.
struct RangeEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let marker: Marker
    let profile: Profile
    @State private var isAutomatic = true
    @State private var low = ""
    @State private var high = ""
    @State private var goalLow = ""
    @State private var goalHigh = ""
    /// As filled in. Unchanged text keeps the exact stored numbers, which the text has rounded.
    @State private var filled = ["", "", "", ""]
    @State private var error: String?

    var body: some View {
        let unit = store.displayUnit(marker)
        NavigationStack {
            Form {
                Section {
                    Picker("Range", selection: $isAutomatic) {
                        Text("Automatic").tag(true)
                        Text("My own").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if isAutomatic {
                        let auto = marker.automaticRange(sex: profile.sex, age: profile.age(on: .now))
                        LabeledContent("\(profile.sex.label), \(profile.age(on: .now))", value: auto.map { "\($0.map(unit.fromBase).text()) \(unit.symbol)" } ?? tr("No automatic range"))
                    } else {
                        LabeledContent("From") { TextField("No lower limit", text: $low).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                        LabeledContent("To") { TextField("No upper limit", text: $high).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    }
                } footer: {
                    Text(error ?? tr("In \(unit.symbol), for \(profile.name). Results that have their own lab range keep it."))
                        .foregroundStyle(error == nil ? Color.secondary : Color.outside)
                }
                Section {
                    LabeledContent("From") { TextField("None", text: $goalLow).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    LabeledContent("To") { TextField("None", text: $goalHigh).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                } header: {
                    Text("Your goal (optional)")
                } footer: {
                    Text("For example the LDL value you agreed with your doctor. It is shown next to the normal range and does not replace it.")
                }
            }
            .formBackground()
            .navigationTitle("Normal range")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(unit) } }
            }
            .onAppear {
                if let goal = profile.targets?[marker.id]?.map(unit.fromBase) {
                    goalLow = goal.low.map { Num.text($0) } ?? ""
                    goalHigh = goal.high.map { Num.text($0) } ?? ""
                }
                if let own = profile.ranges[marker.id]?.map(unit.fromBase) {
                    isAutomatic = false
                    low = own.low.map { Num.text($0) } ?? ""
                    high = own.high.map { Num.text($0) } ?? ""
                }
                filled = [low, high, goalLow, goalHigh]
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save(_ unit: UnitOption) {
        var changed = profile
        if isAutomatic {
            changed.ranges[marker.id] = nil
        } else {
            guard let range = ValueRange(lowText: low, highText: high, commaDecimal: true), !range.isEmpty else {
                error = tr("Enter at least one limit. The first must be lower than the second.")
                return
            }
            let isUntouched = filled[0] == low && filled[1] == high && profile.ranges[marker.id] != nil
            if !isUntouched { changed.ranges[marker.id] = range.map(unit.toBase) }
        }
        guard let goal = ValueRange(lowText: goalLow, highText: goalHigh, commaDecimal: true) else {
            error = tr("Please check your goal. The first number must be lower than the second.")
            return
        }
        var targets = changed.targets ?? [:]
        if filled[2] != goalLow || filled[3] != goalHigh { targets[marker.id] = goal.isEmpty ? nil : goal.map(unit.toBase) }
        changed.targets = targets.isEmpty ? nil : targets
        store.save(changed)
        dismiss()
    }
}

extension ValueRange {
    /// Nil when a limit is not a number, or the limits are the wrong way round. Empty text means no limit.
    init?(lowText: String, highText: String, commaDecimal: Bool) {
        let lowText = lowText.trimmingCharacters(in: .whitespaces), highText = highText.trimmingCharacters(in: .whitespaces)
        let low = Num.parse(lowText, commaDecimal: commaDecimal), high = Num.parse(highText, commaDecimal: commaDecimal)
        if (low == nil && !lowText.isEmpty) || (high == nil && !highText.isEmpty) { return nil }
        if let low, let high, low >= high { return nil }
        self.init(low: low, high: high)
    }
}
