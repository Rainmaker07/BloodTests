import Foundation

/// All the widget knows: how much is ticked off and when the next reminder is. Never a name, a medicine or a value.
struct WidgetSnapshot: Codable, Equatable {
    var daily = 0
    var taken = 0
    /// The day the counts belong to, as days since 1970 in local time.
    var day = 0
    var nextReminder: Date?

    private static let key = "snapshot"

    private static var defaults: UserDefaults? {
        (Bundle.main.object(forInfoDictionaryKey: "VialogAppGroup") as? String).flatMap(UserDefaults.init(suiteName:))
    }

    static func load() -> WidgetSnapshot {
        guard let data = defaults?.data(forKey: key), let saved = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return saved
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: Self.key)
    }

    /// As it looks on a later day, when nothing is ticked off yet.
    func on(_ date: Date) -> WidgetSnapshot {
        var copy = self
        if Self.dayNumber(date) != day { copy.taken = 0 }
        if let next = nextReminder, next < date { copy.nextReminder = nil }
        return copy
    }

    static func dayNumber(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: date))) / 86_400)
    }
}
