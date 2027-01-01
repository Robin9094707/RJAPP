import CoreMotion
import HealthKit
import SwiftUI

/// Sleep of both: the last night, the history and the choices. The server decides who is asleep; this only shows it and hands on what Health knows.
@MainActor @Observable final class SleepCenter {
    enum Who: String, CaseIterable, Identifiable { case theirs, mine; var id: String { rawValue } }
    static let shared = SleepCenter()
    private(set) var state = SleepState()
    private(set) var known = false
    private(set) var histories: [String: SleepHistory] = [:]
    /// Nights with their phases, loaded when somebody opens one.
    private(set) var opened: [String: SleepBrief] = [:]
    private(set) var loading = false
    var problem: String?
    @ObservationIgnored weak var app: AppState?
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var observer: HKObserverQuery?
    @ObservationIgnored private var busy = false

    /// Servers before 13.17.0 know no nights.
    var enabled: Bool { app?.features?.sleepEnabled == true || Self.preview }
    static var preview: Bool { NapCenter.preview }
    /// Kept for the moments in which iOS starts the app without a page.
    nonisolated static var served: Bool { get { UserDefaults.standard.bool(forKey: "rjlove.sleep-served") } set { UserDefaults.standard.set(newValue, forKey: "rjlove.sleep-served") } }
    private static let introKey = "rjlove.sleep-intro", backfillKey = "rjlove.sleep-backfill", handedKey = "rjlove.sleep-handed"
    nonisolated static var introduced: Bool { UserDefaults.standard.bool(forKey: "rjlove.sleep-intro") }
    var introDue: Bool { enabled && known && !Self.introduced && app?.partner != nil && HKHealthStore.isHealthDataAvailable() }
    var name: String { app?.partner?.displayName ?? "Schatzi" }

    func person(_ who: Who) -> SleepState.Person { who == .mine ? state.mine : state.theirs }
    func nap(_ who: Who) -> PresencePayload.Nap? { who == .mine ? NapCenter.shared.mine : NapCenter.shared.theirs }
    /// What is true right now, in words.
    func now(_ who: Who) -> String {
        if let nap = nap(who) { return nap.line.prefix(1).uppercased() + nap.line.dropFirst() }
        if let woke = person(who).wokeAt.flatMap(SleepDates.date) { return "Wach seit " + SleepText.clock(woke) }
        if let night = person(who).night { return "Wach seit " + SleepText.clock(night.end) }
        return person(who).shared ? "Noch keine Nacht" : "Teilt gerade keinen Schlaf"
    }

    func adopt(_ value: SleepState) {
        let changed = value.theirs.night != state.theirs.night || value.mine.night != state.mine.night, first = !known
        if state != value { withAnimation(.smooth(duration: 0.35)) { state = value } }
        known = true; Self.served = true
        if changed, !first { histories = [:]; opened = [:] }
        if first { app?.offerForegroundMoments() }
        start()
        // Also tells the server that this iPhone can be asked at night.
        if first, !Self.preview { Task { await SleepSigns.send(); await hand(); await backfill() } }
    }

    // Reading

