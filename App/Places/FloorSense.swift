import CoreLocation
import CoreMotion
import Foundation
import UIKit

/// Feeds `FloorGauge` with the barometer, the position and counted stairs. It asks for nothing of its own:
/// without the permissions for the place and for motion it simply stays silent.
@MainActor final class FloorSense {
    static let shared = FloorSense()
    private let altimeter = CMAltimeter(), steps = CMPedometer(), defaults = UserDefaults.standard
    private static let key = "rjlove.floor-gauge", stamp = "rjlove.floor-gauge-at"
    private var gauge = FloorGauge()
    private var venue: (level: Int, at: Date)?
    private var running = false
    private var quietSince = Date.now
    private var heard: Date?
    private var told: PresencePayload.Building?
    private var telling: Task<Void, Never>?

    private init() {
        if let at = defaults.object(forKey: Self.stamp) as? Date, at.timeIntervalSinceNow > -43_200, let data = defaults.data(forKey: Self.key), let old = try? JSONDecoder().decode(FloorGauge.self, from: data) { gauge = old; heard = at }
    }

    /// What may be told right now. Maps of airports and malls name the floor themselves, they are never wrong by a storey.
    var building: PresencePayload.Building? {
        if let venue, venue.at.timeIntervalSinceNow > -1800 { return .init(level: venue.level, height: gauge.reading.map { $0.height.rounded() }, inside: true, sure: true, source: "venue") }
        guard let found = gauge.reading else { return nil }
        return .init(level: found.level, height: found.height.rounded(), inside: found.inside, sure: found.sure, source: "sensors")
    }
    var report: [String: Any]? { building.flatMap { try? JSONEncoder().encode($0) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }

    /// Every new position. `precise`: satellites were asked for, so their absence means something.
    func look(_ location: CLLocation, precise: Bool, driving: Bool) {
        let here = location.coordinate
        if driving || gauge.far(here.latitude, here.longitude, accuracy: location.horizontalAccuracy) { venue = nil; gauge.lost(); if driving { stop() }; changed(); if driving { return } }
        if let floor = location.floor { venue = (floor.level, .now) } else if let venue, venue.at.timeIntervalSinceNow < -120, precise { self.venue = nil }
        let satellites = location.speedAccuracy >= 0
        if satellites, location.horizontalAccuracy <= 15, location.speed >= 0.5 { gauge.outdoors(here.latitude, here.longitude, at: location.timestamp.timeIntervalSinceReferenceDate); venue = nil }
        else if precise, !satellites, location.horizontalAccuracy > 12 { gauge.covered() }
        wake(); changed()
    }
    /// Somebody gets up again: the barometer listens.
    func wake() {
        quietSince = .now
        guard !running, LocationService.shared.sharingEnabled, CMAltimeter.isRelativeAltitudeAvailable(), CMAltimeter.authorizationStatus() == .authorized else { return }
        running = true; gauge.restart(); count(since: heard)
        altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            MainActor.assumeIsolated { self?.hear(data) }
        }
    }
    func stop() { if running { altimeter.stopRelativeAltitudeUpdates(); running = false; gauge.restart() } }
    /// Sharing was switched off: nothing of it stays.
    func forget() { stop(); gauge = FloorGauge(); venue = nil; told = nil; heard = nil; defaults.removeObject(forKey: Self.key) }

    private func hear(_ data: CMAltitudeData) {
        let at = Date.now.addingTimeInterval(data.timestamp - ProcessInfo.processInfo.systemUptime), before = heard
        if !gauge.sample(at.timeIntervalSinceReferenceDate, data.relativeAltitude.doubleValue) { count(since: before) }
        heard = at
        if gauge.climbing { quietSince = .now }
        changed()
        // Ten minutes at rest: the barometer may rest as well. Getting up wakes it.
        if quietSince.timeIntervalSinceNow < -600 { stop() }
    }
    /// The iPhone counts stairs also while RJ Love sleeps.
    private func count(since: Date?) {
        guard gauge.known, let since, since.timeIntervalSinceNow < -20, CMPedometer.isFloorCountingAvailable() else { return }
        steps.queryPedometerData(from: max(since, .now.addingTimeInterval(-43_200)), to: .now) { [weak self] data, _ in
            let net = (data?.floorsAscended?.intValue ?? 0) - (data?.floorsDescended?.intValue ?? 0)
            Task { @MainActor in self?.gauge.stairs(net); self?.changed() }
        }
    }
    private func changed() {
        let now = building
        guard now?.level != told?.level || now?.inside != told?.inside || abs((now?.height ?? 0) - (told?.height ?? 0)) >= 2, !gauge.climbing else { return }
        told = now
        if let data = try? JSONEncoder().encode(gauge) { defaults.set(data, forKey: Self.key); defaults.set(Date.now, forKey: Self.stamp) }
        // Up or down the stairs the position hardly changes, so this has to be told on its own. A moment later, once it is settled.
        telling?.cancel()
        telling = Task {
            try? await Task.sleep(for: .seconds(5)); guard !Task.isCancelled, let last = LocationService.shared.lastLocation, last.timestamp.timeIntervalSinceNow > -3600 else { return }
            await BackgroundLocationUploader.shared.upload(last, force: true)
        }
    }
}
