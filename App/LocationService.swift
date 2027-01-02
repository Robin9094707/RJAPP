import CoreLocation
import Foundation
import UIKit

struct MonitoredLovePlace: Hashable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    let radius: Double
    let notifyOnEnter: Bool
    let notifyOnExit: Bool
}

@MainActor
final class LocationService: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = LocationService()

    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var accuracyAuthorization: CLAccuracyAuthorization
    @Published private(set) var lastLocation: CLLocation?
    @Published private(set) var lastError: String?
    var onSharingChanged:(()->Void)?
    @Published var sharingEnabled: Bool {
        didSet {
            UserDefaults.standard.set(sharingEnabled, forKey: "rjlove.location-sharing")
            sharingEnabled ? start() : stop()
            onSharingChanged?()
        }
    }

    @Published var backgroundSharingEnabled: Bool = UserDefaults.standard.bool(forKey:"rjlove.background-location") {
        didSet {UserDefaults.standard.set(backgroundSharingEnabled,forKey:"rjlove.background-location"); if sharingEnabled {start()}}
    }
    @Published var photoLocationEnabled: Bool = UserDefaults.standard.object(forKey:"rjlove.photo-location") as? Bool ?? true {
        didSet {UserDefaults.standard.set(photoLocationEnabled,forKey:"rjlove.photo-location")}
    }
    var freshPhotoCoordinate: CLLocationCoordinate2D? {
        guard photoLocationEnabled,authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse,let value=lastLocation,abs(value.timestamp.timeIntervalSinceNow)<60,value.horizontalAccuracy>=0,value.horizontalAccuracy<=500 else {return nil}
        return value.coordinate
    }
    func requestPhotoLocation() {
        guard photoLocationEnabled else {return}
        if manager.authorizationStatus == .notDetermined {manager.requestWhenInUseAuthorization()}
        else if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {manager.requestLocation()}
    }
    var onLocation: ((CLLocation) -> Void)?
    var onGeofenceEvent: ((String, String, String) -> Void)?

    private let manager = CLLocationManager()
    /// Keeps "When in Use" sessions alive in the background (blue pill) and tells iOS we deliberately track.
    private var backgroundSession: CLBackgroundActivitySession?
    private var authorizationWaiter: CheckedContinuation<Void, Never>?
    private var placeNames: [String: String] = [:]

    private override init() {
        authorizationStatus = manager.authorizationStatus
        accuracyAuthorization = manager.accuracyAuthorization
        sharingEnabled = UserDefaults.standard.object(forKey: "rjlove.location-sharing") as? Bool ?? false
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 15
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = true
        manager.showsBackgroundLocationIndicator = false
    }

    func requestSetupAccess() async {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorizationWaiter = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    func requestRecordingLocation() {
        guard UserDefaults.standard.object(forKey:"rjlove.fart-locations") == nil || UserDefaults.standard.bool(forKey:"rjlove.fart-locations") else{return}
        if manager.authorizationStatus == .notDetermined{manager.requestWhenInUseAuthorization()}
        else if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse{manager.requestLocation()}
    }
    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    func requestAlways() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestAlwaysAuthorization()
        }
    }

    func requestTemporaryPrecision() {
        manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "PartnerMapPrecision")
    }

    /// 7.0: reliable background sharing. Updates no longer pause automatically (iOS would not resume
    /// them while suspended), accuracy is relaxed to save battery, and significant changes plus visits
    /// relaunch the app after it was closed so the partner map stays fresh.
    @Published private(set) var liveUntil: Date?
    var isLive: Bool { liveUntil.map { $0 > .now } ?? false }
    private var liveTask: Task<Void, Never>?
    /// Someone is watching live: precise and frequent for a few minutes, then back to the economical mode.
    func setLive(until: Date?) {
        guard sharingEnabled else { return }
        let next = until.flatMap { $0 > .now ? min($0, .now.addingTimeInterval(900)) : nil }
        guard next != nil || liveUntil != nil else { return }
        let wasLive = isLive
        liveUntil = next
        if (next != nil) != wasLive { start() }
        liveTask?.cancel()
        guard let next else { return }
        if !wasLive { manager.requestLocation() }
        liveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow)))
            if !Task.isCancelled { self?.liveUntil = nil; self?.start() }
        }
    }
    /// With "Always" iOS keeps delivering positions without the location sign in the Dynamic Island.
    /// Only "While Using" needs the visible background session, otherwise iOS would stop sharing.
    private func prepareBackgroundSession() {
        let visible = manager.authorizationStatus != .authorizedAlways
        manager.showsBackgroundLocationIndicator = visible
        if visible { if backgroundSession == nil { backgroundSession = CLBackgroundActivitySession() } }
        else { backgroundSession?.invalidate(); backgroundSession = nil }
    }
    /// The partner asked for a position now: send the newest one at once and a precise one right after.
    func answerRequest(until: Date?) {
        guard sharingEnabled else { return }
        answering = Date.now.addingTimeInterval(20)
        setLive(until: until)
        if let lastLocation, lastLocation.timestamp.timeIntervalSinceNow > -15 { Task { await BackgroundLocationUploader.shared.upload(lastLocation, force: true) } }
        // Restarting makes iOS deliver a position even when the iPhone lies still.
        manager.stopUpdatingLocation(); start()
        Task { try? await Task.sleep(for: .seconds(21)); if answering <= .now, answering != .distantPast { answering = .distantPast; start() } }
    }
    private var answering = Date.distantPast
    func enterBackground() {
        if sharingEnabled,backgroundSharingEnabled,
           manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            manager.allowsBackgroundLocationUpdates=true
            prepareBackgroundSession()
            manager.pausesLocationUpdatesAutomatically=false
            applyPace()
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates=false
            backgroundSession?.invalidate(); backgroundSession = nil
        }
        if sharingEnabled,manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
            if backgroundSharingEnabled { manager.startMonitoringVisits() }
        }
        anchor()
    }
    /// How closely this iPhone looks, decided by what it is doing. Resting costs next to nothing, a drive is measured finely.
    enum Pace: String { case resting, walking, driving, unknown }
    private(set) var pace = Pace.unknown
    private var stillSince: Date?
    var isDriving: Bool { pace == .driving }
    private func applyPace() {
        let active = UIApplication.shared.applicationState == .active
        if answering > .now { manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = kCLDistanceFilterNone }
        else if isLive { manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = RideSense.shared.inside ? kCLDistanceFilterNone : 3 }
        else if pace == .driving { closeUp = RideSense.shared.inside; manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = closeUp ? 15 : 35 }
        // Somebody waits for this person: the way counts, also on foot and in the bus.
        else if CompanionGuide.shared.trip != nil { manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = 20 }
        else if active { manager.desiredAccuracy = kCLLocationAccuracyBest; manager.distanceFilter = 15 }
        else if pace == .walking { manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters; manager.distanceFilter = 30 }
        // At rest only cell towers and Wi-Fi are used. The motion chip notices when you set off and switches back.
        else if pace == .resting { manager.desiredAccuracy = kCLLocationAccuracyKilometer; manager.distanceFilter = 250 }
        else { manager.desiredAccuracy = kCLLocationAccuracyHundredMeters; manager.distanceFilter = 60 }
    }
    /// Only a real drive is measured all the time, street by street. Getting out ends that at once.
    private var closeUp = false
    func companionChanged() { if sharingEnabled { applyPace(); if CompanionGuide.shared.trip != nil { answerRequest(until: nil) } } }
    private func setPace(_ next: Pace) {
        guard next != pace else { return }
        pace = next
        guard sharingEnabled, UIApplication.shared.applicationState == .active || backgroundSharingEnabled else { return }
        applyPace()
        // Setting off: take one good position at once, so the trip begins where it really began.
        if next == .driving || next == .walking { answering = max(answering, .now.addingTimeInterval(next == .driving ? 12 : 6)); applyPace(); endAnswering() }
    }
    private func endAnswering() {
        let until = answering
        Task { try? await Task.sleep(for: .seconds(max(1, until.timeIntervalSinceNow + 0.5))); if answering <= .now, answering != .distantPast { answering = .distantPast; applyPace() } }
    }
    private func watchPace(_ location: CLLocation) {
        // Without the motion permission the speed alone decides.
        let motion = DeviceStatusService.shared.motion
        if (DriveProof.trusted(location) ?? 0) > 7, motion != "Fahrrad" { stillSince = nil; setPace(.driving); return }
        if location.speed > 0.8, pace != .driving { stillSince = nil; if pace != .walking { setPace(.walking) }; return }
        if location.speed > 2.5 { stillSince = nil; return }
        if stillSince == nil { stillSince = .now }
        let still = Date.now.timeIntervalSince(stillSince ?? .now)
        // Where somebody lives or works nothing has to be watched closely for long.
        if still > (atKnownPlace(location) ? 100 : 240), motion == "Stationär" { setPace(.resting) } else if still > 420, motion != "Auto" { setPace(DeviceStatusService.shared.motionAuthorization == .authorized ? .resting : .unknown) }
    }
    private func atKnownPlace(_ location: CLLocation) -> Bool { manager.monitoredRegions.contains { $0.identifier.hasPrefix("rjlove.") && ($0 as? CLCircularRegion)?.contains(location.coordinate) == true } }
    private static let anchorID = "rjlove-anchor"
    /// A small circle around the current position. Leaving it lets iOS start RJ Love again after it was closed.
    private func anchor() {
        guard sharingEnabled, backgroundSharingEnabled, manager.authorizationStatus == .authorizedAlways, let here = lastLocation ?? manager.location,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        if let old = manager.monitoredRegions.first(where: { $0.identifier == Self.anchorID }) as? CLCircularRegion,
           here.distance(from: CLLocation(latitude: old.center.latitude, longitude: old.center.longitude)) < 60 { return }
        let region = CLCircularRegion(center: here.coordinate, radius: 150, identifier: Self.anchorID)
        region.notifyOnEntry = false; region.notifyOnExit = true
        manager.startMonitoring(for: region)
    }
    /// iOS is ending the app. A few seconds are left for the last position and the hint.
    func prepareForTermination() {
        guard sharingEnabled else { return }
        anchor(); RideSense.shared.interrupted()
        manager.startMonitoringSignificantLocationChanges(); if backgroundSharingEnabled { manager.startMonitoringVisits() }
        guard let last = lastLocation ?? manager.location, let request = BackgroundLocationUploader.shared.finalRequest(last) else { return }
        let done = DispatchSemaphore(value: 0)
        URLSession(configuration: .ephemeral).dataTask(with: request) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 3)
    }
    /// Called at launch: when iOS relaunched the app in the background for a location event,
    /// tracking resumes without waiting for any screen.
    func resumeAfterLaunch() {
        guard sharingEnabled else { return }
        if UIApplication.shared.applicationState != .active { enterBackground() }
        RideSense.shared.catchUp()
    }
    /// iOS started the app before the first unlock, when the settings could not be read yet.
    func readAgain() {
        backgroundSharingEnabled = UserDefaults.standard.bool(forKey: "rjlove.background-location")
        sharingEnabled = UserDefaults.standard.object(forKey: "rjlove.location-sharing") as? Bool ?? false
    }
    /// The app ends for a fresh start. Movement should be able to bring it back.
    func armForRestart() {
        guard UserDefaults.standard.bool(forKey: "rjlove.location-sharing"), UserDefaults.standard.bool(forKey: "rjlove.background-location"), manager.authorizationStatus == .authorizedAlways else { return }
        manager.startMonitoringSignificantLocationChanges(); manager.startMonitoringVisits()
    }
    func start() {
        guard sharingEnabled else { return }
        guard UIApplication.shared.applicationState == .active else {enterBackground();return}
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = backgroundSharingEnabled
            manager.pausesLocationUpdatesAutomatically = !backgroundSharingEnabled
            applyPace()
            if backgroundSharingEnabled { prepareBackgroundSession() }
            else { backgroundSession?.invalidate(); backgroundSession = nil }
            manager.startUpdatingLocation()
            manager.startMonitoringSignificantLocationChanges()
        case .notDetermined:
            requestWhenInUse()
        default:
            break
        }
    }

    func stop() {
        TrackLog.shared.clear(); FloorSense.shared.forget()
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.stopMonitoringVisits()
        backgroundSession?.invalidate(); backgroundSession = nil
        manager.allowsBackgroundLocationUpdates = false
        for region in manager.monitoredRegions where region.identifier.hasPrefix("rjlove.") || region.identifier == Self.anchorID { manager.stopMonitoring(for: region) }
    }

    /// The chip believes in a car. Only measuring closely can prove it.
    func suspectDrive() { stillSince = nil; setPace(.driving); manager.activityType = .automotiveNavigation }
    func updateActivity(_ motion: String) {
        switch motion {
        case "Auto": manager.activityType = .automotiveNavigation; stillSince = nil; setPace(.driving)
            // At once a look at where it goes, so the first seconds of a drive are not lost.
            if RideSense.shared.fresh, UIApplication.shared.applicationState != .active { manager.startUpdatingLocation() }
        case "Fahrrad", "Zu Fuß", "Laufen": manager.activityType = .fitness; stillSince = nil; setPace(.walking); FloorSense.shared.wake()
        case "Stationär":
            manager.activityType = .otherNavigation
            // A red light is not an arrival: `watchPace` waits a few minutes before it rests.
            if stillSince == nil { stillSince = .now }
            let since = stillSince
            Task { try? await Task.sleep(for: .seconds(250)); if stillSince == since, DeviceStatusService.shared.motion == "Stationär" { setPace(.resting) } }
        default: manager.activityType = .otherNavigation
        }
    }

    func synchronizeGeofences(_ places: [MonitoredLovePlace]) {
        let permitted = sharingEnabled ? places : []
        let desired = Dictionary(uniqueKeysWithValues: permitted.prefix(19).map { ("rjlove.\($0.id)", $0) })
        placeNames = Dictionary(uniqueKeysWithValues: desired.map { ($0.key, $0.value.name) })

        for region in manager.monitoredRegions where region.identifier.hasPrefix("rjlove.") && desired[region.identifier] == nil {
            manager.stopMonitoring(for: region)
        }
        guard manager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }

        let existing = Dictionary(manager.monitoredRegions.compactMap { $0 as? CLCircularRegion }.map { ($0.identifier, $0) }, uniquingKeysWith: { a, _ in a })
        for (identifier, place) in desired {
            let center = CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
            let radius = min(max(place.radius, 50), manager.maximumRegionMonitoringDistance)
            // A place that was moved or changed is watched anew, otherwise iOS would keep the old circle.
            if let old = existing[identifier], old.radius == radius, abs(old.center.latitude - center.latitude) < 0.000_01, abs(old.center.longitude - center.longitude) < 0.000_01, old.notifyOnEntry == place.notifyOnEnter, old.notifyOnExit == place.notifyOnExit { continue }
            let region = CLCircularRegion(center: center, radius: radius, identifier: identifier)
            region.notifyOnEntry = place.notifyOnEnter
            region.notifyOnExit = place.notifyOnExit
            manager.startMonitoring(for: region)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        accuracyAuthorization = manager.accuracyAuthorization
        if authorizationStatus != .notDetermined { authorizationWaiter?.resume(); authorizationWaiter = nil }
        if sharingEnabled, manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            start()
        }
        onSharingChanged?()  // the partner sees a changed permission at once
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let newest = locations.last, newest.horizontalAccuracy >= 0 else { return }
        for value in locations where sharingEnabled && value.horizontalAccuracy >= 0 && value.horizontalAccuracy <= 200 { TrackLog.shared.add(value, motion: DeviceStatusService.shared.motion) }
        let location = settled(newest)
        watchPace(newest)
        lastLocation = location
        RideSense.shared.look(newest)
        if sharingEnabled { FloorSense.shared.look(newest, precise: manager.desiredAccuracy <= 10, driving: pace == .driving) }
        if pace == .driving, closeUp != RideSense.shared.inside { applyPace() }
        CompanionGuide.shared.moved(newest)
        lastError = nil
        onLocation?(location)
        let asked = answering > .now && location.timestamp.timeIntervalSinceNow > -15
        if UIApplication.shared.applicationState != .active { anchor() }
        if asked, location.horizontalAccuracy <= 50 { answering = .distantPast; start() }
        if sharingEnabled {
            Task { await BackgroundLocationUploader.shared.upload(location, force: asked) }
        }
    }

    /// At rest iOS only answers roughly. As long as that still fits the last exact position, the exact one stays.
    private func settled(_ new: CLLocation) -> CLLocation {
        guard let old = lastLocation, new.horizontalAccuracy > max(65, old.horizontalAccuracy * 1.8), new.speed <= 1,
              new.timestamp.timeIntervalSince(old.timestamp) < 6 * 3600, new.distance(from: old) <= new.horizontalAccuracy + old.horizontalAccuracy else { return new }
        let value = CLLocation(coordinate: old.coordinate, altitude: old.altitude, horizontalAccuracy: old.horizontalAccuracy, verticalAccuracy: old.verticalAccuracy, timestamp: new.timestamp)
        if sharingEnabled { TrackLog.shared.add(value, motion: DeviceStatusService.shared.motion) }
        return value
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        guard sharingEnabled, CLLocationCoordinate2DIsValid(visit.coordinate) else { return }
        let location = CLLocation(coordinate: visit.coordinate, altitude: 0, horizontalAccuracy: visit.horizontalAccuracy, verticalAccuracy: -1, timestamp: .now)
        TrackLog.shared.add(location, motion: "Stationär")
        lastLocation = location
        onLocation?(location)
        if UIApplication.shared.applicationState != .active {
            Task { await BackgroundLocationUploader.shared.upload(location, force: true) }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let locationError = error as? CLError, locationError.code == .locationUnknown { return }
        lastError = error.localizedDescription
        DebugLogger.shared.log("Standortfehler: \(error.localizedDescription)", category: "Standort")
    }

    func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        guard sharingEnabled, region.identifier.hasPrefix("rjlove.") else { return }
        onGeofenceEvent?(String(region.identifier.dropFirst("rjlove.".count)), placeNames[region.identifier] ?? "Ort", "enter")
        answerRequest(until: nil)   // an exact position right away, so the border is no guess
    }

    func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        if region.identifier == Self.anchorID { RideSense.shared.catchUp(); answerRequest(until: nil); return }
        guard sharingEnabled, region.identifier.hasPrefix("rjlove.") else { return }
        onGeofenceEvent?(String(region.identifier.dropFirst("rjlove.".count)), placeNames[region.identifier] ?? "Ort", "exit")
        answerRequest(until: nil)
    }
}

