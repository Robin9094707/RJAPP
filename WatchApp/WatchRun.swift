import CoreMotion
import Foundation
import HealthKit

/// Looks back over the last minutes when the watch is awake anyway. No workout, no sensor of its own, so it costs next to nothing.
@MainActor final class WatchRun {
    static let shared = WatchRun()
    private let steps = CMPedometer(), store = HKHealthStore(), beat = HKQuantityType(.heartRate)

    /// Once and calmly, and only after the iPhone shares vital values.
    func ask() async {
        guard HKHealthStore.isHealthDataAvailable(), (try? await store.statusForAuthorizationRequest(toShare: [], read: [beat])) == .shouldRequest else { return }
        try? await store.requestAuthorization(toShare: [], read: [beat])
    }
    func report(open: Bool) async -> [String: Any]? {
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .authorized else { return nil }
        let running = await quick()
        var body: [String: Any] = ["running": running, "shared": open]
        if running, open, let (pulse, at) = await newest() { body["pulse"] = pulse; body["pulse_at"] = at.rjISO8601 }
        return body
    }
    /// Whoever takes more than 140 steps a minute for three minutes runs. Walking fast stays clearly below.
    private func quick() async -> Bool {
        await withCheckedContinuation { done in
            steps.queryPedometerData(from: .now.addingTimeInterval(-180), to: .now) { data, _ in done.resume(returning: (data?.numberOfSteps.intValue ?? 0) >= 420) }
        }
    }
    private func newest() async -> (Int, Date)? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let recent = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-600), end: nil)
        return await withCheckedContinuation { done in
            store.execute(HKSampleQuery(sampleType: beat, predicate: recent, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, found, _ in
                done.resume(returning: (found?.first as? HKQuantitySample).map { (Int($0.quantity.doubleValue(for: .count().unitDivided(by: .minute())).rounded()), $0.endDate) })
            })
        }
    }
}
