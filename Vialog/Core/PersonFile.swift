import Foundation

/// One person with all their tests, sent to another phone. Encrypted like a backup, but merged instead of replacing everything.
struct PersonFile: Codable, Equatable {
    enum Failure: LocalizedError {
        case notAPerson, wrongCode
        var errorDescription: String? {
            switch self {
            case .notAPerson: return tr("This file does not hold a shared person.")
            case .wrongCode: return tr("The code is wrong, or the file is damaged.")
            }
        }
    }

    struct Counts: Equatable {
        var added = 0, updated = 0, unchanged = 0
    }

    static let fileExtension = "vialogperson"
    private static let kind = "vialog-person"

    var version = 1
    var profile: Profile
    var tests: [BloodTest]
    var customMarkers: [CustomMarker]
    var intakes: [Intake]
    var bodyValues: [BodyValue]?
    /// Original reports by file name, if the sender chose to include them.
    var reportFiles: [String: Data]?

    init(profile: Profile, data: AppData, reportFiles: [String: Data]? = nil) {
        self.profile = profile
        self.reportFiles = reportFiles
        // Without its file, a report must not be announced to the other phone.
        tests = data.tests.filter { $0.profileID == profile.id }.map { test in
            var test = test
            let sent = (test.attachments ?? []).filter { reportFiles?[$0.fileName] != nil }
            test.attachments = sent.isEmpty ? nil : sent
            return test
        }
        let used = Set(tests.flatMap { $0.results.map(\.markerID) })
        customMarkers = data.customMarkers.filter { used.contains($0.id) }
        intakes = (data.intakes ?? []).filter { $0.profileID == profile.id }
        bodyValues = data.bodyValues?.filter { $0.profileID == profile.id }
    }

    // MARK: Encryption

    /// Letters and digits that are hard to mix up. Twelve of them cannot be guessed.
    static func newCode() -> String {
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        let code = (0..<12).map { _ in letters.randomElement()! }
        return stride(from: 0, to: 12, by: 4).map { String(code[$0..<$0 + 4]) }.joined(separator: "-")
    }

    /// Accepts the code with or without dashes, in any case.
    static func clean(_ code: String) -> String { code.uppercased().filter { $0.isLetter || $0.isNumber } }

    func encrypted(code: String, iterations: Int = 600_000) throws -> Data {
        try Backup.seal(self, kind: Self.kind, password: Self.clean(code), iterations: iterations)
    }

    static func open(_ file: Data, code: String) throws -> PersonFile {
        do {
            let person = try Backup.open(PersonFile.self, from: file, kind: kind, password: clean(code))
            guard person.version == 1 else { throw Backup.Failure.newerVersion }
            return person
        } catch Backup.Failure.notABackup {
            throw Failure.notAPerson
        } catch Backup.Failure.wrongPassword {
            throw Failure.wrongCode
        }
    }

    // MARK: Merging

    /// The person on this phone who was already updated from this sender.
    func match(in data: AppData) -> Profile? {
        data.profiles.first { $0.id == profile.id } ?? data.profiles.first { ($0.sharedIDs ?? []).contains(profile.id) }
    }

