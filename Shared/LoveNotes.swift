import Foundation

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
    enum CodingKeys: String, CodingKey {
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
