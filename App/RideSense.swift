import CoreLocation
import CoreMotion
import Foundation
import UIKit
import UserNotifications

/// Judges the motion chip together with the speed: driving, waiting at a red light, or really got out and walked.
/// It measures nothing of its own. Steps are looked up only when somebody seems to have left the car.
@MainActor final class RideSense {
    static let shared = RideSense()
    enum Phase: String { case moving, waiting, left }
    struct Signs { var automotive = false, stationary = false, onFoot = false, running = false, sure = false, since = Date.now }

    private(set) var phase: Phase? { didSet { defaults.set(phase?.rawValue, forKey: "rjlove.ride-phase") } }
    private(set) var at: Date { didSet { defaults.set(at, forKey: "rjlove.ride-at") } }
    /// Since when this drive goes on. The first minutes are told more often, so it is noticed quickly.
    private(set) var began = Date.distantPast
    private(set) var signs = Signs()
    private var lastRolling = Date.distantPast, counting = false
    /// Satellites, motion chip and shaking together. Without this proof nothing counts as a drive.
    private var proof = DriveProof(), proven = Date.distantPast
    /// Somebody said it is no drive. For a while only an unmistakable one is believed again.
    private var doubted = Date.distantPast
    private let defaults = UserDefaults.standard, steps = CMPedometer()
    /// So long somebody may sit in a standing car before it counts as something else.
    private static let patience: TimeInterval = 720
    /// The last sign of a ride before RJ Love was closed, until it is clear what became of it.
    private var cut: Date?
    /// Told to the server: this is still the ride from before.
    private var resumed: Date?
    private let history = CMMotionActivityManager()
    private var lastHistory = Date.distantPast
    /// On foot since the last rolling.
    private var onFootSince: Date?

    private init() {
        phase = defaults.string(forKey: "rjlove.ride-phase").flatMap(Phase.init); at = defaults.object(forKey: "rjlove.ride-at") as? Date ?? .distantPast
        let age = -at.timeIntervalSinceNow
        if inside, age > 20, age < 10_800 { cut = at }
        if age > Self.patience { if inside { phase = nil } } else if inside { lastRolling = at; proven = at }
    }
    /// Sitting in a car, bus or train right now, also while it stands.
    var inside: Bool { phase == .moving || phase == .waiting }
    var fresh: Bool { inside && Date.now.timeIntervalSince(began) < 90 }

    /// What the server gets with every position. Nothing once the ride is long over.
    var report: [String: Any]? {
        guard let phase else { return nil }
        if phase == .left { return Date.now.timeIntervalSince(at) < 900 ? ["phase": phase.rawValue, "at": (gotOut ?? at).rjISO8601] : nil }
        var words = ["phase": phase.rawValue, "at": Date.now.rjISO8601]
        if let resumed, -resumed.timeIntervalSinceNow < 10_800 { words["resumed"] = resumed.rjISO8601 }
        return words
    }

    // Closed in the middle of a ride

