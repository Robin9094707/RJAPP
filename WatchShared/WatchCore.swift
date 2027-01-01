import Foundation
import SwiftUI
import WidgetKit

/// The few colours of the app, for the always dark watch.
enum LovePalette {
    static let cyan = Color(red: 0.22, green: 0.66, blue: 0.71), blue = Color(red: 0.36, green: 0.57, blue: 0.96), pink = Color(red: 0.96, green: 0.30, blue: 0.50)
    static let coral = Color(red: 0.93, green: 0.40, blue: 0.27), violet = Color(red: 0.58, green: 0.46, blue: 0.93), blush = Color(red: 1, green: 0.50, blue: 0.44), mint = Color(red: 0.30, green: 0.80, blue: 0.55)
    static let heart = LinearGradient(colors: [blush, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let wind = LinearGradient(colors: [Color(red: 0.72, green: 0.55, blue: 1), Color(red: 0.45, green: 0.33, blue: 0.86)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// What the watch face shows. Written by the watch app and by the widgets themselves, in the shared folder of the watch.
struct WatchGlance: Codable, Equatable {
    var signedIn = false
    var partnerID: String?
    var meID: String?
    var name = "Schatzi"
    var avatar: String?
    var battery: Int?
    var charging = false
    var words: String?
    var offline = false
    var quietUntil: Date?
    var unread = 0
    var lastMessage: String?
    var lastMine = false
    var lastDate: Date?
    var hearts = 0
    var theirHearts = 0
    /// The day the hearts were counted on.
    var heartDay: String?
    var countdowns: [LoveCountdown] = []
    var meters: Int?
    var metersUntil: Date?
    var updated: Date?

    var distance: String? {
        guard let meters, let metersUntil, metersUntil > .now else { return nil }
        return meters < 100 ? "Ganz nah" : meters < 1000 ? "\(meters / 10 * 10) m" : (Double(meters) / 1000).formatted(.number.precision(.fractionLength(meters < 10000 ? 1 : 0)).locale(Locale(identifier: "de_DE"))) + " km"
    }
    /// Hearts start again at midnight, also while nobody opened the app.
    func today(_ value: Int, at date: Date = .now) -> Int { heartDay == WidgetSharedStore.localDayStamp(date: date) ? value : 0 }
    func countdown(at date: Date = .now) -> (title: String, days: Int)? {
        countdowns.compactMap { item in item.days(at: date).flatMap { $0 >= 0 ? (item.title, $0) : nil } }.min { $0.1 < $1.1 }
    }

    private static let key = "rjlove.watch.glance"
    static var defaults: UserDefaults { UserDefaults(suiteName: ChatAccess.group) ?? .standard }
    static func load() -> WatchGlance { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(WatchGlance.self, from: $0) } ?? WatchGlance() }
    /// Returns whether something that can be seen changed.
    @discardableResult func save() -> Bool {
        var old = Self.load(), new = self; old.updated = nil; new.updated = nil
        if let data = try? JSONEncoder().encode(self) { Self.defaults.set(data, forKey: Self.key) }
        return old != new
    }
    static var folder: URL { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ChatAccess.group) ?? FileManager.default.temporaryDirectory }
    static var face: URL { folder.appendingPathComponent("face.jpg") }

    mutating func take(presence: PresencePayload?) {
        guard let presence else { return }
        battery = presence.batteryLevel; charging = ["charging", "full"].contains(presence.batteryState ?? ""); words = presence.ownWords
        offline = presence.offline != nil; quietUntil = presence.rest?.until
    }
    mutating func take(last: ChatMessage?, me: String?) {
        guard let last else { return }
        lastMine = last.ownerID == me; lastDate = last.date; lastMessage = last.deleted ? "Nachricht gelöscht" : last.payload.summary
    }
}

/// Talks to the server directly from the wrist, with the sign-in the iPhone handed over.
/// How the last request travelled. Told to the server so the other one sees "LTE" or "WLAN".
final class WatchNet: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = WatchNet()
    private let lock = NSLock()
    private var cellular: Bool?, beside = false
    /// The iPhone is close by, so the watch usually borrows its connection.
    var near: Bool { get { lock.withLock { beside } } set { lock.withLock { beside = newValue } } }
    var kind: String? { lock.withLock { cellular.map { $0 ? "cellular" : beside ? "phone" : "wifi" } } }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        guard let last = metrics.transactionMetrics.last(where: { $0.resourceFetchType == .networkLoad }) else { return }
        lock.withLock { cellular = last.isCellular }
    }
}

struct WatchAPI: Sendable {
    let account: ChatAccess.Account
    init?(_ account: ChatAccess.Account? = ChatAccess.load()) { guard let account else { return nil }; self.account = account }
    private static let session: URLSession = {
        let setup = URLSessionConfiguration.default
        setup.timeoutIntervalForRequest = 45; setup.timeoutIntervalForResource = 300; setup.requestCachePolicy = .reloadIgnoringLocalCacheData; setup.urlCache = nil
        return URLSession(configuration: setup)
    }()
    private struct Failure: Decodable { let message: String? }

