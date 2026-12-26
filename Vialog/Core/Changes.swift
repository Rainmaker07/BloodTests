import Foundation

/// What is different in the newest test compared with the result before it.
struct Changes {
    struct Item: Identifiable, Hashable {
        let point: HistoryPoint
        let previous: HistoryPoint
        var id: String { point.id }
    }

    /// In range before, outside now.
    var newlyOutside: [Item] = []
    /// Outside before, in range now.
    var backInRange: [Item] = []
    var compared = 0

    @MainActor
    static func of(_ profile: Profile, store: Store) -> Changes? {
        guard let newest = store.tests(for: profile).first else { return nil }
        var changes = Changes()
        for point in store.points(in: newest, profile: profile) {
            guard let previous = store.previous(to: point, profile: profile) else { continue }
            changes.compared += 1
            let item = Item(point: point, previous: previous)
            switch (previous.evaluation.status, point.evaluation.status) {
            case (.normal, .low), (.normal, .high): changes.newlyOutside.append(item)
            case (.low, .normal), (.high, .normal): changes.backInRange.append(item)
            default: break
            }
        }
        return changes.compared == 0 ? nil : changes
    }
}

extension Profile {
    /// Notes a person has dealt with stay hidden for a year, or until a new result changes them.
    func hasDiscussed(_ key: String, today: Date = .now) -> Bool {
        discussed?[key].map { today.timeIntervalSince($0) < 365 * 86_400 } ?? false
    }

    mutating func setDiscussed(_ key: String, _ isDone: Bool) {
        var all = discussed ?? [:]
        all[key] = isDone ? .now : nil
        discussed = all.isEmpty ? nil : all
    }
}
