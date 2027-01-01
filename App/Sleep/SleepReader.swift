import Foundation
import HealthKit

/// Reads sleep out of Health, the same way on iPhone and watch. Nothing is ever written there.
enum SleepReader {
    static let type = HKCategoryType(.sleepAnalysis)
    /// nil when Health cannot be read, for example while the iPhone is locked.
    static func inputs(_ store: HKHealthStore, from: Date, to: Date = .now) async -> [SleepInput]? {
        guard HKHealthStore.isHealthDataAvailable() else { return nil }
        let span = HKQuery.predicateForSamples(withStart: from, end: to)
        return await withCheckedContinuation { done in
            store.execute(HKSampleQuery(sampleType: type, predicate: span, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                done.resume(returning: (samples as? [HKCategorySample])?.compactMap(input))
            })
        }
    }
    private static func input(_ sample: HKCategorySample) -> SleepInput? {
        let stage: SleepStage
        switch HKCategoryValueSleepAnalysis(rawValue: sample.value) {
        case .inBed: stage = .bed
        case .awake: stage = .awake
        case .asleepCore: stage = .core
        case .asleepDeep: stage = .deep
        case .asleepREM: stage = .rem
        case .asleepUnspecified: stage = .unspecified
        default: return nil
        }
        return SleepInput(start: sample.startDate, end: sample.endDate, stage: stage, sourceID: sample.sourceRevision.source.bundleIdentifier + "|" + (sample.device?.name ?? ""), sourceName: sample.sourceRevision.source.name)
    }
    /// The newest night as the server takes it.
    static func body(_ summary: SleepSummary) -> [String: Any]? {
        (try? JSONEncoder().encode(summary)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    static func naps(_ naps: [SleepNight]) -> [[String: Any]] { naps.suffix(200).map { ["start_at": $0.startAt, "end_at": $0.endAt] } }
}
