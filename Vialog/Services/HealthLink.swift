import Foundation
import HealthKit

/// Exchanges blood pressure, weight and waist with Apple Health, only when asked to.
/// Lab results stay in Vialog, as Apple Health does not accept them from apps.
struct HealthLink {
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private let store = HKHealthStore()
    private let weight = HKQuantityType(.bodyMass), waist = HKQuantityType(.waistCircumference)
    private let upper = HKQuantityType(.bloodPressureSystolic), lower = HKQuantityType(.bloodPressureDiastolic)
    private let pressure = HKCorrelationType(.bloodPressure)

    /// Everything from the last five years that this person does not have yet.
    func newValues(for profile: Profile, known: Set<UUID>) async throws -> [BodyValue] {
        try await store.requestAuthorization(toShare: [], read: [weight, waist, upper, lower])
        let recent = HKQuery.predicateForSamples(withStart: Date.now.addingTimeInterval(-5 * 365.25 * 86_400), end: nil)
        var found: [BodyValue] = []
        for (type, kind, unit) in [(weight, BodyValue.Kind.weight, HKUnit.gramUnit(with: .kilo)), (waist, .waist, .meterUnit(with: .centi))] {
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: recent)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 2000)
            found += try await query.result(for: store).filter(isForeign).map {
                BodyValue(id: $0.uuid, profileID: profile.id, kind: kind, date: $0.startDate, value: ($0.quantity.doubleValue(for: unit) * 10).rounded() / 10)
            }
        }
        let query = HKSampleQueryDescriptor(predicates: [.correlation(type: pressure, predicate: recent)], sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 2000)
        found += try await query.result(for: store).filter(isForeign).compactMap { reading in
            func number(_ type: HKQuantityType) -> Double? {
                (reading.objects(for: type).first as? HKQuantitySample)?.quantity.doubleValue(for: .millimeterOfMercury()).rounded()
            }
            guard let first = number(upper), let second = number(lower) else { return nil }
            return BodyValue(id: reading.uuid, profileID: profile.id, kind: .bloodPressure, date: reading.startDate, value: first, second: second)
        }
        return found.filter { $0.isValid && !known.contains($0.id) }
    }

    func save(_ item: BodyValue) async throws {
        func sample(_ type: HKQuantityType, _ unit: HKUnit, _ value: Double) -> HKQuantitySample {
            HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: item.date, end: item.date)
        }
        switch item.kind {
        case .weight:
            try await store.requestAuthorization(toShare: [weight], read: [])
            try await store.save(sample(weight, .gramUnit(with: .kilo), item.value))
        case .waist:
            try await store.requestAuthorization(toShare: [waist], read: [])
            try await store.save(sample(waist, .meterUnit(with: .centi), item.value))
        case .bloodPressure:
            guard let second = item.second else { return }
            try await store.requestAuthorization(toShare: [upper, lower], read: [])
            let parts: Set<HKSample> = [sample(upper, .millimeterOfMercury(), item.value), sample(lower, .millimeterOfMercury(), second)]
            try await store.save(HKCorrelation(type: pressure, start: item.date, end: item.date, objects: parts))
        }
    }

    /// Not written by Vialog itself, which would come back as a copy.
    private func isForeign(_ sample: HKSample) -> Bool { sample.sourceRevision.source != .default() }
}