    private static let noticeID = "rjlove-ride-cut"
    /// Swiped away. iOS alone decides whether it starts RJ Love again, so a tap is offered as the quickest way back.
    func interrupted() {
        guard inside else { return }
        at = .now
        let words = UNMutableNotificationContent()
        words.title = "Deine Fahrt macht Pause"; words.body = "Tippe hier, dann geht dieselbe Fahrt weiter."
        words.threadIdentifier = Self.noticeID; words.interruptionLevel = .active
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.noticeID, content: words, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 6, repeats: false)))
    }
    /// At every start and whenever iOS says that the iPhone went somewhere: what did the motion chip write down meanwhile?
    func catchUp() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.noticeID])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.noticeID])
        guard CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized, LocationService.shared.sharingEnabled, Date.now.timeIntervalSince(lastHistory) > 25 else { return }
        lastHistory = .now
        // Measure at once, the judgement follows a moment later.
        if cut != nil { LocationService.shared.suspectDrive() }
        let from = cut ?? .now.addingTimeInterval(-300), end = Date.now
        history.queryActivityStarting(from: from.addingTimeInterval(-60), to: end, to: .main) { found, _ in
            let pieces = (found ?? []).map { RideStory.Piece(start: $0.startDate, chip: Self.chip($0)) }
            Task { @MainActor in await self.judge(pieces, until: end) }
        }
    }
    nonisolated private static func chip(_ a: CMMotionActivity) -> DriveProof.Chip {
        let sure = a.confidence != .low
        if a.cycling { return .bike }
        if a.automotive { return sure ? .car : .maybe }
        if a.walking || a.running { return sure ? .foot : .unknown }
        return a.stationary && sure ? .still : .unknown
    }
    private func judge(_ pieces: [RideStory.Piece], until end: Date) async {
        guard let cut else {
            // Nothing was running. A car within the last minutes is worth measuring closely.
            if !inside, pieces.suffix(3).contains(where: { $0.chip == .car }) { LocationService.shared.suspectDrive() }
            return
        }
        self.cut = nil
        var steps: [Int] = []
        for walk in RideStory.walks(pieces, until: end) { steps.append(await count(walk)) }
        guard phase != .moving else { resumed = cut; tell(); return }     // measured again already
        switch RideStory.judge(pieces, steps: steps, from: cut, until: end) {
        case .left(let moment):
            phase = .left; at = .now; gotOut = moment; rest(); tell()
            if pieces.last?.chip == .car { LocationService.shared.suspectDrive() }
        case .riding:
            resumed = cut; lastRolling = .now; proven = .now; phase = .waiting; at = .now; began = .now
            DeviceStatusService.shared.settle("Auto"); LocationService.shared.suspectDrive(); tell()
        case .unknown:
            if end.timeIntervalSince(cut) < 1800 { resumed = cut }     // should it go on after all, it is the same ride
        }
    }
    private func count(_ span: DateInterval) async -> Int {
        guard CMPedometer.isStepCountingAvailable() else { return 0 }
        return await withCheckedContinuation { done in steps.queryPedometerData(from: span.start, to: span.end) { data, _ in done.resume(returning: data?.numberOfSteps.intValue ?? 0) } }
    }
    /// When somebody really got out. `at` only says when that was noticed.
    private var gotOut: Date?

    /// The chip has a new opinion. Gives back the name of the motion that is shown and stored.
    func motion(_ activity: CMMotionActivity, named name: String) -> String {
        signs = Signs(automotive: activity.automotive, stationary: activity.stationary, onFoot: activity.walking || activity.running, running: activity.running,
                      sure: activity.confidence != .low, since: activity.startDate)
        look(nil)
        // Standing at a red light is still "Auto", and a weak guess about walking does not end a drive.
        if inside { return "Auto" }
        // The chip alone is only a suspicion: now it is measured closely, and "Auto" is said once it is proven.
        if name == "Auto" { LocationService.shared.suspectDrive(); ShakeSense.shared.feel(); return "Unbekannt" }
        return name
    }
    private var chip: DriveProof.Chip {
        if DeviceStatusService.shared.motion == "Fahrrad" { return .bike }
        if signs.automotive { return signs.sure ? .car : .maybe }
        if signs.onFoot { return signs.sure ? .foot : .unknown }
        return signs.stationary && signs.sure ? .still : .unknown
    }
    /// By hand: it was no drive, or it is over.
    func finish() {
        phase = nil; at = .now; cut = nil; resumed = nil; lastRolling = .distantPast; proven = .distantPast; proof = DriveProof(); doubted = .now.addingTimeInterval(900); rest()
    }
    /// The chip only reports changes. Without this "Auto" would stay although the drive is over.
    private func rest() { DeviceStatusService.shared.settle(signs.onFoot ? signs.running ? "Laufen" : "Zu Fuß" : signs.stationary ? "Stationär" : "Unbekannt") }

    func look(_ location: CLLocation?) {
        let now = Date.now
        if let location, location.timestamp.timeIntervalSinceNow > -40 { proof.add(DriveProof.Fix(location)) }
        let pace = proof.pace(at: now)
        if let pace { lastPace = pace }
        if !inside, (pace ?? 0) > 5 { ShakeSense.shared.feel() }
        let found = proof.rolling(chip: chip, still: ShakeSense.shared.still, doubted: doubted > now, at: now)
        if found { proven = now }
        // Once proven, the chip may carry it through a tunnel, but not for ever.
        let carried = inside && signs.automotive && signs.sure && !signs.stationary && (pace ?? 2) > 1.5 && now.timeIntervalSince(proven) < 900
        if found || carried || inside && proof.stillRolling(at: now) {
            lastRolling = now; onFootSince = nil; set(.moving); return
        }
        guard inside else { if phase == .left, now.timeIntervalSince(at) > 900 { phase = nil }; return }
        if signs.onFoot, signs.sure, (pace ?? 0) < 2.5 { if onFootSince == nil { onFootSince = max(signs.since, lastRolling) }; count() }
        // A tunnel takes the satellites away in the middle of the way. That is no arrival.
        let tunnel = !signs.onFoot && (proof.fixes.last.map { now.timeIntervalSince($0.at) > 60 } ?? true) && lastPace > 6
        if now.timeIntervalSince(lastRolling) > (tunnel ? 1800 : Self.patience) { phase = nil; rest(); tell(); return }
        if now.timeIntervalSince(lastRolling) > 6 || signs.stationary { set(.waiting) }
    }
    private var lastPace = 0.0
    private func set(_ next: Phase) {
        if next == .moving { gotOut = nil }
        let old = phase; if old == next { if next != .left { at = .now }; return }
        phase = next; at = .now
        if next == .moving, old == nil || old == .left { began = .now; DeviceStatusService.shared.settle("Auto") }
        // Waiting is told with the next position. Setting off and getting out are worth a message of their own.
        if next == .moving && old != .waiting { tell() }
    }
    /// Getting out only counts after about two minutes of steady steps. Using the iPhone, standing on the street or going to a seat never ends a ride.
    private func count() {
        guard !counting, let begin = onFootSince, CMPedometer.isStepCountingAvailable() else { return }
        counting = true
        Task {
            let now = Date.now
            let all = await count(DateInterval(start: min(begin, now), end: now)), lately = await count(DateInterval(start: now.addingTimeInterval(-60), end: now))
            counting = false
            guard inside, onFootSince == begin else { return }
            if RideStory.walking(steps: all, lately: lately, seconds: now.timeIntervalSince(begin)) {
                phase = .left; at = now; gotOut = begin; resumed = nil; onFootSince = nil; DeviceStatusService.shared.settle(signs.running ? "Laufen" : "Zu Fuß"); tell()
            } else if signs.onFoot {
                try? await Task.sleep(for: .seconds(15)); if inside, signs.onFoot { look(LocationService.shared.lastLocation) }
            }
        }
    }
    private func tell() { if let last = LocationService.shared.lastLocation, LocationService.shared.sharingEnabled { Task { await BackgroundLocationUploader.shared.upload(last, force: true) } } }
}

