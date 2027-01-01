import CoreMotion
import Foundation
import HealthKit
import SwiftUI
import WatchKit

/// Notices that somebody sleeps or is up again, and hands on how the night was. On for everybody since 13.17; the choice is made in "So geht’s mir".
/// It measures nothing itself: it looks at the pulse and the steps the watch writes down anyway, whenever watchOS wakes the app.
/// The pulse is only judged here and never leaves the watch for this.
@MainActor final class WatchSleep {
    static let shared = WatchSleep()
    private let store = HKHealthStore(), steps = CMPedometer(), defaults = UserDefaults.standard
    private let sleep = SleepReader.type, pulse = HKQuantityType(.heartRate), resting = HKQuantityType(.restingHeartRate), unit = HKUnit.count().unitDivided(by: .minute())
    private var observers: [HKObserverQuery] = []
    private var busy = false
    /// What was said last, so that the same is not sent over and over.
    private var said: Date? { get { defaults.object(forKey: "rjlove.watch.sleep-said") as? Date } set { defaults.set(newValue, forKey: "rjlove.watch.sleep-said") } }
    private var handed: String? { get { defaults.string(forKey: "rjlove.watch.sleep-night") } set { defaults.set(newValue, forKey: "rjlove.watch.sleep-night") } }
    private(set) var on: Bool { get { defaults.bool(forKey: "rjlove.watch.sleep") } set { defaults.set(newValue, forKey: "rjlove.watch.sleep") } }
    /// While somebody sleeps, and in the evening, looking more often is worth it.
    var soon: Bool { on && (said != nil || Self.night(.now)) }
    static func night(_ date: Date) -> Bool { let hour = Calendar.current.component(.hour, from: date); return hour >= 21 || hour < 10 }

    /// The choice is made on the iPhone and arrives with the own state.
    func adopt(_ wanted: Bool) {
        if wanted != on { on = wanted; if !wanted { end(); return } }
        guard on, observers.isEmpty else { return }
        Task { await ask(); begin(); await look() }
    }
    /// Also right after watchOS started the app in the background: only then does the message get through.
    func begin() {
        guard on, observers.isEmpty, HKHealthStore.isHealthDataAvailable() else { return }
        for (type, often) in [(sleep as HKSampleType, HKUpdateFrequency.immediate), (pulse, .hourly)] {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in Task { @MainActor in await WatchSleep.shared.look(); done() } }
            observers.append(query); store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: often) { _, _ in }
        }
    }
    private func end() {
        observers.forEach(store.stop); observers = []; said = nil; handed = nil
        for type in [sleep as HKSampleType, pulse] { store.disableBackgroundDelivery(for: type) { _, _ in } }
    }
    /// Once, and only while somebody looks at the watch.
    func ask() async {
        let types: Set<HKObjectType> = [sleep, pulse, resting]
        guard on, HKHealthStore.isHealthDataAvailable(), WKApplication.shared().applicationState == .active, (try? await store.statusForAuthorizationRequest(toShare: [], read: types)) == .shouldRequest else { return }
        try? await store.requestAuthorization(toShare: [], read: types)
    }
    func look() async {
        guard on, !busy, let api = WatchModel.shared.api else { return }
        busy = true; defer { busy = false }
        struct Answer: Decodable {}
        let inputs = await SleepReader.inputs(store, from: .now.addingTimeInterval(-86400)) ?? []
        var signs = NapSense.Signs()
        signs.pieces = inputs.filter { $0.stage != .bed }.map { .init(start: $0.start, end: $0.end, asleep: $0.stage.asleep) }
        signs.beats = await beats(hours: 4); signs.rest = await rest()
        signs.steps = await walked(minutes: 20); signs.hour = await walked(minutes: 60)
        let battery = WKInterfaceDevice.current().batteryState
        signs.charging = battery == .charging || battery == .full
        signs.night = Self.night(.now); signs.saying = said != nil || WatchModel.shared.mine?.napping?.byWatch == true
        switch NapSense.judge(signs, now: .now) {
        case .asleep(let since):
            if said.map({ Date.now.timeIntervalSince($0) > 900 }) ?? true, (try? await api.post("/v1/chat/nap/sense", ["asleep": true, "at": since.rjISO8601], as: Answer.self)) != nil { said = .now }
        case .awake(let at): if (try? await api.post("/v1/chat/nap/sense", ["asleep": false, "at": at.rjISO8601], as: Answer.self)) != nil { said = nil }
        case nil: break
        }
        // Servers before 13.17.0 do not know nights.
        if !inputs.isEmpty, WatchModel.shared.features?.sleepEnabled == true { await hand(api) }
    }
    /// The phases of the night and the naps, as soon as Apple has written them.
    private func hand(_ api: WatchAPI) async {
        struct Answer: Decodable {}
        guard let all = await SleepReader.inputs(store, from: .now.addingTimeInterval(-16 * 86400)), !all.isEmpty else { return }
        if let goal = WatchModel.shared.sleep?.mine.night?.targetMinutes { defaults.set(goal, forKey: "rjlove.watch.sleep-goal") }
        let known = defaults.integer(forKey: "rjlove.watch.sleep-goal"), goal = (240...720).contains(known) ? known : 480
        let (summary, naps) = await Task.detached(priority: .utility) { (SleepAnalyzer.analyze(all, targetMinutes: goal), SleepAnalyzer.all(all, since: .now.addingTimeInterval(-2 * 86400)).naps) }.value
        guard let summary else { return }
        let mark = summary.night.startAt + summary.night.endAt + "\(summary.night.totalMinutes)|\(naps.count)"
        guard mark != handed else { return }
        if summary.night.totalMinutes >= 120, let body = SleepReader.body(summary), (try? await api.post("/v1/sleep/night", body, as: Answer.self)) == nil { return }
        if !naps.isEmpty, (try? await api.post("/v1/sleep/nights", ["naps": SleepReader.naps(naps)], as: Answer.self)) == nil { return }
        handed = mark
    }
    private func beats(hours: Double) async -> [NapSense.Beat] {
        let span = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-hours * 3600), end: nil), unit = unit
        return await withCheckedContinuation { done in
            store.execute(HKSampleQuery(sampleType: pulse, predicate: span, limit: 400, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, samples, _ in
                done.resume(returning: (samples as? [HKQuantitySample] ?? []).map { NapSense.Beat(at: $0.endDate, bpm: $0.quantity.doubleValue(for: unit)) })
            })
        }
    }
    /// Apple's own resting pulse of the last days, otherwise what is usual in the calmest hours.
    private func rest() async -> Double? {
        let span = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-7 * 86400), end: nil), unit = unit
        let known: Double? = await withCheckedContinuation { done in
            store.execute(HKStatisticsQuery(quantityType: resting, quantitySamplePredicate: span, options: .discreteAverage) { _, value, _ in done.resume(returning: value?.averageQuantity()?.doubleValue(for: unit)) })
        }
        if let known { return known }
        let all = await beats(hours: 72).map(\.bpm).sorted()
        return all.count >= 40 ? all[all.count / 5] : nil
    }
    private func walked(minutes: Double) async -> Int {
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .authorized else { return 0 }
        return await withCheckedContinuation { done in steps.queryPedometerData(from: .now.addingTimeInterval(-minutes * 60), to: .now) { data, _ in done.resume(returning: data?.numberOfSteps.intValue ?? 0) } }
    }
}

