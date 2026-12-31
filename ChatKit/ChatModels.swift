import Foundation

/// The messenger's own data, shared by the app and the "Teilen" extension.
struct ChatAttachment: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case image, video, live, audio, file, gif, sticker }
    var assetID: String
    var kind: Kind
    var videoID: String?
    var name: String?
    var mime: String?
    /// A tiny blurred picture that travels inside the message, so there is never an empty box.
    var preview: String?
    var width: Double?
    var height: Double?
    var size: Double?
    var duration: Double?
    var waveform: [Double]?
    enum CodingKeys: String, CodingKey {
        case kind, name, mime, preview, width, height, size, duration, waveform
        case assetID = "asset_id", videoID = "video_id"
    }
    var visual: Bool { [.image, .video, .live, .gif].contains(kind) }
    var ratio: Double { guard let width, let height, width > 0, height > 0 else { return 1 }; return min(2.2, max(0.5, width / height)) }
}

struct ChatPlace: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var name: String?
    var address: String?
}

struct ChatPayload: Codable, Hashable, Sendable {
    var text: String?
    var attachments: [ChatAttachment]?
    var place: ChatPlace?
    var effect: String?
    /// The colour of this one bubble (13.2): "#rrggbb", or two of them for a gradient.
    var color: String?
    var replyTo: String?
    /// The card of an event this message answers (13.0).
    var replyEvent: String?
    var forwarded: Bool?
    var editedAt: String?
    var notificationPriority: String?
    var referenceID: String?
    var autoplay: Bool?
    var urgency: Double?
    /// The words of a voice message, written by the server.
    var transcript: String?
    /// Written by versions before 12.0.
    var assetIDs: [String]?
    var mediaKind: String?
    enum CodingKeys: String, CodingKey {
        case text, attachments, place, effect, color, forwarded, autoplay, urgency, transcript
        case replyTo = "reply_to", replyEvent = "reply_event", editedAt = "edited_at", notificationPriority = "notification_priority", referenceID = "reference_id"
        case assetIDs = "asset_ids", mediaKind = "media_kind"
    }
    var items: [ChatAttachment] {
        if let attachments { return attachments }
        guard let assetIDs, let first = assetIDs.first else { return [] }
        let kind = ChatAttachment.Kind(rawValue: mediaKind ?? "image") ?? .image
        return [ChatAttachment(assetID: first, kind: kind, videoID: kind == .live && assetIDs.count > 1 ? assetIDs[1] : nil)]
    }
    var words: String { (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// One line that says what this message is, for quotes, search and older screens.
    var summary: String {
        if !words.isEmpty { return words }
        if let place { return "📍 " + (place.name?.isEmpty == false ? place.name! : "Standort") }
        let list = items
        guard let first = list.first else { return referenceID != nil ? "Gemeinsamer Plan" : "Nachricht" }
        switch first.kind {
        case .image: return list.count > 1 ? "📷 \(list.count) Fotos" : "📷 Foto"
        case .live: return "📷 Live Photo"
        case .video: return "🎬 Video"
        case .gif: return "GIF"
        case .sticker: return "Sticker"
        case .audio: return "🎙️ Sprachnachricht"
        case .file: return "📎 " + (first.name ?? "Datei")
        }
    }
}

struct ChatReaction: Codable, Hashable, Sendable {
    var userID: String
    var emoji: String
    /// A big one that played on the whole screen (13.2).
    var big: Bool? = nil
    enum CodingKeys: String, CodingKey { case emoji; case userID = "user_id", big = "super" }
}

struct ChatMessage: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let ownerID: String
    let createdAt: String
    var updatedAt: String
    var seq: Int
    var payload: ChatPayload
    var deleted: Bool
    var reactions: [ChatReaction]
    var pinnedAt: String?
    var readAt: String?
    var deliveredAt: String?
    var hasPoster: Bool
    /// Parsed once; lists sort and group by it all the time.
    let date: Date
    enum CodingKeys: String, CodingKey {
        case id, seq, payload, deleted, reactions
        case ownerID = "owner_id", createdAt = "created_at", updatedAt = "updated_at", pinnedAt = "pinned_at", readAt = "read_at", deliveredAt = "delivered_at", hasPoster = "has_poster"
    }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        ownerID = try box.decode(String.self, forKey: .ownerID)
        createdAt = try box.decode(String.self, forKey: .createdAt)
        updatedAt = try box.decodeIfPresent(String.self, forKey: .updatedAt) ?? createdAt
        seq = try box.decodeIfPresent(Int.self, forKey: .seq) ?? 0
        payload = try box.decodeIfPresent(ChatPayload.self, forKey: .payload) ?? ChatPayload()
        deleted = try box.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        reactions = try box.decodeIfPresent([ChatReaction].self, forKey: .reactions) ?? []
        pinnedAt = try box.decodeIfPresent(String.self, forKey: .pinnedAt)
        readAt = try box.decodeIfPresent(String.self, forKey: .readAt)
        deliveredAt = try box.decodeIfPresent(String.self, forKey: .deliveredAt)
        hasPoster = try box.decodeIfPresent(Bool.self, forKey: .hasPoster) ?? false
        date = ChatClock.date(createdAt) ?? .distantPast
    }
    init(id: String, ownerID: String, date: Date, payload: ChatPayload, reactions: [ChatReaction] = [], pinnedAt: String? = nil, readAt: String? = nil, deliveredAt: String? = nil, deleted: Bool = false) {
        self.id = id; self.ownerID = ownerID; self.date = date; self.payload = payload; self.reactions = reactions
        createdAt = ChatClock.text(date); updatedAt = createdAt; seq = 0; self.deleted = deleted
        self.pinnedAt = pinnedAt; self.readAt = readAt; self.deliveredAt = deliveredAt; hasPoster = false
    }
    static func < (a: ChatMessage, b: ChatMessage) -> Bool { a.createdAt == b.createdAt ? a.id < b.id : a.date == b.date ? a.createdAt < b.createdAt : a.date < b.date }
}

enum ChatClock {
    private static let fraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plain = Date.ISO8601FormatStyle()
    static func date(_ text: String) -> Date? { (try? fraction.parse(text)) ?? (try? plain.parse(text)) }
    static func text(_ date: Date) -> String { fraction.format(date) }
}
