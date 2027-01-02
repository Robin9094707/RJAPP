import CoreLocation
import Foundation
import Network
import Observation
import Security
import UIKit

/// After a restart iOS may start RJ Love before the iPhone was unlocked for the first time. Settings and sign-in are still
/// sealed then and look empty. Such a start does as little as possible and ends by itself, so that the next one is a real one.
@MainActor enum SealedLaunch {
    private(set) static var active = false
    private static var watcher: NSObjectProtocol?
    private static var mark: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("unsealed.mark") }

    static func check() -> Bool {
        let there = FileManager.default.fileExists(atPath: mark.path)
        active = there ? (try? Data(contentsOf: mark)) == nil : keychainSealed
        if !there, !active {
            try? FileManager.default.createDirectory(at: mark.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data("ok".utf8).write(to: mark, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        if active {
            watcher = NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { _ in Task { @MainActor in await opened() } }
        }
        return active
    }
    private static var keychainSealed: Bool {
        do { _ = try KeychainStore.read(AppState.tokenKey); return false }
        catch KeychainError.status(let status) { return status == errSecInteractionNotAllowed }
        catch { return false }
    }
    /// Unlocked. In the background the app ends here; a push, a movement or a tap starts it again with everything in place.
    private static func opened() async {
        guard active, (try? Data(contentsOf: mark)) != nil || !keychainSealed else { return }
        guard UIApplication.shared.applicationState == .background, CallCenter.shared.phase == .idle else { return }
        BackgroundRefreshCoordinator.shared.schedule()
        LocationService.shared.armForRestart()
        if let api = APIClient.saved(), let call = try? api.request(path: "/v1/presence/history", method: "POST", body: Data(#"{"wake":true}"#.utf8)) { _ = try? await api.execute(call, as: EmptyResponse.self) }
        guard UIApplication.shared.applicationState == .background, CallCenter.shared.phase == .idle else { return }
        exit(0)
    }
    /// The person was faster and already looks at the app. True once: everything has to be read again.
    static func recover() -> Bool {
        guard active else { return false }
        active = false; if let watcher { NotificationCenter.default.removeObserver(watcher) }; watcher = nil
        LocationService.shared.readAgain(); return true
    }
}

/// Every change of the battery with its time, until the server knows it. Survives a restart.
@MainActor final class BatteryLog {
    static let shared = BatteryLog()
    struct Sample: Codable, Equatable { let at: Date, level: Int, state: Int }
    private(set) var samples: [Sample] = []
    private var saved = Date.distantPast
    private let file: URL
    static let limit = 2000

    init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("battery-log.json")
        samples = (try? Data(contentsOf: self.file)).flatMap { try? JSONDecoder().decode([Sample].self, from: $0) } ?? []
    }
    func add(level: Int?, state: String) {
        guard let level, (0...100).contains(level), let number = ["unplugged": 0, "charging": 1, "full": 2][state] else { return }
        if let last = samples.last, last.level == level, last.state == number, Date.now.timeIntervalSince(last.at) < 1800 { return }
        samples.append(Sample(at: .now, level: level, state: number))
        if samples.count > Self.limit { samples.removeFirst(samples.count - Self.limit) }
        if Date.now.timeIntervalSince(saved) > 60 { save() }
    }
    /// The live report just told the current level. Alone and fresh, it needs no second way.
    func told() {
        guard let first = samples.first, !Pulse.supported || Date.now.timeIntervalSince(first.at) < 120 else { return }
        samples = []; save()
    }
    func batch() -> [Sample] { Array(samples.prefix(400)) }
    func sent(_ batch: [Sample]) { guard !batch.isEmpty, samples.starts(with: batch) else { return }; samples.removeFirst(batch.count); save() }
    func clear() { samples = []; save() }
    func save() {
        saved = .now
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(samples) { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
}

/// Keeps reporting while iOS lets the app live, and hands in piece by piece what was gathered without a connection.
@MainActor final class Pulse {
    static let shared = Pulse()
    private static let supportKey = "rjlove.pulse-server"
    /// Remembered, because in the background there is often no full sync before the first report.
    static var supported: Bool {
        get { UserDefaults.standard.bool(forKey: supportKey) }
        set { if newValue != supported { UserDefaults.standard.set(newValue, forKey: supportKey) } }
    }
    private(set) var lastReport = Date.distantPast
    private var loop: Task<Void, Never>?
    private var handing = false

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(300)); await self?.beat() }
        }
    }
    /// Only when nothing else has reported for a while.
    private func beat() async {
        guard UIApplication.shared.applicationState != .active, ConnectionState.shared.path, Date.now.timeIntervalSince(lastReport) > 900 else { return }
        let location = LocationService.shared
        if location.sharingEnabled, location.lastLocation.map({ Date.now.timeIntervalSince($0.timestamp) > 3600 }) ?? true { location.answerRequest(until: nil) }
        await PresenceReporter.send()
    }
    func reported() { lastReport = .now; ConnectionState.shared.good(); BatteryLog.shared.told() }

    /// What waits here, in the order it happened. A piece only leaves this iPhone once the server has confirmed it;
    /// if the answer gets lost, the same piece comes again and the server recognizes it by its times.
    func handIn(_ given: APIClient? = nil, always: Bool = false) async {
        guard Self.supported, !handing, let api = given ?? APIClient.saved() else { return }
        handing = true; defer { handing = false }
        struct Answer: Decodable { let points: Int, battery: Int }
        for _ in 0..<40 {
            let way = TrackLog.shared.points.count > 400 || always ? TrackLog.shared.batch() : [], battery = BatteryLog.shared.batch()
            guard !way.isEmpty || !battery.isEmpty else { return }
            var body: [String: Any] = ["battery": battery.map { [$0.at.rjISO8601, $0.level, $0.state] as [Any] }]
            if !way.isEmpty { body["points"] = TrackLog.json(way) }
            do {
                let data = try JSONSerialization.data(withJSONObject: body)
                _ = try await api.execute(try api.request(path: "/v1/presence/history", method: "POST", body: data), as: Answer.self)
                TrackLog.shared.sent(way); BatteryLog.shared.sent(battery); ConnectionState.shared.good()
            } catch {
                DebugLogger.shared.log("Nachreichen: " + error.localizedDescription, category: "Server"); return
            }
        }
    }
    /// The connection is back.
    func connected() {
        Task { await handIn(); PresenceReporter.app?.queuePresenceUpload(force: true) }
    }
}

/// Whether this iPhone reaches the server, and if not, whose fault it is.
@MainActor @Observable final class ConnectionState {
    static let shared = ConnectionState()
    struct Server: Decodable, Equatable {
        let startedAt: String?, stoppedAt: String?, clean: Bool?
        enum CodingKeys: String, CodingKey { case clean, startedAt = "started_at", stoppedAt = "stopped_at" }
    }
    enum Trouble: Equatable { case offline, stopped, silent }
    private(set) var trouble: Trouble?
    private(set) var since: Date?
    /// For a moment after everything works again.
    private(set) var back = false
    private(set) var server: Server?
    private(set) var path = true
    @ObservationIgnored private var failing = false
    @ObservationIgnored private var noInternet = false
    @ObservationIgnored private var stoppedAt: Date?
    @ObservationIgnored private var heardStop: Date?
    @ObservationIgnored private var probed = Date.distantPast
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var calm: Task<Void, Never>?
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var kept = Date.distantPast
    @ObservationIgnored private(set) var lastGood = UserDefaults.standard.object(forKey: "rjlove.last-contact") as? Date

    func start() {
        guard !watching else { return }
        watching = true
        monitor.pathUpdateHandler = { path in let there = path.status == .satisfied; Task { @MainActor in ConnectionState.shared.changed(there) } }
        monitor.start(queue: DispatchQueue(label: "de.rj.love.connection"))
    }
    private func changed(_ there: Bool) {
        let returned = there && !path
        path = there; if there { noInternet = false }
        if returned { Pulse.shared.connected() }
        // Between two networks there is often nothing for a second.
        pause?.cancel()
        pause = Task { if !there { try? await Task.sleep(for: .seconds(1.5)) }; if !Task.isCancelled { look() } }
    }
    /// While it goes down the server still answers a few questions. Only the chat line knows for certain that it stays.
    func good(certain: Bool = false) {
        if !certain, let heardStop, Date.now.timeIntervalSince(heardStop) < 12 { return }
        heardStop = nil; lastGood = .now; noInternet = false
        if Date.now.timeIntervalSince(kept) > 60 { kept = .now; UserDefaults.standard.set(Date.now, forKey: "rjlove.last-contact") }
        guard failing || stoppedAt != nil || trouble != nil else { return }
        let waited = trouble == .stopped || trouble == .silent
        failing = false; stoppedAt = nil; look()
        if waited { Pulse.shared.connected() }
    }
    func failed(_ error: Error? = nil) {
        // An answer that says no is still an answer.
        if case .server(let status, _)? = error as? APIClientError, status <= 500 { return }
        failing = true
        if path, stoppedAt == nil { probe() }
        // Coming back from the background, the first try often meets a connection that iOS has closed meanwhile.
        pause?.cancel()
        pause = Task { if trouble == nil, stoppedAt == nil { try? await Task.sleep(for: .seconds(3)) }; if !Task.isCancelled { look() } }
    }
    func stopping(_ date: Date?) {
        guard let date, lastGood.map({ date > $0.addingTimeInterval(-60) }) ?? true else { return }
        stoppedAt = date; heardStop = .now; look()
    }
    func adopt(_ value: Server) { if server != value { server = value } }

    /// Wi-Fi without internet looks like a silent server. A tiny page from Apple tells the difference.
    private func probe() {
        guard Date.now.timeIntervalSince(probed) > 45, let url = URL(string: "https://www.apple.com/library/test/success.html") else { return }
        probed = .now
        Task {
            let plan = URLSessionConfiguration.ephemeral; plan.timeoutIntervalForRequest = 6
            let session = URLSession(configuration: plan); defer { session.invalidateAndCancel() }
            let answer = try? await session.data(from: url).1 as? HTTPURLResponse
            guard failing else { return }
            noInternet = answer == nil; look()
        }
    }
    private func look() {
        #if DEBUG
        if pretending { return }
        #endif
        let next: Trouble? = !path || failing && noInternet ? .offline : stoppedAt != nil ? .stopped : failing ? .silent : nil
        guard next != trouble else { return }
        let before = trouble
        since = next == nil ? nil : next == .stopped ? stoppedAt : before == nil || since == nil ? lastGood ?? .now : since
        trouble = next
        calm?.cancel(); back = next == nil && before != nil
        if back { calm = Task { try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled { back = false } } }
    }
    #if DEBUG
    @ObservationIgnored private var pretending = false
    func pretend(_ value: Trouble, minutes: Double = 47) { pretending = true; trouble = value; since = .now.addingTimeInterval(-minutes * 60); server = .init(startedAt: Date.now.addingTimeInterval(-90_000).rjISO8601, stoppedAt: Date.now.addingTimeInterval(-90_240).rjISO8601, clean: true) }
    #endif
}