/// How the last night was, for both.
struct WatchNight: View {
    let title: String
    let night: SleepBrief
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 5)
                    Circle().trim(from: 0, to: Double(night.score ?? 0) / 100).stroke(LinearGradient(colors: [Color(red: 0.72, green: 0.68, blue: 1), LovePalette.violet], startPoint: .top, endPoint: .bottom), style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text(night.score.map(String.init) ?? "–").font(.system(.body, design: .rounded, weight: .bold)).monospacedDigit().minimumScaleFactor(0.7)
                }.frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                    Text(night.length).font(.footnote.weight(.bold)).minimumScaleFactor(0.8)
                    Text(night.clock).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            if let deep = night.deepMinutes, let rem = night.remMinutes { Text("Tief \(SleepText.short(deep)) · REM \(SleepText.short(rem))" + (night.awakeMinutes.map { $0 > 0 ? " · Wach \(SleepText.short($0))" : "" } ?? "")).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(10).frame(maxWidth: .infinity).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).privacySensitive().accessibilityElement(children: .combine).accessibilityLabel("\(title): \(night.length) geschlafen" + (night.score.map { ", Schlafindex \($0), \(SleepLevel($0).title)" } ?? ""))
    }
}

/// The nap on the wrist: lie down, wake up.
struct WatchTrace: View {
    let trace: SleepTrace
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Zuletzt: " + trace.title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Label(SleepText.clock(trace.start) + "  " + SleepBy.began(trace.startedBy), systemImage: SleepBy.symbol(trace.startedBy))
            if let end = trace.end { Label(SleepText.clock(end) + "  " + SleepBy.ended(trace.endedBy), systemImage: SleepBy.symbol(trace.endedBy)) }
        }.font(.caption2).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).privacySensitive().accessibilityElement(children: .combine)
    }
}
struct WatchNap: View {
    @Environment(WatchModel.self) private var model
    @State private var working = false
    var body: some View {
        Section {
            if let nap = model.mine?.napping {
                Label(nap.line.prefix(1).uppercased() + nap.line.dropFirst(), systemImage: nap.kind == "rest" ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.headline)
                if let by = nap.startedBy { Label(SleepBy.began(by) + ", " + SleepText.clock(nap.start), systemImage: SleepBy.symbol(by)).font(.caption2).foregroundStyle(.secondary) }
                Button("Aufgewacht", systemImage: "sun.max.fill") { act { await model.nap("end") } }.foregroundStyle(.orange).accessibilityIdentifier("nap-awake")
            } else {
                ForEach([30, 60, 120, 240], id: \.self) { minutes in Button(minutes < 60 ? "30 Min. Nickerchen" : "\(minutes / 60) Std. Nickerchen", systemImage: "moon.zzz.fill") { act { await model.nap("start", minutes: minutes) } } }
            }
        } header: { Text("Nickerchen") } footer: { Text("\(model.name) sieht es sofort, und Nachrichten kommen leise an.") }
        .disabled(working)
    }
    private func act(_ work: @escaping () async -> Void) { working = true; Task { await work(); working = false } }
}
