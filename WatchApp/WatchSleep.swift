import CoreMotion
import Foundation
import HealthKit
import SwiftUI
import WatchKit

/// Tells the server when this watch finds sleep in Health, and when it is over. Only for whoever switched it on in "So geht’s mir".
/// It measures nothing itself: watchOS wakes the app when it has written something new.
@MainActor final class WatchSleep {
    static let shared = WatchSleep()
    private let store = HKHealthStore(), type = HKCategoryType(.sleepAnalysis), steps = CMPedometer(), defaults = UserDefaults.standard
    private var observer: HKObserverQuery?
    private var busy = false
    /// What was said last, so that the same is not sent over and over.
    private var said: Date? { get { defaults.object(forKey: "rjlove.watch.sleep-said") as? Date } set { defaults.set(newValue, forKey: "rjlove.watch.sleep-said") } }
    private(set) var on: Bool { get { defaults.bool(forKey: "rjlove.watch.sleep") } set { defaults.set(newValue, forKey: "rjlove.watch.sleep") } }

    /// The choice is made on the iPhone and arrives with the own state.
    func adopt(_ wanted: Bool) {
        guard wanted != on else { return }
        on = wanted
        if wanted { Task { await ask(); begin() } } else { end() }
    }
    /// Also right after watchOS started the app in the background: only then does the message get through.
    func begin() {
        guard on, observer == nil, HKHealthStore.isHealthDataAvailable() else { return }
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in Task { @MainActor in await WatchSleep.shared.look(); done() } }
        observer = query; store.execute(query)
        store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, _ in }
    }
    private func end() {
        if let observer { store.stop(observer) }; observer = nil; said = nil
        store.disableBackgroundDelivery(for: type) { _, _ in }
    }
    /// Once, and only while somebody looks at the watch.
    func ask() async {
        guard on, HKHealthStore.isHealthDataAvailable(), WKApplication.shared().applicationState == .active, (try? await store.statusForAuthorizationRequest(toShare: [], read: [type])) == .shouldRequest else { return }
        try? await store.requestAuthorization(toShare: [], read: [type])
    }
    func look() async {
        guard on, !busy, let api = WatchModel.shared.api else { return }
        busy = true; defer { busy = false }
        let pieces = await found(), last = pieces.filter(\.asleep).map(\.end).max()
        guard let last, let word = NapSense.judge(pieces, steps: await walked(since: last), now: .now) else { return }
        struct Answer: Decodable {}
        switch word {
        case .asleep(let since):
            if let said, Date.now.timeIntervalSince(said) < 900 { return }
            if (try? await api.post("/v1/chat/nap/sense", ["asleep": true, "at": since.rjISO8601], as: Answer.self)) != nil { said = .now }
        case .awake(let at):
            guard said != nil || WatchModel.shared.mine?.napping != nil else { return }
            if (try? await api.post("/v1/chat/nap/sense", ["asleep": false, "at": at.rjISO8601], as: Answer.self)) != nil { said = nil }
        }
    }
    private func found() async -> [NapSense.Piece] {
        let span = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-86400), end: nil)
        return await withCheckedContinuation { done in
            store.execute(HKSampleQuery(sampleType: type, predicate: span, limit: 400, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, _ in
                // "In bed" is neither sleep nor being awake. Only what a watch wrote counts.
                done.resume(returning: (samples as? [HKCategorySample] ?? []).compactMap { sample in
                    guard sample.value != HKCategoryValueSleepAnalysis.inBed.rawValue, sample.sourceRevision.productType?.hasPrefix("Watch") == true else { return nil }
                    return NapSense.Piece(start: sample.startDate, end: sample.endDate, asleep: sample.value != HKCategoryValueSleepAnalysis.awake.rawValue)
                })
            })
        }
    }
    private func walked(since: Date) async -> Int {
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .authorized, since < .now else { return 0 }
        return await withCheckedContinuation { done in steps.queryPedometerData(from: since, to: .now) { data, _ in done.resume(returning: data?.numberOfSteps.intValue ?? 0) } }
    }
}

/// The nap on the wrist: lie down, wake up.
struct WatchNap: View {
    @Environment(WatchModel.self) private var model
    @State private var working = false
    var body: some View {
        Section {
            if let nap = model.mine?.napping {
                Label(nap.line.prefix(1).uppercased() + nap.line.dropFirst(), systemImage: nap.kind == "rest" ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.headline)
                Button("Aufgewacht", systemImage: "sun.max.fill") { act { await model.nap("end") } }.foregroundStyle(.orange).accessibilityIdentifier("nap-awake")
            } else {
                ForEach([30, 60, 120, 240], id: \.self) { minutes in Button(minutes < 60 ? "30 Min. Nickerchen" : "\(minutes / 60) Std. Nickerchen", systemImage: "moon.zzz.fill") { act { await model.nap("start", minutes: minutes) } } }
            }
        } header: { Text("Nickerchen") } footer: { Text("\(model.name) sieht es sofort, und Nachrichten kommen leise an.") }
        .disabled(working)
    }
    private func act(_ work: @escaping () async -> Void) { working = true; Task { await work(); working = false } }
}