    private func get<T: Decodable>(_ path: String, _ query: [String: String], as type: T.Type) async throws -> T {
        guard let api = app?.api else { throw APIClientError.invalidResponse }
        var request = try api.request(path: path, method: "GET")
        if let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) { parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }; request.url = parts.url }
        return try await api.execute(request, as: type)
    }
    @discardableResult private func post<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type) async throws -> T {
        guard let api = app?.api else { throw APIClientError.invalidResponse }
        return try await api.execute(try api.request(path: path, method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: type)
    }
    private struct Done: Decodable {}

    func history(_ who: Who, days: Int) -> SleepHistory? { histories[who.rawValue + "\(days)"] }
    func load(_ who: Who, days: Int) async {
        guard enabled, history(who, days: days) == nil else { return }
        #if DEBUG
        if Self.preview { histories[who.rawValue + "\(days)"] = SleepSamples.history(days, who: who); return }
        #endif
        loading = true; defer { loading = false }
        do { let value = try await get("/v1/sleep/history", ["who": who.rawValue, "days": "\(days)"], as: SleepHistory.self); withAnimation(.smooth(duration: 0.35)) { histories[who.rawValue + "\(days)"] = value }; problem = nil }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
    func open(_ night: SleepBrief, _ who: Who) async {
        guard opened[night.id] == nil, night.estimated != true else { return }
        #if DEBUG
        if Self.preview { opened[night.id] = SleepSamples.detail(night); return }
        #endif
        if let value = try? await get("/v1/sleep/night", ["who": who.rawValue, "id": night.id], as: SleepBrief.self) { withAnimation(.smooth(duration: 0.35)) { opened[night.id] = value } }
    }

    // Choices

    func choose(share: Bool? = nil, report: Bool? = nil) async {
        var body: [String: Any] = [:]; if let share { body["share"] = share }; if let report { body["report"] = report }
        #if DEBUG
        if Self.preview { if let share { state.share = share; state.mine.shared = share }; if let report { state.report = report }; return }
        #endif
        do {
            adopt(try await post("/v1/sleep/choice", body, as: SleepState.self))
            if let share { app?.health.shareSleep = share; if share { await hand(force: true); await backfill() } }
            Haptics.selection()
        } catch { problem = error.localizedDescription; Haptics.warning() }
    }
    /// The answer to the one question of this version.
    func answer(_ yes: Bool) async {
        if yes {
            _ = await askHealth()
            await DeviceStatusService.shared.requestMotionAccess()
            UserDefaults.standard.set(true, forKey: Self.introKey)
            start(); await hand(force: true); Task { await backfill() }
        } else {
            UserDefaults.standard.set(true, forKey: Self.introKey)
            await choose(share: false); try? await NapCenter.shared.watch(false)
        }
    }
    /// Only sleep, nothing else. Whoever allowed it before is not asked again.
    func askHealth() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do { try await store.requestAuthorization(toShare: [], read: [SleepReader.type]); return true } catch { problem = error.localizedDescription; return false }
    }

    // What Health on this iPhone knows

    private var target: Int { Int(max(4, min(12, app?.health.sleepGoalHours ?? 8)) * 60) }
    /// Health tells the app when a night was written, also in the background.
    func start() {
        guard Self.served, Self.introduced, observer == nil, HKHealthStore.isHealthDataAvailable(), !Self.preview else { return }
        let query = HKObserverQuery(sampleType: SleepReader.type, predicate: nil) { _, done, _ in Task { @MainActor in await SleepCenter.shared.background(); done() } }
        observer = query; store.execute(query)
        store.enableBackgroundDelivery(for: SleepReader.type, frequency: .immediate) { _, _ in }
    }
    private func background() async {
        if app?.phase == .authenticated { await hand(); await backfill() }
        else if let api = APIClient.saved() { await hand(over: api) }
    }
    /// The newest night and the naps of the last days, each only once.
    func hand(force: Bool = false, over other: APIClient? = nil) async {
        guard Self.served, Self.introduced, !busy, !Self.preview, other != nil || state.share, let api = other ?? app?.api else { return }
        busy = true; defer { busy = false }
        guard let inputs = await SleepReader.inputs(store, from: .now.addingTimeInterval(-16 * 86400)), !inputs.isEmpty else { return }
        let target = target
        let (summary, naps) = await Task.detached(priority: .utility) { (SleepAnalyzer.analyze(inputs, targetMinutes: target), SleepAnalyzer.all(inputs, since: .now.addingTimeInterval(-3 * 86400), targetMinutes: target).naps) }.value
        guard let summary else { return }
        let mark = summary.night.startAt + summary.night.endAt + "\(summary.night.totalMinutes)|\(naps.count)|\(target)"
        guard force || mark != UserDefaults.standard.string(forKey: Self.handedKey) else { return }
        func send(_ path: String, _ body: [String: Any]) async -> Bool {
            guard let data = try? JSONSerialization.data(withJSONObject: body), let request = try? api.request(path: path, method: "POST", body: data) else { return false }
            return (try? await api.execute(request, as: Done.self)) != nil
        }
        if summary.night.totalMinutes >= 120, let body = SleepReader.body(summary), !(await send("/v1/sleep/night", body)) { return }
        if !naps.isEmpty, !(await send("/v1/sleep/nights", ["naps": SleepReader.naps(naps)])) { return }
        UserDefaults.standard.set(mark, forKey: Self.handedKey)
    }
    @ObservationIgnored private var filling = false
    /// Once: the nights of the last two years, a few at a time, so that the history is not empty at the beginning.
    func backfill() async {
        let mark = "1|" + (app?.me?.id ?? "")
        guard Self.served, Self.introduced, state.share, !filling, !Self.preview, app?.phase == .authenticated, UserDefaults.standard.string(forKey: Self.backfillKey) != mark else { return }
        filling = true; defer { filling = false }
        guard let inputs = await SleepReader.inputs(store, from: .now.addingTimeInterval(-745 * 86400)), !inputs.isEmpty else { return }
        let target = target
        let all = await Task.detached(priority: .background) { SleepAnalyzer.all(inputs, since: .now.addingTimeInterval(-730 * 86400), targetMinutes: target) }.value
        let bodies = all.nights.map { night in var night = night; night.history = []; return night }
        do {
            for start in stride(from: 0, to: bodies.count, by: 20) {
                try await post("/v1/sleep/nights", ["nights": bodies[start..<min(start + 20, bodies.count)].compactMap(SleepReader.body)], as: Done.self)
                try await Task.sleep(for: .milliseconds(250))
            }
            for start in stride(from: 0, to: all.naps.count, by: 150) { try await post("/v1/sleep/nights", ["naps": SleepReader.naps(Array(all.naps[start..<min(start + 150, all.naps.count)]))], as: Done.self) }
            UserDefaults.standard.set(mark, forKey: Self.backfillKey); histories = [:]
        } catch { DebugLogger.shared.log("Frühere Nächte: " + error.localizedDescription, category: "Health") }
    }
    #if DEBUG
    func pretend(_ app: AppState) { self.app = app; state = SleepSamples.state; known = true }
    #endif
}

