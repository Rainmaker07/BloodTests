import Foundation

/// What a doctor needs at a glance: values outside their range with their course, what is taken, and questions.
struct DoctorSummary {
    struct Row: Hashable {
        let name: String
        /// "12 µg/L"
        let latest: String
        let date: Date
        let range: String
        let status: String
        /// Newest first, "22 (3 May 2025)".
        let earlier: [String]
    }

    let person: String
    let period: String
    let outside: [Row]
    /// Outside their range, but more than a year older than the newest test.
    let older: [Row]
    let normal: [Row]
    let taking: [String]
    /// The newest blood pressure, weight and waist.
    let body: [String]
    let questions: [String]

    static let earlierCount = 4

    @MainActor
    static func make(profile: Profile, store: Store, questions: String, today: Date = .now) -> DoctorSummary {
        func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }
        func row(_ point: HistoryPoint) -> Row {
            let unit = store.displayUnit(point.marker)
            let earlier = store.history(of: point.marker.id, profile: profile).filter { $0.test.date < point.test.date }.reversed().prefix(earlierCount)
            let range = point.evaluation.range?.map(unit.fromBase).text()
            return Row(name: point.marker.name,
                       latest: point.evaluation.isWordOnly ? point.evaluation.text(in: unit) : "\(point.evaluation.text(in: unit)) \(unit.symbol)",
                       date: point.test.date, range: range.map { "\($0) \(unit.symbol)" } ?? tr("no range"),
                       status: point.evaluation.status.label,
                       earlier: earlier.map { "\($0.evaluation.text(in: unit)) (\(day($0.test.date)))" })
        }
        let latest = store.latest(for: profile)
        // The same results Home and the assessment count.
        let recent = Overview.recent(latest)
        let recentIDs = Set(recent.map(\.id))
        let tests = store.tests(for: profile)
        var period = tr("No tests yet")
        if let newest = tests.first?.date, let oldest = tests.last?.date {
            period = tests.count == 1 ? tr("1 test, \(day(newest))") : tr("\(tests.count) tests, \(day(oldest)) to \(day(newest))")
        }
        let known = (profile.expects ? [tr("Pregnant")] : []) + Condition.allCases.filter(profile.has).map(\.label)
        return DoctorSummary(
            person: tr("\(profile.name), born \(day(profile.birthDate)), \(profile.sex.label.lowercasedFirst)\(profile.eating == .none ? "" : tr(", \(profile.eating.label.lowercasedFirst) diet"))\(known.isEmpty ? "" : ". \(known.joined(separator: ", "))")"),
            period: period,
            outside: recent.filter { $0.evaluation.status.isOutside }.map(row),
            older: latest.filter { !recentIDs.contains($0.id) && $0.evaluation.status.isOutside }.map(row),
            normal: recent.filter { !$0.evaluation.status.isOutside }.map(row),
            taking: store.intakes(for: profile).filter { $0.isActive(on: today) }.map { "\($0.title) (\($0.period.lowercasedFirst))" },
            body: BodyValue.Kind.allCases.compactMap { kind in
                store.bodyValues(for: profile, kind).last.map { "\(kind.label): \($0.text) \(kind.unit) (\(day($0.date)))" }
            },
            questions: questions.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        )
    }
}
