import Foundation
#if canImport(UIKit) && !os(watchOS)
import UIKit

/// Battery and power of this iPhone, added to every small answer. Widgets and notifications can still tell it after the app was closed.
@MainActor enum PowerNote {
    static func body() -> Data {
        let device = UIDevice.current; device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        let state: String? = switch device.batteryState { case .charging: "charging"; case .full: "full"; case .unplugged: "unplugged"; default: nil }
        guard level >= 0, let state else { return Data("{}".utf8) }
        let value: [String: Any] = ["battery_level": Int((level * 100).rounded()), "battery_state": state, "low_power_mode": ProcessInfo.processInfo.isLowPowerModeEnabled]
        return (try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8)
    }
}
#endif

/// A drawing, a picture or a small sign that appears on the other iPhone's Home Screen.
struct LoveNote: Codable, Hashable, Identifiable, Sendable {
    let id: String, senderID: String, targetID: String, kind: String
    var signal: String?, caption: String?
    let createdAt: String
    var seenAt: String?
    let hasImage: Bool, senderName: String
    enum CodingKeys: String, CodingKey {
        case id, kind, signal, caption
        case senderID = "sender_id", targetID = "target_id", createdAt = "created_at", seenAt = "seen_at", hasImage = "has_image", senderName = "sender_name"
    }
}
/// What the widget may read by itself, without the app being open.
struct LoveWidgetFeed: Codable, Sendable {
    var partnerName: String
    var note: LoveNote?
    var batteryLevel: Int?, batteryState: String?, lowPowerMode: Bool?, network: String?, motion: String?, status: String?, focused: Bool?, updatedAt: String?
    var chat: WidgetChat? = nil
    /// From 13.20.0. Only a distance, never a position.
    var steps: Int? = nil, locationSharing: Bool? = nil, locationAt: String? = nil, distance: Int? = nil, distanceUntil: String? = nil
    enum CodingKeys: String, CodingKey {
        case steps, locationSharing = "location_sharing", locationAt = "location_at", distance = "distance_m", distanceUntil = "distance_until"
        case note, network, motion, status, focused, chat
        case partnerName = "partner_name", batteryLevel = "battery_level", batteryState = "battery_state", lowPowerMode = "low_power_mode", updatedAt = "updated_at"
    }
}

/// The last lines of the conversation, for the chat widget.
struct WidgetChat: Codable, Sendable {
    struct Line: Codable, Identifiable, Sendable {
        let id: String, mine: Bool, text: String, createdAt: String
        enum CodingKeys: String, CodingKey { case id, mine, text; case createdAt = "created_at" }
    }
    var messages: [Line], unread: Int
}

/// Storage and network shared by the app, the widgets and the notification extension.
enum LoveWidgetLink {
    static let group = "group.de.rj.love"
    static let chatKind = "RJLoveChatWidget"
    static let addressKey = "rjlove.widget-address", tokenKey = "rjlove.widget-push-token", sentKey = "rjlove.widget-signal-sent"
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
    static var defaults: UserDefaults? { folder == nil ? nil : UserDefaults(suiteName: group) }
    static var address: URL? { defaults?.string(forKey: addressKey).flatMap(URL.init(string:)) }
    private static var feedFile: URL? { folder?.appendingPathComponent("love-feed.json") }
    static func imageFile(_ id: String) -> URL? { folder?.appendingPathComponent("love-note-" + id.lowercased() + ".img") }

