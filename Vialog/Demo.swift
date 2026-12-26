#if DEBUG
import SwiftUI

/// Opens one screen with made-up data, so the build machine can take pictures of it.
/// Started with "-demoScreen home". Not part of the app people install.
enum Demo {
    static var screen: String? { UserDefaults.standard.string(forKey: "demoScreen") }

    @MainActor static let store = makeStore()

    @MainActor
    private static func makeStore() -> Store {
        let store = Store(url: URL.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)/vialog.json"))
        guard screen != "welcome" else { return store }
        let day: TimeInterval = 86_400
        var person = Profile(name: "Robin", sex: .female, birthDate: Date.now.addingTimeInterval(-36.4 * 365.25 * day))
        person.diet = .vegan
        person.heightCm = 170
        person.targets = ["ldl": ValueRange(high: 100)]
        store.save(person)
        store.save(Profile(name: "Alex", sex: .male, birthDate: Date.now.addingTimeInterval(-41.2 * 365.25 * day)))
        let tests: [(days: Double, values: [(String, Double)])] = [
            (700, [("ferritin", 9), ("hemoglobin", 11.4), ("b12", 310), ("tsh", 2.1), ("ldl", 128), ("hdl", 58), ("vitamin_d", 14), ("glucose", 88), ("alt", 22)]),
            (380, [("ferritin", 21), ("hemoglobin", 12.6), ("b12", 280), ("tsh", 2.4), ("ldl", 119), ("hdl", 61), ("vitamin_d", 24), ("glucose", 91), ("alt", 19), ("potassium", 4.2)]),
            (25, [("ferritin", 12), ("hemoglobin", 12.3), ("b12", 420), ("tsh", 4.6), ("ldl", 108), ("hdl", 63), ("vitamin_d", 38), ("glucose", 86), ("alt", 18), ("potassium", 4.4),
                  ("creatinine", 0.8), ("crp", 1.2), ("folate", 9), ("zinc", 84), ("wbc", 5.9), ("platelets", 240)])
        ]
        for (index, test) in tests.enumerated() {
            var saved = BloodTest(profileID: person.id, date: Date.now.addingTimeInterval(-test.days * day), country: .germany,
                                  results: test.values.map { LabResult(markerID: $0.0, value: $0.1, unit: Catalog.byID[$0.0]?.baseUnit.symbol ?? "") })
            saved.place = ["Example Lab", "Sample Clinic", "Example Lab"][index]
            store.save(saved)
        }
        store.save(Intake(profileID: person.id, name: "Vitamin B12", dose: "250 µg daily", start: Date.now.addingTimeInterval(-300 * day), markerIDs: ["b12"]))
        store.save(Intake(profileID: person.id, name: "Iron", dose: "50 mg every other day", start: Date.now.addingTimeInterval(-420 * day), markerIDs: ["ferritin", "hemoglobin"]))
        store.save(Intake(profileID: person.id, name: "Calcium", start: Date.now.addingTimeInterval(-90 * day), markerIDs: ["calcium"]))
        for (index, item) in [(128.0, 82.0, 71.5), (131, 84, 70.8), (126, 79, 70.1)].enumerated() {
            let date = Date.now.addingTimeInterval(-Double(60 - index * 28) * day)
            store.update {
                $0.bodyValues = ($0.bodyValues ?? []) + [BodyValue(profileID: person.id, kind: .bloodPressure, date: date, value: item.0, second: item.1),
                                                         BodyValue(profileID: person.id, kind: .weight, date: date, value: item.2)]
            }
        }
        store.select(person)
        return store
    }

    struct Screen: View {
        @Environment(Store.self) private var store

        var body: some View {
            let test = store.profile.flatMap { store.tests(for: $0).first }
            switch Demo.screen {
            case "tests": MainTabs(tab: .tests)
            case "markers": MainTabs(tab: .markers)
            case "supplements": MainTabs(tab: .intakes)
            case "test": NavigationStack { if let test { TestDetailView(testID: test.id) } }
            case "marker": NavigationStack { MarkerDetailView(markerID: "ferritin") }
            case "assessment": NavigationStack { OverviewView() }
            case "next": NavigationStack { NextTestsView() }
            case "summary": NavigationStack { SummaryView() }
            case "compare": NavigationStack { CompareView() }
            case "body": NavigationStack { BodyView() }
            case "settings": SettingsView()
            case "editor": TestEditor(test: test)
            case "person": ProfileEditor(profile: store.profile)
            case "intake": IntakeEditor(intake: nil, suggestion: "Vitamin D")
            case "welcome": WelcomeView()
            default: MainTabs()
            }
        }
    }
}
#endif