/// Without an Apple Watch: lying still and locked at night means sleep, in all likelihood. Sent only when iOS lets the app run anyway.
@MainActor enum SleepSigns {
    private static let motion = CMMotionActivityManager(), steps = CMPedometer()
    private static var last: Date?
    static func send() async {
        guard SleepCenter.served, SleepCenter.introduced, last.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true, let api = APIClient.saved() else { return }
        last = .now
        let locked = !UIApplication.shared.isProtectedDataAvailable
        var body: [String: Any] = ["locked": locked]
        if locked {
            guard CMMotionActivityManager.authorizationStatus() == .authorized, let since = await still() else { return }
            body["still_since"] = since.rjISO8601; body["steps"] = await walked()
        }
        struct Answer: Decodable {}
        guard let data = try? JSONSerialization.data(withJSONObject: body), let request = try? api.request(path: "/v1/sleep/signs", method: "POST", body: data) else { return }
        _ = try? await api.execute(request, as: Answer.self)
    }
    /// The end of the last movement within twelve hours.
    private static func still() async -> Date? {
        guard CMMotionActivityManager.isActivityAvailable() else { return nil }
        let from = Date.now.addingTimeInterval(-12 * 3600)
        return await withCheckedContinuation { done in
            motion.queryActivityStarting(from: from, to: .now, to: .main) { found, _ in
                guard let found, !found.isEmpty else { done.resume(returning: nil); return }
                var since: Date? = from, moving = false
                for piece in found {
                    let moves = (piece.walking || piece.running || piece.cycling || piece.automotive) && piece.confidence != .low
                    if moves { moving = true } else if moving, piece.stationary { since = piece.startDate; moving = false }
                }
                done.resume(returning: moving ? nil : since)
            }
        }
    }
    private static func walked() async -> Int {
        guard CMPedometer.isStepCountingAvailable() else { return 0 }
        return await withCheckedContinuation { done in steps.queryPedometerData(from: .now.addingTimeInterval(-1800), to: .now) { data, _ in done.resume(returning: data?.numberOfSteps.intValue ?? 0) } }
    }
}