    static func load() -> LoveWidgetFeed? { feedFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(LoveWidgetFeed.self, from: $0) } }
    static func save(_ feed: LoveWidgetFeed) {
        guard let feedFile, let data = try? JSONEncoder().encode(feed) else { return }
        try? data.write(to: feedFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func storeImage(_ data: Data, id: String) {
        guard let folder, let file = imageFile(id) else { return }
        // Only the newest picture is needed on the Home Screen.
        for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent.hasPrefix("love-note-") && old != file { try? FileManager.default.removeItem(at: old) }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func image(for note: LoveNote?) -> Data? { note.flatMap { $0.hasImage ? imageFile($0.id) : nil }.flatMap { try? Data(contentsOf: $0) } }

    private static let session: URLSession = {
        let value = URLSessionConfiguration.ephemeral; value.timeoutIntervalForRequest = 8; value.timeoutIntervalForResource = 14; value.waitsForConnectivity = false
        return URLSession(configuration: value)
    }()
    /// Reads the newest state from your own server. Without a connection the last known one stays.
    static func refresh() async -> LoveWidgetFeed? {
        guard let address, let (data, response) = try? await session.data(from: address.appendingPathComponent("feed")), (response as? HTTPURLResponse)?.statusCode == 200,
              let feed = try? JSONDecoder().decode(LoveWidgetFeed.self, from: data) else { return load() }
        if let note = feed.note, note.hasImage, image(for: note) == nil,
           let (bytes, answer) = try? await session.data(from: address.appendingPathComponent("image").appendingPathComponent(note.id)), (answer as? HTTPURLResponse)?.statusCode == 200 { storeImage(bytes, id: note.id) }
        save(feed); return feed
    }
    /// What another widget has just read is new enough for this one too.
    static func recent() async -> LoveWidgetFeed? {
        if let feedFile, let date = (try? FileManager.default.attributesOfItem(atPath: feedFile.path))?[.modificationDate] as? Date, abs(date.timeIntervalSinceNow) < 12, let feed = load() { return feed }
        return await refresh()
    }
    static let askedKey = "rjlove.widget-asked"
    /// When the button was pressed last, as long as it still means something.
    static func asked(at now: Date) -> Date? { (defaults?.object(forKey: askedKey) as? Date).flatMap { now >= $0.addingTimeInterval(-2) && now.timeIntervalSince($0) < 600 ? $0 : nil } }
    /// The button on the widget: asks the other iPhone and waits a little for its answer.
    static func askPartner() async {
        guard let address else { return }
        let known = await refresh()?.updatedAt
        defaults?.set(Date.now, forKey: askedKey)
        guard await post("refresh", [:]), var parts = URLComponents(url: address.appendingPathComponent("feed"), resolvingAgainstBaseURL: false) else { return }
        parts.percentEncodedQuery = "after=" + (known ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        guard let url = parts.url else { return }
        var call = URLRequest(url: url, timeoutInterval: 16); call.cachePolicy = .reloadIgnoringLocalCacheData
        let plan = URLSessionConfiguration.ephemeral; plan.timeoutIntervalForResource = 18
        let patient = URLSession(configuration: plan); defer { patient.finishTasksAndInvalidate() }
        guard let (data, answer) = try? await patient.data(for: call), (answer as? HTTPURLResponse)?.statusCode == 200, let feed = try? JSONDecoder().decode(LoveWidgetFeed.self, from: data) else { return }
        save(feed)
    }
    #if canImport(UIKit) && !os(watchOS)
    /// This iPhone's own battery, from the widget. Ten minutes apart at least.
    static func tell() async {
        guard let address, let defaults, abs((defaults.object(forKey: "rjlove.widget-told") as? Date)?.timeIntervalSinceNow ?? 9999) > 600 else { return }
        defaults.set(Date.now, forKey: "rjlove.widget-told")
        var call = URLRequest(url: address.appendingPathComponent("alive")); call.httpMethod = "POST"; call.httpBody = await PowerNote.body()
        call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try? await session.data(for: call)
    }
    #endif
    @discardableResult static func post(_ path: String, _ body: [String: String]) async -> Bool {
        guard let address else { return false }
        var request = URLRequest(url: address.appendingPathComponent(path)); request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.httpBody = try? JSONEncoder().encode(body)
        guard let (_, response) = try? await session.data(for: request), let code = (response as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(code)
    }
    static func registerPush(_ token: String) async -> Bool {
        let done = await post("token", ["token": token, "environment": "production"])
        if done { defaults?.set(token + "|" + (address?.absoluteString ?? ""), forKey: "rjlove.widget-push-registered") }
        return done
    }
    static var pushRegistered: Bool { defaults?.string(forKey: "rjlove.widget-push-registered") == (defaults?.string(forKey: tokenKey) ?? "-") + "|" + (address?.absoluteString ?? "") }
    static func sendSignal(_ signal: String) async -> Bool {
        let done = await post("signal", ["signal": signal, "id": UUID().uuidString])
        if done { defaults?.set([signal, String(Date.now.timeIntervalSince1970)], forKey: sentKey) }
        return done
    }
    /// The sign just sent from the Home Screen, shown there for a minute.
    static func justSent(at now: Date) -> String? {
        guard let value = defaults?.stringArray(forKey: sentKey), value.count == 2, let time = Double(value[1]), now.timeIntervalSince1970 - time < 60, now.timeIntervalSince1970 >= time - 2 else { return nil }
        return value[0]
    }
    static func clear() {
        defaults?.removeObject(forKey: addressKey)
        if let feedFile { try? FileManager.default.removeItem(at: feedFile) }
        for file in folder.flatMap({ try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }) ?? [] where file.lastPathComponent.hasPrefix("love-note-") { try? FileManager.default.removeItem(at: file) }
    }
    static let signals = ["❤️", "😘", "🤗", "🥰", "🥺", "🌙"]
}
