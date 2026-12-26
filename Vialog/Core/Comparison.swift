import Foundation

/// All results side by side: one row per marker, one column per test, newest first.
struct Comparison {
    struct Cell: Hashable {
        let text: String
        let status: RangeStatus
    }

    struct Row: Identifiable, Hashable {
        let marker: Marker
        let unit: String
        /// Nil where the test did not include this marker.
        let cells: [Cell?]
        var id: String { marker.id }
        var isEverOutside: Bool { cells.contains { $0?.status.isOutside == true } }
    }

    let tests: [BloodTest]
    let rows: [Row]

    @MainActor
    static func make(profile: Profile, store: Store) -> Comparison {
        let tests = store.tests(for: profile)
        let columns = tests.map { test in
            Dictionary(store.points(in: test, profile: profile).map { ($0.marker.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        var markers: [String: Marker] = [:]
        for column in columns { for (id, point) in column { markers[id] = point.marker } }
        // The same order as everywhere else in the app.
        let ordered = BodySystem.allCases.flatMap { system in store.allMarkers.filter { $0.system == system && markers[$0.id] != nil } }
        let rows = ordered.map { marker -> Row in
            let unit = store.displayUnit(marker)
            return Row(marker: marker, unit: unit.symbol, cells: columns.map { column in
                column[marker.id].map { Cell(text: $0.evaluation.text(in: unit), status: $0.evaluation.status) }
            })
        }
        return Comparison(tests: tests, rows: rows)
    }
}
