import Foundation

/// A supplement or medicine someone takes, or took.
struct Intake: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case supplement, medicine
        var id: String { rawValue }
        var label: String { self == .supplement ? tr("Supplement") : tr("Medicine") }
    }

    var id = UUID()
    var profileID: UUID
    var name: String
    var kind = Kind.supplement
    /// As the person wrote it, such as "1000 µg daily".
    var dose = ""
    var start: Date
    /// Nil while it is still being taken.
    var end: Date?
    var note = ""
    /// The markers whose charts show it.
    var markerIDs: [String] = []
    var modified: Date?
    /// Minutes after midnight for the daily reminder. Nil without one.
    var remindAt: Int?
    /// Days it was ticked off, counted from 1970.
    var takenDays: [Int]?

    static func dayNumber(_ date: Date) -> Int { Int((date.asDay.timeIntervalSince1970 / 86_400).rounded(.down)) }

    func wasTaken(on date: Date) -> Bool { takenDays?.contains(Self.dayNumber(date)) == true }

    mutating func setTaken(_ isTaken: Bool, on date: Date) {
        let day = Self.dayNumber(date)
        var days = Set(takenDays ?? [])
        if isTaken { days.insert(day) } else { days.remove(day) }
        // A little more than a year is enough.
        takenDays = days.isEmpty ? nil : days.filter { $0 > day - 400 }.sorted()
    }

    /// How many of the last days it was ticked off, and how many it could have been.
    func takenCount(days: Int, today: Date = .now) -> (taken: Int, of: Int) {
        let last = Self.dayNumber(today), first = max(last - days + 1, Self.dayNumber(start))
        guard first <= last else { return (0, 0) }
        return ((takenDays ?? []).filter { (first...last).contains($0) }.count, last - first + 1)
    }

    func isActive(on date: Date) -> Bool {
        let calendar = Calendar.current
        if calendar.startOfDay(for: start) > date { return false }
        guard let end else { return true }
        return calendar.startOfDay(for: date) <= end
    }

    var title: String { dose.isEmpty ? name : "\(name), \(dose)" }

    var period: String {
        let from = start.formatted(date: .abbreviated, time: .omitted)
        guard let end else { return tr("Since \(from)") }
        return tr("\(from) to \(end.formatted(date: .abbreviated, time: .omitted))")
    }
}

/// A known supplement or medicine and what it does to blood values. The texts are in intakes.txt.
struct Substance: Identifiable, Hashable {
    let id: String
    let name: String
    let kind: Intake.Kind
    let aliases: [String]
    let markerIDs: [String]
    /// May hold parts for one sex or diet, see `Audience`.
    let effect: String

    static let all: [Substance] = Catalog.lines(of: "intakes").compactMap(parseLine)

    /// id | name | kind | aliases (;) | marker ids (,) | effect
    static func parseLine(_ line: String) -> Substance? {
        let fields = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 6, let kind = Intake.Kind(rawValue: fields[2]), !fields[5].isEmpty else { return nil }
        return Substance(id: fields[0], name: fields[1], kind: kind,
                         aliases: ([fields[1]] + fields[3].components(separatedBy: ";")).map(simple).filter { !$0.isEmpty },
                         markerIDs: fields[4].components(separatedBy: ",").filter { !$0.isEmpty }, effect: fields[5])
    }

    private static let salts: Set<String> = ["potassium", "calcium", "magnesium", "zinc"]

    /// Finds "Vitamin B12 1000" or "Pantoprazol 20 mg". The longest name wins.
    static func matching(_ name: String) -> Substance? {
        let text = " \(simple(name)) "
        var best: (substance: Substance, length: Int)?
        for substance in allMatching(name) {
            for alias in substance.aliases where text.contains(" \(alias) ") && alias.count > (best?.length ?? 0) {
                best = (substance, alias.count)
            }
        }
        return best?.substance
    }

    /// Everything a name mentions, so "Iron + Vitamin C" counts as both.
    static func allMatching(_ name: String) -> [Substance] {
        // "Iron + Vitamin C" is two things, "Losartan-Kalium" is one.
        let parts = name.split { "+&,;/".contains($0) }.map { " \(simple(String($0))) " }
        var found = Set<String>()
        for part in parts {
            let named = all.filter { $0.aliases.contains { part.contains(" \($0) ") } }
            // Next to a medicine, a mineral is only the salt it is made with.
            let isSalt = named.contains { $0.kind == .medicine }
            found.formUnion(named.filter { !(isSalt && salts.contains($0.id)) }.map(\.id))
        }
        return all.filter { found.contains($0.id) }
    }

    /// Lower case words without accents, separated by single spaces.
    private static func simple(_ text: String) -> String {
        LabParser.fold(text).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
