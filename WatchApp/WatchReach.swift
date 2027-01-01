import AVFAudio
import CoreLocation
import CoreMotion
import UserNotifications
import WatchConnectivity
import WatchKit
import WidgetKit

/// Notices when watch and iPhone are apart, and then says now and then where the watch is.
/// It measures nothing continuously: one coarse position when the watch wakes up anyway.
@MainActor final class WatchReach: NSObject {
    static let shared = WatchReach()
    private let defaults = UserDefaults.standard, places = CLLocationManager(), steps = CMPedometer()
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []
    private var patience: Task<Void, Never>?
    private var busy = false

    private(set) var apart: Bool { get { defaults.bool(forKey: "rjlove.watch.apart") } set { defaults.set(newValue, forKey: "rjlove.watch.apart") } }
    /// Only true when the iPhone shares its place. The server checks it once more.
    var sharing: Bool { get { defaults.bool(forKey: "rjlove.watch.sharing") } set { defaults.set(newValue, forKey: "rjlove.watch.sharing") } }
    /// Only true when the iPhone shares vital values. Without that the pulse is never even read here.
    private(set) var pulse: Bool { get { defaults.bool(forKey: "rjlove.watch.pulse") } set { defaults.set(newValue, forKey: "rjlove.watch.pulse") } }
    private var pinged: Date? { get { defaults.object(forKey: "rjlove.watch.pinged") as? Date } set { defaults.set(newValue, forKey: "rjlove.watch.pinged") } }
    /// What the server took last. A message lost on the way is repeated at the next chance.
    private var said: Bool { get { defaults.bool(forKey: "rjlove.watch.said") } set { defaults.set(newValue, forKey: "rjlove.watch.said") } }
    private var lost: Bool { get { defaults.bool(forKey: "rjlove.watch.lost") } set { defaults.set(newValue, forKey: "rjlove.watch.lost") } }
    /// The permissions the server knows, so a change goes out at the next chance.
    private var checked: String? { get { defaults.string(forKey: "rjlove.watch.checked") } set { defaults.set(newValue, forKey: "rjlove.watch.checked") } }
    private var told: Date { get { defaults.object(forKey: "rjlove.watch.told") as? Date ?? .distantPast } set { defaults.set(newValue, forKey: "rjlove.watch.told") } }

    private override init() { super.init(); places.delegate = self; places.desiredAccuracy = kCLLocationAccuracyHundredMeters; WKInterfaceDevice.current().isBatteryMonitoringEnabled = true }
    func clear() { patience?.cancel(); apart = false; said = false; lost = false; checked = nil; sharing = false; pinged = nil; told = .distantPast; WCSession.default.outstandingUserInfoTransfers.filter { $0.userInfo[WatchWire.ping] != nil }.forEach { $0.cancel() } }

    // MARK: Together or apart

    /// The iPhone answered or took something: both are together.
    func met() { WatchNet.shared.near = true; patience?.cancel(); pinged = nil; lost = false; apart = false; if said { Task { await report() } } }

    /// While the app is on screen. A short gap is normal, so it only counts after a while.
    func look() {
        guard WatchModel.shared.account != nil, WCSession.default.activationState == .activated else { return }
        patience?.cancel()
        patience = Task {
            letter()
            // Clearly gone counts after some twenty seconds. Mere silence needs longer, and the letter must still lie here.
            var gone = 0, silent = 0
            while gone < 3, silent < 4 {
                switch await ask() { case true?: met(); return; case false?: WatchNet.shared.near = false; gone += 1; case nil: silent += 1 }
                if gone < 3, silent < 4 { try? await Task.sleep(for: .seconds(10)) }
                guard !Task.isCancelled, WKApplication.shared().applicationState == .active else { return }
            }
            guard !Task.isCancelled, gone == 3 || open || lost else { return }
            WatchNet.shared.near = false; apart = true; await report()
        }
    }
    /// "Reachable" alone can be out of date, so the iPhone has to answer. nil: neither a yes nor a clear no.
    private func ask() async -> Bool? {
        guard WCSession.default.isReachable else { return false }
        let once = Once()
        return await withCheckedContinuation { done in
            WCSession.default.sendMessage([WatchWire.ping: 1], replyHandler: { _ in once.run { done.resume(returning: true) } }, errorHandler: { error in
                let code = (error as? WCError)?.code
                once.run { done.resume(returning: code == .notReachable || code == .deliveryFailed || code == .transferTimedOut ? false : nil) }
            })
            Task { try? await Task.sleep(for: .seconds(9)); once.run { done.resume(returning: WCSession.default.isReachable ? nil : false) } }
        }
    }
    private final class Once: @unchecked Sendable {
        private let lock = NSLock(); private var used = false
        func run(_ work: () -> Void) { lock.lock(); let first = !used; used = true; lock.unlock(); if first { work() } }
    }