/// Notices somebody running, and looks up the pulse the Apple Watch put into Health meanwhile.
@MainActor final class RunSense {
    static let shared = RunSense()
    private var since: Date?, last: Date?, asked = Date.distantPast
    private var pulse: (Int, Date)?
    func motion(_ name: String) {
        if name == "Laufen" { if since == nil { since = .now }; last = .now }
        else if let last, Date.now.timeIntervalSince(last) > 60 || name == "Auto" { since = nil; self.last = nil; pulse = nil }
    }
    /// A sprint to the bus is not a run: it counts after a good minute. The chip only reports changes, so a steady run stays one.
    var running: Bool { guard let since else { return false }; return Date.now.timeIntervalSince(since) > 75 && (DeviceStatusService.shared.motion == "Laufen" || last.map { Date.now.timeIntervalSince($0) < 60 } == true) }
    func report() async -> [String: Any]? {
        guard running, let since else { return nil }
        let health = HealthService.shared, shared = health.sharingEnabled && health.shareVitals
        var body: [String: Any] = ["since": since.rjISO8601, "shared": shared]
        guard shared else { return body }
        // A locked iPhone cannot read Health. Then the watch tells the pulse by itself.
        if Date.now.timeIntervalSince(asked) > 50 { asked = .now; if let found = await health.freshPulse() { pulse = found } }
        if let pulse, pulse.1.timeIntervalSinceNow > -600 { body["pulse"] = pulse.0; body["pulse_at"] = pulse.1.rjISO8601 }
        return body
    }
}
