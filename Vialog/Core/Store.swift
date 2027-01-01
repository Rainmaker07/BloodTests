import Foundation
import Observation

@MainActor
@Observable
final class Store {
    private(set) var data = AppData()
    /// Set when saved data exists but could not be read. Saving stays off so it is never overwritten.
    private(set) var loadError: String?
    var saveError: String?

    @ObservationIgnored private let url: URL
    @ObservationIgnored let reports: ReportFiles

    init(url: URL? = nil) {
        let url = url ?? URL.applicationSupportDirectory.appending(path: "vialog.json")
        self.url = url
        reports = ReportFiles(folder: url.deletingPathExtension().appendingPathExtension("reports"))
        load()
        // Only with data that was really read, or every report would look unused.
        if loadError == nil, !data.profiles.isEmpty { reports.clean(keeping: data.attachments) }
    }

    func load() {
        do {
            var saved = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: url))
            saved.useWholeDays()
            data = saved
            cache = [:]
            loadError = nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            data = AppData()
            cache = [:]
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    @discardableResult
    func update(_ change: (inout AppData) -> Void) -> Bool {
        guard loadError == nil else {
            saveError = tr("Your saved data could not be read, so nothing was changed.")
            return false
        }
        var copy = data
        change(&copy)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(copy).write(to: url, options: [.atomic, .completeFileProtection])
            data = copy
            cache = [:]
            return true
        } catch {
            saveError = error.localizedDescription
            return false
        }
    }

    // MARK: Profiles

    var profile: Profile? {
        data.profiles.first { $0.id == data.selectedProfileID } ?? data.profiles.first
    }

    func select(_ profile: Profile) { update { $0.selectedProfileID = profile.id } }

    func save(_ profile: Profile) {
        var profile = profile
        profile.birthDate = profile.birthDate.asDay
        update { data in
            if let index = data.profiles.firstIndex(where: { $0.id == profile.id }) {
                let stored = data.profiles[index]
                profile.detailsChanged = profile.differsInDetails(from: stored) ? .now : stored.detailsChanged
                data.profiles[index] = profile
            } else {
                profile.detailsChanged = .now
                data.profiles.append(profile)
                if data.selectedProfileID == nil { data.selectedProfileID = profile.id }
            }
        }
    }

    func delete(_ profile: Profile) {
        let files = tests(for: profile).flatMap { $0.attachments ?? [] }
        let isDone = update { data in
            data.profiles.removeAll { $0.id == profile.id }
            data.tests.removeAll { $0.profileID == profile.id }
            data.reminders.removeAll { $0.profileID == profile.id }
            data.intakes?.removeAll { $0.profileID == profile.id }
            data.bodyValues?.removeAll { $0.profileID == profile.id }
            if data.selectedProfileID == profile.id { data.selectedProfileID = data.profiles.first?.id }
        }
        if isDone { reports.delete(files) }
    }

    // MARK: Tests

    @discardableResult
    func save(_ test: BloodTest) -> Bool {
        var test = test
        test.modified = .now
        test.date = test.date.asDay
        return update { data in
            if let index = data.tests.firstIndex(where: { $0.id == test.id }) { data.tests[index] = test } else { data.tests.append(test) }
        }
    }

    func delete(_ test: BloodTest) {
        if update({ $0.tests.removeAll { $0.id == test.id } }) { reports.delete(test.attachments ?? []) }
    }

    /// Replaces everything with a backup, including its original reports.
    @discardableResult
    func restore(_ backup: AppData) throws -> Bool {
        var data = backup
        data.reportFiles = nil
        data.useWholeDays()
        try reports.restore(backup.reportFiles ?? [:], for: data.attachments)
        guard update({ $0 = data }) else { return false }
        reports.clean(keeping: data.attachments)
        return true
    }

    /// Adds a received person, including original reports if they were sent along.
    func add(_ person: PersonFile, as target: UUID?) throws -> PersonFile.Counts? {
        try reports.restore(person.reportFiles ?? [:], for: person.tests.flatMap { $0.attachments ?? [] })
        var counts = PersonFile.Counts()
        return update({ counts = person.merge(into: &$0, as: target); $0.useWholeDays() }) ? counts : nil
    }

    func test(_ id: UUID) -> BloodTest? { data.tests.first { $0.id == id } }

    /// The person a test belongs to, who need not be the one selected.
    func owner(of test: BloodTest) -> Profile? { data.profiles.first { $0.id == test.profileID } }

    /// A saved test with the same values, so nobody adds one report twice.
    func duplicate(of test: BloodTest) -> BloodTest? {
        data.tests.first { other in
            guard other.id != test.id, other.profileID == test.profileID else { return false }
            if test.isSameReport(as: other) { return true }
            // The same values on another day, probably with a wrong date.
            return test.results.count >= 5 && test.hasSameValues(as: other)
        }
    }

    /// Newest first.
    func tests(for profile: Profile) -> [BloodTest] { results(for: profile).tests }

    // MARK: Supplements and medicines

    /// Those still taken first, then the newest.
    func intakes(for profile: Profile) -> [Intake] {
        (data.intakes ?? []).filter { $0.profileID == profile.id }.sorted {
            if ($0.end == nil) != ($1.end == nil) { return $0.end == nil }
            return $0.start > $1.start
        }
    }

    @discardableResult
    func save(_ intake: Intake) -> Bool {
        var intake = intake
        intake.modified = .now
        intake.start = intake.start.asDay
        intake.end = intake.end?.asDay
        return update { data in
            var all = data.intakes ?? []
            if let index = all.firstIndex(where: { $0.id == intake.id }) { all[index] = intake } else { all.append(intake) }
            data.intakes = all
        }
    }

    func delete(_ intake: Intake) { update { $0.intakes?.removeAll { $0.id == intake.id } } }

    // MARK: Body values

    /// Oldest first.
    func bodyValues(for profile: Profile, _ kind: BodyValue.Kind) -> [BodyValue] {
        (data.bodyValues ?? []).filter { $0.profileID == profile.id && $0.kind == kind }.sorted { $0.date < $1.date }
    }

    // MARK: Markers

    /// How many tests of all people use a marker.
    func uses(of markerID: String) -> Int { data.tests.filter { $0.results.contains { $0.markerID == markerID } }.count }

    func save(_ marker: CustomMarker) -> Bool {
        update { data in
            guard let index = data.customMarkers.firstIndex(where: { $0.id == marker.id }) else {
                data.customMarkers.append(marker)
                return
            }
            data.customMarkers[index] = marker
            // Its results follow a corrected unit, as there is no other unit to convert from.
            for test in data.tests.indices {
                for result in data.tests[test].results.indices where data.tests[test].results[result].markerID == marker.id {
                    data.tests[test].results[result].unit = marker.unit
                }
            }
        }
    }

    /// Deletes the marker with all its results. Tests themselves stay.
    func delete(_ marker: CustomMarker) {
        update { data in
            data.customMarkers.removeAll { $0.id == marker.id }
            for index in data.tests.indices { data.tests[index].results.removeAll { $0.markerID == marker.id } }
            for index in data.profiles.indices {
                data.profiles[index].ranges[marker.id] = nil
                data.profiles[index].targets?[marker.id] = nil
            }
            for index in (data.intakes ?? []).indices { data.intakes?[index].markerIDs.removeAll { $0 == marker.id } }
        }
    }

    var allMarkers: [Marker] { Catalog.markers + data.customMarkers.map(Marker.init(custom:)) }

    func marker(_ id: String) -> Marker? {
        Catalog.byID[id] ?? data.customMarkers.first { $0.id == id }.map(Marker.init(custom:))
    }

    func displayUnit(_ marker: Marker) -> UnitOption {
        data.displayUnits[marker.id].flatMap(marker.unit) ?? marker.usualUnit(in: data.displayCountry)
    }

    // MARK: Results

    /// Everything worked out from one person's tests. Kept until the data changes, as every screen needs it.
    private struct Results {
        let profile: Profile
        /// Newest first.
        let tests: [BloodTest]
        let points: [UUID: [HistoryPoint]]
        /// The newest value of every marker.
        let latest: [HistoryPoint]
        /// Oldest first, by marker id.
        let history: [String: [HistoryPoint]]
    }

    @ObservationIgnored private var cache: [UUID: Results] = [:]

    private func results(for profile: Profile) -> Results {
        // Read first, so views still notice when the data changes.
        let data = data
        if let known = cache[profile.id], known.profile == profile { return known }
        let tests = data.tests.filter { $0.profileID == profile.id }.sorted { $0.date > $1.date }
        var points: [UUID: [HistoryPoint]] = [:], latest: [HistoryPoint] = [], history: [String: [HistoryPoint]] = [:]
        for test in tests {
            let found = evaluate(test, profile: profile)
            points[test.id] = found
            for point in found {
                if history[point.marker.id] == nil { latest.append(point) }
                history[point.marker.id, default: []].append(point)
            }
        }
        let results = Results(profile: profile, tests: tests, points: points, latest: latest, history: history.mapValues { $0.reversed() })
        cache[profile.id] = results
        return results
    }

    private func evaluate(_ test: BloodTest, profile: Profile) -> [HistoryPoint] {
        (test.results + Calculated.results(for: test)).compactMap { result in
            guard let marker = marker(result.markerID) else { return nil }
            return HistoryPoint(test: test, result: result, marker: marker,
                                evaluation: .of(result, marker: marker, profile: profile, date: test.date,
                                                isPregnant: profile.sex == .female && test.isPregnant == true,
                                                isFasting: test.fasting))
        }
    }

    func points(in test: BloodTest, profile: Profile) -> [HistoryPoint] {
        if let known = results(for: profile).points[test.id], self.test(test.id) == test { return known }
        return evaluate(test, profile: profile)
    }

    /// The newest value of every marker.
    func latest(for profile: Profile) -> [HistoryPoint] { results(for: profile).latest }

    /// Oldest first.
    func history(of markerID: String, profile: Profile) -> [HistoryPoint] { results(for: profile).history[markerID] ?? [] }

    /// The value before this test, if the marker was measured earlier.
    func previous(to point: HistoryPoint, profile: Profile) -> HistoryPoint? {
        history(of: point.marker.id, profile: profile).last { $0.test.date < point.test.date }
    }
}