#if DEBUG
/// Made-up nights for the simulator.
enum SleepSamples {
    static func night(_ back: Int, who: SleepCenter.Who = .theirs) -> SleepBrief {
        var seed = UInt64(back * 7919 + (who == .mine ? 31 : 7)); func chance(_ range: ClosedRange<Int>) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return range.lowerBound + Int((seed >> 33) % UInt64(range.count)) }
        let day = Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now))!
        let start = day.addingTimeInterval(Double(chance(-75...25)) * 60), whole = chance(385...500), awake = chance(6...38), asleep = whole - awake
        let deep = asleep * chance(12...20) / 100, rem = asleep * chance(18...26) / 100
        let length = SleepScore.length(minutes: asleep, target: 480, deep: deep, rem: rem), bed = Double(chance(19...30)), calm = SleepScore.calm(awake: awake, count: 2)
        let guess = back == 9
        return SleepBrief(id: "N\(back)\(who.rawValue)", day: "\(back)", startAt: SleepDates.string(start), endAt: SleepDates.string(start.addingTimeInterval(Double(whole) * 60)), totalMinutes: asleep, estimated: guess, score: Int((length + bed + calm).rounded()), remMinutes: guess ? nil : rem, coreMinutes: guess ? nil : asleep - deep - rem, deepMinutes: guess ? nil : deep, awakeMinutes: guess ? nil : awake, wakeCount: guess ? nil : 2, durationPoints: length, consistencyPoints: bed, interruptionPoints: guess ? nil : calm, targetMinutes: 480, baselineNights: 13, source: guess ? "iPhone" : "Apple Watch")
    }
    static func detail(_ night: SleepBrief) -> SleepBrief {
        var night = night, at = night.start; let end = night.end
        let pattern: [(SleepStage, Double)] = [(.core, 22), (.deep, 34), (.core, 25), (.rem, 14), (.awake, 4), (.core, 40), (.deep, 22), (.core, 28), (.rem, 26), (.core, 44), (.awake, 9), (.core, 38), (.rem, 38), (.core, 300)]
        var pieces: [SleepSegment] = []
        for (stage, minutes) in pattern { let next = min(end, at.addingTimeInterval(minutes * 60)); guard next > at else { break }; pieces.append(.init(stage: stage, startAt: SleepDates.string(at), endAt: SleepDates.string(next))); at = next }
        night.segments = pieces; return night
    }
    static func history(_ days: Int, who: SleepCenter.Who) -> SleepHistory {
        let naps = [2, 5, 11, 17].map { back in let start = Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: .now))!.addingTimeInterval(14.4 * 3600); return SleepHistory.Nap(startAt: SleepDates.string(start), endAt: SleepDates.string(start.addingTimeInterval(Double(25 + back * 3) * 60)), minutes: 25 + back * 3, source: "health") }
        return .init(nights: (0..<min(days, 500)).filter { $0 % 23 != 6 }.map { night($0, who: who) }, naps: naps, first: nil, log: traces)
    }
    static var traces: [SleepTrace] {
        func at(_ hours: Double) -> String { SleepDates.string(.now.addingTimeInterval(-hours * 3600)) }
        return [.init(kind: "nap", startAt: at(5), endAt: at(3.8), startedBy: "hand", asleepAt: at(4.7), asleepBy: "watch", endedBy: "watch"), .init(kind: "sleep", startAt: at(21), endAt: at(13.4), startedBy: "watch", asleepAt: at(21), asleepBy: "watch", endedBy: "app"), .init(kind: "rest", startAt: at(29), endAt: at(28.5), startedBy: "wrist", endedBy: "time"), .init(kind: "sleep", startAt: at(46), endAt: at(38), startedBy: "phone", asleepAt: at(46), asleepBy: "phone", endedBy: "phone")]
    }
    static var state: SleepState { .init(mine: .init(shared: true, night: night(0, who: .mine), wokeAt: nil), theirs: .init(shared: true, night: night(0), wokeAt: nil)) }
}
#endif
