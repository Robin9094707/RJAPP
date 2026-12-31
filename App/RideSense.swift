import CoreLocation
import CoreMotion
import Foundation
import UIKit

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
    private var lastRolling = Date.distantPast, quick = 0, counting = false
    private let defaults = UserDefaults.standard, steps = CMPedometer()
    /// So long somebody may sit in a standing car before it counts as something else.
    private static let patience: TimeInterval = 720

    private init() {
        phase = defaults.string(forKey: "rjlove.ride-phase").flatMap(Phase.init); at = defaults.object(forKey: "rjlove.ride-at") as? Date ?? .distantPast
        if at.timeIntervalSinceNow < -3600 { phase = nil } else if inside { lastRolling = at }
    }
    /// Sitting in a car, bus or train right now, also while it stands.
    var inside: Bool { phase == .moving || phase == .waiting }
    var fresh: Bool { inside && Date.now.timeIntervalSince(began) < 90 }

    /// What the server gets with every position. Nothing once the ride is long over.
    var report: [String: Any]? {
        guard let phase else { return nil }
        if phase == .left { return Date.now.timeIntervalSince(at) < 900 ? ["phase": phase.rawValue, "at": at.rjISO8601] : nil }
        return ["phase": phase.rawValue, "at": Date.now.rjISO8601]
    }

    /// The chip has a new opinion. Gives back the name of the motion that is shown and stored.
    func motion(_ activity: CMMotionActivity, named name: String) -> String {
        signs = Signs(automotive: activity.automotive, stationary: activity.stationary, onFoot: activity.walking || activity.running, running: activity.running,
                      sure: activity.confidence != .low, since: activity.startDate)
        look(LocationService.shared.lastLocation)
        // Standing at a red light is still "Auto", and a weak guess about walking does not end a drive.
        if inside { return "Auto" }
        // A weak guess about a car while nothing moves is none: a phone on the table shakes as well.
        if name == "Auto", !signs.sure, speed < 4 { return "Unbekannt" }
        return name
    }
    private var speed: Double { guard let here = LocationService.shared.lastLocation, here.timestamp.timeIntervalSinceNow > -40 else { return 0 }; return max(0, here.speed) }

    func look(_ location: CLLocation?) {
        let now = Date.now, here = location.flatMap { $0.timestamp.timeIntervalSinceNow > -40 && $0.speed >= 0 && $0.horizontalAccuracy <= 100 ? $0 : nil }, pace = here?.speed ?? 0
        let wheels = !signs.onFoot && DeviceStatusService.shared.motion != "Fahrrad"
        quick = here != nil && pace > 7 ? quick + 1 : 0
        if signs.automotive && !signs.stationary && (signs.sure || pace > 4) && (pace > 1.5 || here == nil) || pace > 7 && wheels && quick >= 2 || inside && pace > 4.5 {
            lastRolling = now; set(.moving); return
        }
        guard inside else { if phase == .left, now.timeIntervalSince(at) > 900 { phase = nil }; return }
        if signs.onFoot, signs.sure, pace < 2.5 { count() }
        if now.timeIntervalSince(lastRolling) > Self.patience { phase = nil; tell(); return }
        if now.timeIntervalSince(lastRolling) > 6 || signs.stationary { set(.waiting) }
    }
    private func set(_ next: Phase) {
        let old = phase; if old == next { if next != .left { at = .now }; return }
        phase = next; at = .now
        if next == .moving, old == nil || old == .left { began = .now }
        // Waiting is told with the next position. Setting off and getting out are worth a message of their own.
        if next == .moving && old != .waiting { tell() }
    }
    /// Got out only counts with real steps since the car stood: a bumpy road also looks like walking for a moment.
    private func count() {
        guard !counting, CMPedometer.isStepCountingAvailable() else { return }
        counting = true
        let from = max(signs.since, lastRolling), begin = signs.since > lastRolling ? signs.since : lastRolling
        steps.queryPedometerData(from: from, to: .now) { data, _ in
            let number = data?.numberOfSteps.intValue ?? 0
            Task { @MainActor in
                self.counting = false
                guard self.inside, self.signs.onFoot else { return }
                if number >= 18 { self.phase = .left; self.at = begin; DeviceStatusService.shared.settle(self.signs.running ? "Laufen" : "Zu Fuß"); self.tell() }
                else { try? await Task.sleep(for: .seconds(12)); if self.inside, self.signs.onFoot { self.look(LocationService.shared.lastLocation) } }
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