/// Sends a small merged update (position, battery) right away while iOS grants background time.
/// Independent of AppState, so it also works when iOS relaunched the app only for a location event.
@MainActor final class BackgroundLocationUploader {
    static let shared = BackgroundLocationUploader()
    private var lastUpload = Date.distantPast
    private var lastSent: CLLocation?
    private var inFlight = false
    private var pending: CLLocation?

    func upload(_ location: CLLocation, force: Bool = false) async {
        if inFlight { pending = location; return }
        var next: CLLocation? = location
        var forced = force
        // Drain in a loop: a fix that arrives during an upload is sent right after it, never dropped.
        while let current = next {
            next = nil
            await send(current, force: forced)
            forced = false
            // The newest fix that arrived meanwhile is the current position: always send it.
            if let waiting = pending { pending = nil; next = waiting; forced = true }
        }
    }

    private func send(_ location: CLLocation, force: Bool) async {
        let moved = lastSent.map { location.distance(from: $0) } ?? .greatestFiniteMagnitude
        // While the car really moves everything goes out every few seconds, so the way can be followed live. At a red light 20 seconds are enough.
        let service = LocationService.shared
        let pause: Double = service.isLive ? (location.speed > 1 || RideSense.shared.inside ? 2 : 5) : RideSense.shared.fresh ? 8 : service.isDriving ? (RideSense.shared.inside && location.speed > 1 ? 6 : 20) : CompanionGuide.shared.trip != nil ? 20 : 60
        guard force || Date.now.timeIntervalSince(lastUpload) >= pause || moved >= 150 && !service.isDriving else { return }
        guard let bytes = UserDefaults.standard.data(forKey: AppState.profileKey),
              let profile = try? JSONDecoder().decode(ServerProfile.self, from: bytes),
              let url = AppState.normalizedServerURL(profile.baseURL),
              let token = KeychainStore.get(AppState.tokenKey) else { return }
        inFlight = true
        let box = BackgroundTaskBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "rj-location") {
            if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid }
        }
        defer {
            inFlight = false
            if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid }
        }
        let api = APIClient(background: true)
        api.configure(baseURL: url, token: token)
        do {
            // After a long time without a connection the oldest pieces go first.
            await Pulse.shared.handIn(api)
            let batch = TrackLog.shared.batch()
            var parcel = body(location, points: batch)
            if let run = await RunSense.shared.report() { parcel["run"] = run }
            let data = try JSONSerialization.data(withJSONObject: parcel)
            let answer = try await api.execute(try api.request(path: "/v1/presence/location", method: "POST", body: data), as: PresenceAnswer.self)
            LocationService.shared.setLive(until: answer.liveUntil?.rjDate)
            if answer.knowsRides { await DriveActivityService.shared.update(answer.ride) }
            lastUpload = .now; lastSent = location
            TrackLog.shared.sent(batch); Pulse.shared.reported()
            UserDefaults.standard.set(Date.now.rjISO8601, forKey: "rjlove.last-background-location-at")
        } catch {
            DebugLogger.shared.log("Hintergrundstandort: " + error.localizedDescription, category: "Standort")
        }
    }
    func finalRequest(_ location: CLLocation) -> URLRequest? {
        guard let api = APIClient.saved(), let data = try? JSONSerialization.data(withJSONObject: body(location, closed: true, points: TrackLog.shared.batch())) else { return nil }
        return try? api.request(path: "/v1/presence/location", method: "POST", body: data)
    }
    private func body(_ location: CLLocation, closed: Bool = false, points: [TrackLog.Point] = []) -> [String: Any] {
        UIDevice.current.isBatteryMonitoringEnabled = true
        var body: [String: Any] = [
            "latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
            "horizontal_accuracy": location.horizontalAccuracy, "altitude": location.altitude,
            "location_timestamp": location.timestamp.rjISO8601,
            "app_state": UIApplication.shared.applicationState == .active ? "foreground" : "background",
            "low_power_mode": ProcessInfo.processInfo.isLowPowerModeEnabled
        ]
        let status = DeviceStatusService.shared
        status.start()
        if status.networkType != "offline" { body["network_type"] = status.networkType; body["network_detail"] = status.networkDetail; body["link_quality"] = status.reception?.rawValue }
        if !points.isEmpty { body["points"] = TrackLog.json(points) }
        // More is waiting: the current position must not overtake it in the timeline.
        if TrackLog.shared.points.count > points.count { body["backlog"] = true }
        if let focused = FocusService.shared.refresh() { body["focused"] = focused }
        body["app_version"] = RJVersion.app; body["ios_version"] = UIDevice.current.systemVersion; body["thermal"] = Warmth.now.rawValue
        if status.motion != "Unbekannt" { body["motion"] = status.motion }
        if let ride = RideSense.shared.report { body["ride"] = ride }
        if location.verticalAccuracy > 0 { body["vertical_accuracy"] = location.verticalAccuracy }
        if let building = FloorSense.shared.report { body["building"] = building }
        // A speed iOS itself does not trust is not passed on.
        if let speed = location.speed <= 2 ? (location.speed >= 0 ? location.speed : nil) : DriveProof.trusted(location) { body["speed"] = speed }
        if location.course >= 0 { body["course"] = location.course }
        let level = UIDevice.current.batteryLevel
        if level >= 0 { body["battery_level"] = Int((level * 100).rounded()) }
        switch UIDevice.current.batteryState {
        case .charging: body["battery_state"] = "charging"
        case .full: body["battery_state"] = "full"
        case .unplugged: body["battery_state"] = "unplugged"
        default: break
        }
        if let data = try? JSONEncoder().encode(PhoneReport.current(closed: closed)), let report = try? JSONSerialization.jsonObject(with: data) { body["permissions"] = report }
        return body
    }
}

/// One complete report of this iPhone, also while no screen of RJ Love exists.
@MainActor enum PresenceReporter {
    static weak var app: AppState?
    static func send() async {
        if let app { await app.uploadPresence() }
        else if let last = LocationService.shared.lastLocation { await BackgroundLocationUploader.shared.upload(last, force: true) }
    }
}

struct PresenceAnswer: Decodable {
    let liveUntil: String?, ride: PresencePayload.Ride?
    /// False for servers before 13.6 and for answers that say nothing about rides.
    let knowsRides: Bool
    enum CodingKeys: String, CodingKey { case ride, liveUntil = "live_until" }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        liveUntil = try box.decodeIfPresent(String.self, forKey: .liveUntil); knowsRides = box.contains(.ride)
        ride = try? box.decodeIfPresent(PresencePayload.Ride.self, forKey: .ride)
    }
}

private final class BackgroundTaskBox: @unchecked Sendable { var id = UIBackgroundTaskIdentifier.invalid }