    /// In the background nothing tells directly whether the iPhone is near. A small letter that stays undelivered does.
    func tick() async {
        guard WatchModel.shared.account != nil else { return }
        let line = WCSession.default
        if line.activationState == .activated, line.isCompanionAppInstalled {
            if lost { apart = true }; if let pinged, open { if Date.now.timeIntervalSince(pinged) > 600 { apart = true } } else { letter() }
        }
        if apart != said || Date.now.timeIntervalSince(told) > (apart ? 840 : 10_800) { await report() }
    }
    /// Says that this watch is there and what it is allowed to do, so both can see it.
    func tell() async {
        guard WatchModel.shared.account != nil else { return }
        let mark = await check().mark
        if mark != checked || Date.now.timeIntervalSince(told) > 1800 { await report() }
    }
    /// The iPhone noticed a run and the server asks for the pulse.
    func tellRun() async { guard WatchModel.shared.account != nil else { return }; await report() }
    /// Somebody wants to know where this is, right now. Answered also side by side with the iPhone: the server decides whose place counts.
    func asked() async {
        guard WatchModel.shared.account != nil else { return }
        if WCSession.default.activationState == .activated {
            if await ask() == true { WatchNet.shared.near = true; patience?.cancel(); pinged = nil; lost = false; apart = false }
            else if WCSession.default.isCompanionAppInstalled { if lost { apart = true } else if let pinged, open { if Date.now.timeIntervalSince(pinged) > 120 { apart = true } } else { letter() } }
        }
        for _ in 0..<20 where busy { try? await Task.sleep(for: .seconds(1)) }
        await report(asked: true)
    }
    func check() async -> PresencePayload.Watch.Check {
        let device = WKInterfaceDevice.current(), notices = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        var value = PresencePayload.Watch.Check()
        switch notices { case .denied: value.notifications = "no"; case .notDetermined: value.notifications = "open"; default: value.notifications = "yes" }
        switch places.authorizationStatus { case .authorizedAlways: value.location = "yes"; case .authorizedWhenInUse: value.location = "inUse"; case .notDetermined: value.location = "open"; default: value.location = "no" }
        if !CMPedometer.isStepCountingAvailable() { value.motion = "none" }
        else { switch CMPedometer.authorizationStatus() { case .authorized: value.motion = "yes"; case .notDetermined: value.motion = "open"; default: value.motion = "no" } }
        switch AVAudioApplication.shared.recordPermission { case .granted: value.microphone = "yes"; case .undetermined: value.microphone = "open"; default: value.microphone = "no" }
        value.version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String; value.system = device.systemVersion
        if device.batteryLevel >= 0 { value.battery = Int((device.batteryLevel * 100).rounded()); value.charging = device.batteryState == .charging || device.batteryState == .full }
        return value
    }
    private var open: Bool { WCSession.default.outstandingUserInfoTransfers.contains { $0.userInfo[WatchWire.ping] != nil } }
    /// watchOS gave the letter back: the iPhone was not there to take it.
    func missed() { lost = true }
    private func letter() { if !open { pinged = .now; WCSession.default.transferUserInfo([WatchWire.ping: Date.now.timeIntervalSince1970]) } else if pinged == nil { pinged = .now } }
    func plan() {
        guard WatchModel.shared.account != nil else { return }
        let soon: Double = WatchSleep.shared.soon ? 15 : apart ? 30 : pinged == nil ? 45 : 15
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: .now.addingTimeInterval(soon * 60), userInfo: nil) { _ in }
    }

    // MARK: Telling the server

    private func report(asked: Bool = false) async {
        guard !busy, let api = WatchModel.shared.api else { return }
        busy = true; defer { busy = false }
        let state = apart, check = await check()
        var body: [String: Any] = ["apart": state]
        if let data = try? JSONEncoder().encode(check), let known = try? JSONSerialization.jsonObject(with: data) { body["check"] = known }
        if asked { body["asked"] = true }
        if state || asked {
            let device = WKInterfaceDevice.current(), loading = device.batteryState == .charging || device.batteryState == .full
            if device.batteryLevel >= 0 { body["battery_level"] = Int((device.batteryLevel * 100).rounded()) }
            body["charging"] = loading
            body["worn"] = loading ? false : await worn()
            if sharing, let place = await locate(fresh: asked) {
                body["latitude"] = place.coordinate.latitude; body["longitude"] = place.coordinate.longitude
                body["horizontal_accuracy"] = place.horizontalAccuracy; body["location_timestamp"] = place.timestamp.rjISO8601
            }
        }
        if let run = await WatchRun.shared.report(open: pulse) { body["run"] = run }
        struct Answer: Decodable { let sharing: Bool; let check: Bool?; let pulse: Bool? }
        // Servers before 13.4 do not know this. Then nothing is shown, and nothing is lost.
        if let answer = try? await api.post("/v1/presence/watch", body, as: Answer.self) { sharing = answer.sharing; pulse = answer.pulse == true; told = .now; said = state; if answer.check == true { checked = check.mark } }
        if state != apart, said == state { busy = false; await report() }
    }
    /// watchOS does not tell whether it is on a wrist. Whoever uses it or walks with it wears it.
    private func worn() async -> Bool {
        if WKApplication.shared().applicationState == .active { return true }
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .authorized else { return false }
        return await withCheckedContinuation { done in steps.queryPedometerData(from: .now.addingTimeInterval(-1800), to: .now) { data, _ in done.resume(returning: (data?.numberOfSteps.intValue ?? 0) >= 20) } }
    }

    // MARK: Place

    /// Asked once, calmly, and only when the iPhone shares its place.
    func prepare() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--lab-open=") }) { return }
        #endif
        if CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() == .notDetermined {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in steps.queryPedometerData(from: .now.addingTimeInterval(-60), to: .now) { _, _ in done.resume() } }
        }
        if sharing, places.authorizationStatus == .notDetermined { places.requestAlwaysAuthorization() }
        else if pulse { await WatchRun.shared.ask() }
    }
    private func locate(fresh: Bool = false) async -> CLLocation? {
        guard places.authorizationStatus == .authorizedAlways || places.authorizationStatus == .authorizedWhenInUse else { return nil }
        if let last = places.location, last.timestamp.timeIntervalSinceNow > (fresh ? -10 : -120), last.horizontalAccuracy >= 0, last.horizontalAccuracy < (fresh ? 60 : 200) { return last }
        places.desiredAccuracy = fresh ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyHundredMeters
        let found: CLLocation? = await withCheckedContinuation { done in
            waiting.append(done); guard waiting.count == 1 else { return }
            places.requestLocation()
            Task { try? await Task.sleep(for: .seconds(18)); self.found(nil) }
        }
        // Better the last known place with its honest time than none at all.
        return found ?? (fresh ? places.location.flatMap { $0.horizontalAccuracy >= 0 && $0.timestamp.timeIntervalSinceNow > -1800 ? $0 : nil } : nil)
    }
    private func found(_ place: CLLocation?) { let all = waiting; waiting = []; if !all.isEmpty, place == nil { places.stopUpdatingLocation() }; all.forEach { $0.resume(returning: place) } }
}

extension WatchReach: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { Task { @MainActor in await self.tell() } }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations places: [CLLocation]) { let last = places.last { $0.horizontalAccuracy >= 0 }; Task { @MainActor in self.found(last) } }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { Task { @MainActor in self.found(nil) } }
}