    /// Adds new tests, updates known ones and never deletes anything. `target` is a person on this phone, or nil for a new one.
    @discardableResult
    func merge(into data: inout AppData, as target: UUID?) -> Counts {
        let localID = target ?? profile.id
        if let index = data.profiles.firstIndex(where: { $0.id == localID }) {
            var local = data.profiles[index]
            // An older file only fills in what is missing here.
            let isNewer = (profile.detailsChanged ?? .distantPast) >= (local.detailsChanged ?? .distantPast)
            func take<Value>(_ mine: Value?, _ theirs: Value?) -> Value? { isNewer ? theirs ?? mine : mine ?? theirs }
            if isNewer {
                local.sex = profile.sex
                local.birthDate = profile.birthDate
                local.detailsChanged = profile.detailsChanged
            }
            local.diet = take(local.diet, profile.diet)
            local.backgrounds = take(local.backgrounds, profile.backgrounds)
            local.isPregnant = take(local.isPregnant, profile.isPregnant)
            local.conditions = take(local.conditions, profile.conditions)
            local.heightCm = take(local.heightCm, profile.heightCm)
            if let targets = profile.targets { local.targets = (local.targets ?? [:]).merging(targets) { mine, theirs in isNewer ? theirs : mine } }
            local.ranges.merge(profile.ranges) { mine, theirs in isNewer ? theirs : mine }
            if profile.id != localID { local.sharedIDs = Array(Set(local.sharedIDs ?? []).union([profile.id])) }
            data.profiles[index] = local
        } else {
            data.profiles.append(profile)
            if data.selectedProfileID == nil { data.selectedProfileID = profile.id }
        }
        for marker in customMarkers where !data.customMarkers.contains(where: { $0.id == marker.id }) { data.customMarkers.append(marker) }

        var counts = Counts()
        for var test in tests {
            test.profileID = localID
            if let index = data.tests.firstIndex(where: { $0.id == test.id }) {
                let known = data.tests[index]
                test.keepReports(of: known)
                if known.isEqual(to: test) || (test.modified ?? .distantPast) < (known.modified ?? .distantPast) {
                    data.tests[index].keepReports(of: test)
                    counts.unchanged += 1
                } else {
                    data.tests[index] = test
                    counts.updated += 1
                }
            } else if let index = data.tests.firstIndex(where: { $0.profileID == localID && $0.isSameReport(as: test) }) {
                // The same report was entered on both phones. Only results that are missing here are added.
                let known = Set(data.tests[index].results.map(\.markerID))
                let missing = test.results.filter { !known.contains($0.markerID) }
                data.tests[index].results += missing
                data.tests[index].keepReports(of: test)
                if missing.isEmpty { counts.unchanged += 1 } else { counts.updated += 1 }
            } else {
                data.tests.append(test)
                counts.added += 1
            }
        }

        var all = data.intakes ?? []
        for var intake in intakes {
            intake.profileID = localID
            if let index = all.firstIndex(where: { $0.id == intake.id }) {
                // Days ticked off on either phone count.
                let days = Set(all[index].takenDays ?? []).union(intake.takenDays ?? [])
                if (intake.modified ?? .distantPast) >= (all[index].modified ?? .distantPast) {
                    // Whoever set a reminder on this phone keeps it.
                    intake.remindAt = all[index].remindAt
                    all[index] = intake
                }
                all[index].takenDays = days.isEmpty ? nil : days.sorted()
            } else if !all.contains(where: { $0.profileID == localID && $0.name == intake.name && Calendar.current.isDate($0.start, inSameDayAs: intake.start) }) {
                // A reminder belongs to the phone it was set on.
                intake.remindAt = nil
                all.append(intake)
            }
        }
        if !all.isEmpty { data.intakes = all }

        var body = data.bodyValues ?? []
        for var item in bodyValues ?? [] where !body.contains(where: { $0.id == item.id }) {
            item.profileID = localID
            body.append(item)
        }
        if !body.isEmpty { data.bodyValues = body }
        return counts
    }
}

extension BloodTest {
    /// Adds reports that only the other version has, so sharing never loses one.
    mutating func keepReports(of other: BloodTest) {
        let own = attachments ?? []
        let all = own + (other.attachments ?? []).filter { !own.contains($0) }
        attachments = all.isEmpty ? nil : all
    }

    func isEqual(to other: BloodTest) -> Bool {
        var copy = other
        copy.modified = modified
        return self == copy
    }

    /// Same day and at least four of five values alike: one report entered twice.
    func isSameReport(as other: BloodTest) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: other.date) && hasSameValues(as: other)
    }

    func hasSameValues(as other: BloodTest) -> Bool {
        let (few, many) = results.count <= other.results.count ? (results, other.results) : (other.results, results)
        guard !few.isEmpty else { return false }
        let alike = few.filter { result in
            many.contains { $0.markerID == result.markerID && $0.value == result.value && $0.unit == result.unit }
        }
        return alike.count * 5 >= few.count * 4
    }
}