    func data(_ method: String, _ path: String, query: [String: String] = [:], body: Data? = nil) async throws -> Data {
        guard var parts = URLComponents(string: account.base) else { throw ChatSendError.signedOut }
        parts.path = (parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path) + path
        if !query.isEmpty { parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }; parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") }
        guard let url = parts.url else { throw ChatSendError.signedOut }
        var call = URLRequest(url: url); call.httpMethod = method; call.httpBody = body
        call.setValue(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "13.16.0", forHTTPHeaderField: "X-RJ-App-Version")
        call.setValue("5", forHTTPHeaderField: "X-RJ-Protocol"); call.setValue("watch", forHTTPHeaderField: "X-RJ-Device")
        if let kind = WatchNet.shared.kind { call.setValue(kind, forHTTPHeaderField: "X-RJ-Network") }
        call.setValue("Bearer " + account.token, forHTTPHeaderField: "Authorization")
        if body != nil { call.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type") }
        do {
            let (data, answer) = try await Self.session.data(for: call, delegate: WatchNet.shared)
            guard let code = (answer as? HTTPURLResponse)?.statusCode else { throw ChatSendError.offline("") }
            guard (200..<300).contains(code) else { throw ChatSendError.refused(code, (try? JSONDecoder().decode(Failure.self, from: data))?.message ?? "Serverfehler (HTTP \(code)).") }
            return data
        } catch let error as ChatSendError { throw error }
        catch { if Task.isCancelled { throw CancellationError() }; throw ChatSendError.offline(error.localizedDescription) }
    }
    private func read<T: Decodable>(_ data: Data, _ type: T.Type) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw ChatSendError.refused(500, "Der Server hat eine ungültige Antwort gesendet.") }
    }
    func get<T: Decodable>(_ path: String, _ query: [String: String] = [:], as type: T.Type) async throws -> T { try read(await data("GET", path, query: query), type) }
    func post<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type) async throws -> T { try read(await data("POST", path, body: JSONSerialization.data(withJSONObject: body)), type) }
    func post(_ path: String, _ body: [String: Any]) async throws { _ = try await data("POST", path, body: JSONSerialization.data(withJSONObject: body)) }

    /// A short look for the watch face: the last message, what is unread and how the other one is.
    func glance() async throws -> WatchGlance {
        struct People: Decodable { let me: UserProfile; let partners: [PartnerSnapshot] }
        struct Live: Decodable { var people: People?; var presence: PresencePayload? }
        struct Page: Decodable { let messages: [ChatMessage]; var unread: Int?; var live: Live? }
        let page = try await get("/v1/chat", ["limit": "1", "live": "all"], as: Page.self)
        var value = WatchGlance.load()
        value.signedIn = true; value.meID = account.userID; value.unread = page.unread ?? value.unread; value.updated = .now
        if let partner = page.live?.people?.partners.first { value.partnerID = partner.id; value.name = partner.displayName; value.avatar = partner.avatar }
        value.take(presence: page.live?.presence); value.take(last: page.messages.last, me: account.userID)
        return value
    }
}

/// Hearts wait here until the server has them, so none is lost without a connection.
enum WatchHearts {
    private static let key = "rjlove.watch.hearts"
    private struct Heart: Codable { let id: String; let at: String }
    private static var queue: [Heart] {
        get { WatchGlance.defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Heart].self, from: $0) } ?? [] }
        set { WatchGlance.defaults.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
    static var waiting: Int { queue.count }
    static func add() {
        queue.append(Heart(id: UUID().uuidString.lowercased(), at: ChatClock.text(.now)))
        var glance = WatchGlance.load(); let day = WidgetSharedStore.localDayStamp()
        if glance.heartDay != day { glance.heartDay = day; glance.hearts = 0; glance.theirHearts = 0 }
        glance.hearts += 1; glance.save()
    }
    static func clear() { queue = [] }
    /// The identifier makes sending twice harmless.
    @discardableResult static func send() async -> Bool {
        guard let api = WatchAPI() else { return false }
        for heart in queue {
            do { try await api.post("/v1/thoughts", ["id": heart.id, "occurred_at": heart.at]) }
            catch ChatSendError.refused(let code, _) where [400, 409].contains(code) {}
            catch { return false }
            queue.removeAll { $0.id == heart.id }
        }
        return true
    }
}
