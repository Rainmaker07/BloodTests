import Foundation

/// A blood test worth asking a doctor about, and why.
struct NextTest: Identifiable, Hashable {
    enum Reason: Int { case urgent, outside, untested, old }
    let id: String
    let title: String
    let text: String
    let reason: Reason
    let markerIDs: [String]
    /// A sensible day for a reminder. Nil if it should not wait.
    let due: Date?

    var reminderTitle: String { "Blood test: \(title)" }
}

/// Fixed rules, no diagnosis. Times are what is often done; a doctor may choose others.
enum NextTests {
    private struct Group {
        let id: String
        let title: String
        let markerIDs: [String]
        let weeks: Int
    }

    private static let groups = [
        Group(id: "minerals", title: "Minerals", markerIDs: ["potassium", "sodium", "calcium", "magnesium"], weeks: 2),
        Group(id: "kidneys", title: "Kidney values", markerIDs: ["creatinine", "egfr", "cystatin_c", "urea", "bun"], weeks: 2),
        Group(id: "inflammation", title: "Inflammation values", markerIDs: ["crp", "hscrp", "esr"], weeks: 3),
        Group(id: "cells", title: "Blood count", markerIDs: ["wbc", "neutrophils", "neutrophils_pct", "lymphocytes", "lymphocytes_pct", "eosinophils", "eosinophils_pct", "platelets"], weeks: 4),
        Group(id: "clotting", title: "Clotting values", markerIDs: ["aptt", "pt", "inr", "quick"], weeks: 4),
        Group(id: "thyroid", title: "Thyroid values", markerIDs: ["tsh", "ft4", "ft3"], weeks: 8),
        Group(id: "liver", title: "Liver values", markerIDs: ["alt", "ast", "ggt", "alp", "bilirubin"], weeks: 8),
        Group(id: "iron", title: "Iron and hemoglobin", markerIDs: ["ferritin", "iron", "tsat", "transferrin", "tibc", "hemoglobin", "hematocrit", "mcv", "mch"], weeks: 12),
        Group(id: "b12", title: "Vitamin B12", markerIDs: ["b12", "holotc", "homocysteine"], weeks: 12),
        Group(id: "folate", title: "Folate", markerIDs: ["folate"], weeks: 12),
        Group(id: "vitamin_d", title: "Vitamin D", markerIDs: ["vitamin_d"], weeks: 12),
        Group(id: "cholesterol", title: "Cholesterol and blood fats", markerIDs: ["ldl", "nonhdl", "cholesterol", "hdl", "triglycerides", "apob"], weeks: 12),
        Group(id: "sugar", title: "Blood sugar", markerIDs: ["hba1c", "glucose"], weeks: 12)
    ]

    /// Medicines after which some values are usually watched, by substance id.
    private static let watched: [String: [String]] = [
        "metformin": ["b12"], "acid_blocker": ["b12", "magnesium"], "thyroxine": ["tsh"], "diuretic": ["potassium", "creatinine"],
        "ace": ["potassium", "creatinine"], "lithium": ["tsh", "calcium", "creatinine"], "testosterone": ["hematocrit"]
    ]

    static func list(_ latest: [HistoryPoint], profile: Profile, intakes: [Intake], today: Date = .now) -> [NextTest] {
        let age = profile.age(on: today)
        guard age >= 18 else { return [] }
        let day: TimeInterval = 86_400
        func isRecent(_ point: HistoryPoint, days: Double) -> Bool { today.timeIntervalSince(point.test.date) <= days * day }
        func names(_ points: [HistoryPoint]) -> String { points.map(\.marker.name).joined(separator: ", ") }
        /// The newest result of any of these markers.
        func newest(_ ids: [String]) -> Date? { latest.filter { ids.contains($0.marker.id) }.map(\.test.date).max() }

        var found: [NextTest] = []
        var covered = Set<String>()
        func add(_ test: NextTest) {
            guard !test.markerIDs.contains(where: { covered.contains($0) }) else { return }
            found.append(test)
            covered.formUnion(test.markerIDs)
        }

        // 1. Values outside their range.
        let concerns = latest.filter { isRecent($0, days: 365) && Assessment.concern($0, age: age) != nil && !$0.evaluation.isWordOnly }
        var left = concerns
        for group in groups + concerns.map({ Group(id: $0.marker.id, title: $0.marker.name, markerIDs: [$0.marker.id], weeks: 12) }) {
            let points = left.filter { group.markerIDs.contains($0.marker.id) }
            guard let last = points.map(\.test.date).max() else { continue }
            left.removeAll { group.markerIDs.contains($0.marker.id) }
            if points.contains(where: { Warning.text(for: $0) != nil }) {
                add(NextTest(id: group.id, title: group.title, text: "\(names(points)) far outside the usual range. Do not wait for a reminder. If nobody has explained it to you, contact a doctor today.",
                             reason: .urgent, markerIDs: group.markerIDs, due: nil))
            } else {
                let due = max(last.addingTimeInterval(Double(group.weeks) * 7 * day), today.addingTimeInterval(7 * day))
                add(NextTest(id: group.id, title: group.title, text: "Outside the range or worth a look: \(names(points)). Often repeated after about \(group.weeks) weeks. Your doctor may choose another time.",
                             reason: .outside, markerIDs: group.markerIDs, due: due))
            }
        }

        // 2. Values that a medicine can change.
        let soon = today.addingTimeInterval(14 * day)
        for intake in intakes where intake.isActive(on: today) {
            guard let substance = Substance.matching(intake.name) else { continue }
            for id in watched[substance.id] ?? [] {
                guard let marker = Catalog.byID[id], newest([id]).map({ today.timeIntervalSince($0) > 365 * day }) ?? true else { continue }
                add(NextTest(id: id, title: marker.name, text: "You take \(intake.name), and there is no result from the last 12 months. Ask your doctor whether it should be checked.",
                             reason: .untested, markerIDs: [id], due: soon))
            }
        }

        // 3. Nutrients that are harder to get on this diet.
        for guide in DietGuide.all(for: profile.audience) where !guide.markerIDs.isEmpty && guide.id != "protein" {
            let last = newest(guide.markerIDs)
            if let last, today.timeIntervalSince(last) <= 365 * day { continue }
            let text = last.map { "The last result is from \($0.formatted(date: .abbreviated, time: .omitted)). On \(profile.eating.phrase), a check about once a year makes sense." }
                ?? "No result yet. This is harder to get on \(profile.eating.phrase), so ask your doctor about a test."
            add(NextTest(id: guide.id, title: guide.name, text: text, reason: last == nil ? .untested : .old, markerIDs: guide.markerIDs, due: soon))
        }

        // 4. The general check-up in Germany.
        if age >= 35 {
            for group in groups where ["cholesterol", "sugar"].contains(group.id) {
                let last = newest(group.markerIDs)
                if let last, today.timeIntervalSince(last) <= 3 * 365 * day { continue }
                add(NextTest(id: group.id, title: group.title, text: "\(last == nil ? "No result yet." : "The last result is more than three years old.") In Germany, public health insurance pays for a check-up every three years from the age of 35, which includes this.",
                             reason: last == nil ? .untested : .old, markerIDs: group.markerIDs, due: soon))
            }
        }
        // Keeps the order within each reason.
        return found.enumerated().sorted { ($0.element.reason.rawValue, $0.offset) < ($1.element.reason.rawValue, $1.offset) }.map(\.element)
    }
}
