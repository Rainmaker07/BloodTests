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

    init(url: URL? = nil) {
        self.url = url ?? URL.applicationSupportDirectory.appending(path: "vialog.json")
        load()
    }

    func load() {
        do {
            data = try JSONDecoder().decode(AppData.self, from: Data(contentsOf: url))
            loadError = nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            data = AppData()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    @discardableResult
    func update(_ change: (inout AppData) -> Void) -> Bool {
        guard loadError == nil else {
            saveError = "Your saved data could not be read, so nothing was changed."
            return false
        }
        var copy = data
        change(&copy)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(copy).write(to: url, options: [.atomic, .completeFileProtection])
            data = copy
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
        update { data in
            if let index = data.profiles.firstIndex(where: { $0.id == profile.id }) {
                data.profiles[index] = profile
            } else {
                data.profiles.append(profile)
                if data.selectedProfileID == nil { data.selectedProfileID = profile.id }
            }
        }
    }

    func delete(_ profile: Profile) {
        update { data in
            data.profiles.removeAll { $0.id == profile.id }
            data.tests.removeAll { $0.profileID == profile.id }
            data.reminders.removeAll { $0.profileID == profile.id }
            data.intakes?.removeAll { $0.profileID == profile.id }
            if data.selectedProfileID == profile.id { data.selectedProfileID = data.profiles.first?.id }
        }
    }

    // MARK: Tests

    @discardableResult
    func save(_ test: BloodTest) -> Bool {
        var test = test
        test.modified = .now
        return update { data in
            if let index = data.tests.firstIndex(where: { $0.id == test.id }) { data.tests[index] = test } else { data.tests.append(test) }
        }
    }

    func delete(_ test: BloodTest) { update { $0.tests.removeAll { $0.id == test.id } } }

    /// Newest first.
    func tests(for profile: Profile) -> [BloodTest] {
        data.tests.filter { $0.profileID == profile.id }.sorted { $0.date > $1.date }
    }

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
        return update { data in
            var all = data.intakes ?? []
            if let index = all.firstIndex(where: { $0.id == intake.id }) { all[index] = intake } else { all.append(intake) }
            data.intakes = all
        }
    }

    func delete(_ intake: Intake) { update { $0.intakes?.removeAll { $0.id == intake.id } } }

    // MARK: Markers

    var allMarkers: [Marker] { Catalog.markers + data.customMarkers.map(Marker.init(custom:)) }

    func marker(_ id: String) -> Marker? {
        Catalog.byID[id] ?? data.customMarkers.first { $0.id == id }.map(Marker.init(custom:))
    }

    func displayUnit(_ marker: Marker) -> UnitOption {
        data.displayUnits[marker.id].flatMap(marker.unit) ?? marker.usualUnit(in: data.displayCountry)
    }

    // MARK: Results

    func points(in test: BloodTest, profile: Profile) -> [HistoryPoint] {
        (test.results + Calculated.results(for: test)).compactMap { result in
            guard let marker = marker(result.markerID) else { return nil }
            return HistoryPoint(test: test, result: result, marker: marker,
                                evaluation: .of(result, marker: marker, profile: profile, date: test.date))
        }
    }

    /// The newest value of every marker.
    func latest(for profile: Profile) -> [HistoryPoint] {
        var seen = Set<String>()
        return tests(for: profile).flatMap { points(in: $0, profile: profile) }.filter { seen.insert($0.marker.id).inserted }
    }

    /// Oldest first.
    func history(of markerID: String, profile: Profile) -> [HistoryPoint] {
        tests(for: profile).reversed().flatMap { points(in: $0, profile: profile) }.filter { $0.marker.id == markerID }
    }

    /// The value before this test, if the marker was measured earlier.
    func previous(to point: HistoryPoint, profile: Profile) -> HistoryPoint? {
        history(of: point.marker.id, profile: profile).last { $0.test.date < point.test.date }
    }
}
