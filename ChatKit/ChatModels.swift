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
    /// A sound file with a name of its own instead of a spoken message. The server decides the same way (`song`).
    var isSong: Bool {
        let title = (name ?? "").lowercased()
        guard waveform?.isEmpty != false, !title.hasPrefix("sprachnachricht") else { return false }
        if kind == .audio { return !title.isEmpty }
        return kind == .file && ((mime ?? "").hasPrefix("audio/") || Self.songEndings.contains((title as NSString).pathExtension))
    }
    private static let songEndings: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "aifc", "caf", "m4b", "mp4a", "alac", "ac3", "amr", "mp2", "au"]
    var songName: String { let plain = ((name ?? "") as NSString).deletingPathExtension; return plain.isEmpty ? "Lied" : plain }
    var visual: Bool { [.image, .video, .live, .gif].contains(kind) }
    var ratio: Double { guard let width, let height, width > 0, height > 0 else { return 1 }; return min(2.2, max(0.5, width / height)) }
}

struct ChatPlace: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double
    var name: String?
    var address: String?
}

/// A photo or short video only the other one may see (13.10). The message never says where it lies.
struct ChatGuarded: Codable, Hashable, Sendable {
    /// "once" or "always".
    var mode: String
    /// "image" or "video".
    var kind: String
    var duration: Double? = nil
    /// Only on the way to the server.
    var assetID: String? = nil
    var once: Bool { mode == "once" }
    var title: String { (kind == "video" ? "🔒 Geschütztes Video" : "🔒 Geschütztes Foto") + (once ? " · einmal ansehen" : "") }
    enum CodingKeys: String, CodingKey { case mode, kind, duration; case assetID = "asset_id" }
}
struct ChatGuardState: Codable, Hashable, Sendable { var openedAt: String?; var goneAt: String?; var captures: Int?; enum CodingKeys: String, CodingKey { case captures; case openedAt = "opened_at", goneAt = "gone_at" } }

/// An effect somebody made up: what flies, how, in which colours, and what is painted on the screen.
struct CustomEffect: Codable, Hashable, Sendable {
    /// One stroke. The picture is 1000 wide and 1000 high, points are x, y, x, y and so on.
    struct Line: Codable, Hashable, Sendable { var color: String; var width: Int; var points: [Int] }
    var name = "Eigener Effekt"
    /// Emoji, short words, or "#heart" and others for shapes in the chosen colours.
    var signs: [String] = ["#heart"]
    var colors = ["#ff5a8a", "#9a7bff"]
    var motion = "rain"
    var light = "glow"
    var backdrop = "none"
    var amount = 0.5, size = 0.5, speed = 0.5, seconds = 4.0
    var lines: [Line]?
    init() {}
    enum CodingKeys: String, CodingKey { case name, signs, colors, motion, light, backdrop, amount, size, speed, seconds, lines }
    /// A look from a newer app must never cost the message itself.
    init(from decoder: Decoder) throws {
        self.init()
        guard let box = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func read<T: Decodable>(_ key: CodingKeys, _ usual: T) -> T { (try? box.decodeIfPresent(T.self, forKey: key)) ?? usual }
        name = read(.name, name); signs = read(.signs, signs); colors = read(.colors, colors); motion = read(.motion, motion); light = read(.light, light); backdrop = read(.backdrop, backdrop)
        amount = read(.amount, amount); size = read(.size, size); speed = read(.speed, speed); seconds = min(7, max(2, read(.seconds, seconds))); lines = try? box.decodeIfPresent([Line].self, forKey: .lines)
    }
}

struct ChatPayload: Codable, Hashable, Sendable {
    /// Then the text only stands there for older apps.
    var guarded: ChatGuarded?
    var text: String?
    /// How parts of the text look (13.16). Older apps show the plain words.
    var formats: [TextSpan]?
    var attachments: [ChatAttachment]?
    var place: ChatPlace?
    var effect: String?
    /// The whole look of an effect somebody made up (13.14), when `effect` is "custom".
    var customEffect: CustomEffect?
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
    /// "openai" or "device" (13.3).
    var transcriptSource: String?
    /// Arrives without sound, vibration or a lit display (13.3).
    var silent: Bool?
    /// "watch" when it was sent from the Apple Watch (13.4.1). The server writes it.
    var sentFrom: String?
    var fromWatch: Bool { sentFrom == "watch" }
    /// "reply" when it was answered right in the notification (13.6). The server writes it as well.
    var sentVia: String?
    var quickReply: Bool { sentVia == "reply" }
    /// Spoken to Siri (13.7).
    var bySiri: Bool { sentVia == "siri" }
    /// Something stands below the message about how it was sent.
    var hasOrigin: Bool { fromWatch || quickReply || bySiri }
    /// Media somebody cleared from the server (13.3).
    var removed: [Removed]?
    struct Removed: Codable, Hashable, Sendable { var assetID: String; var kind: ChatAttachment.Kind?; var name: String?; var at: String?; var by: String?; enum CodingKeys: String, CodingKey { case kind, name, at, by; case assetID = "asset_id" } }
    /// Written by versions before 12.0.
    var assetIDs: [String]?
    var mediaKind: String?
    enum CodingKeys: String, CodingKey {
        case guarded, text, formats, attachments, place, effect, color, forwarded, autoplay, urgency, transcript, silent, removed
        case customEffect = "custom_effect", sentFrom = "sent_from", sentVia = "sent_via", transcriptSource = "transcript_source", replyTo = "reply_to", replyEvent = "reply_event", editedAt = "edited_at", notificationPriority = "notification_priority", referenceID = "reference_id"
        case assetIDs = "asset_ids", mediaKind = "media_kind"
    }
    var items: [ChatAttachment] {
        if let attachments { return attachments }
        guard let assetIDs, let first = assetIDs.first else { return [] }
        let kind = ChatAttachment.Kind(rawValue: mediaKind ?? "image") ?? .image
        return [ChatAttachment(assetID: first, kind: kind, videoID: kind == .live && assetIDs.count > 1 ? assetIDs[1] : nil)]
    }
    var words: String {
        if guarded != nil { return "" }
        // Apps from before 13.3 read this line where a medium was; here a note of its own stands there.
        if removed?.isEmpty == false, text?.hasPrefix("🗑️ ") == true, items.isEmpty { return "" }
        return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// The words without what is hidden, for every place where nobody asked to see it.
    var shownWords: String { ChatSpans.covered(words, formats) }
    /// One line that says what this message is, for quotes, search and older screens.
    var summary: String {
        if let guarded { return guarded.title }
        if !words.isEmpty { return shownWords }
        if let place { return "📍 " + (place.name?.isEmpty == false ? place.name! : "Standort") }
        let list = items
        if list.isEmpty, let removed, !removed.isEmpty { return Self.gone(removed) }
        guard let first = list.first else { return referenceID != nil ? "Gemeinsamer Plan" : "Nachricht" }
        if first.isSong { return list.count > 1 ? "🎵 \(list.count) Lieder" : "🎵 " + first.songName }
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

extension ChatPayload {
    /// "Foto nicht mehr auf dem Server": what stays where a medium was.
    static func gone(_ list: [Removed]) -> String {
        func words(_ kinds: [ChatAttachment.Kind], _ one: String, _ many: String) -> String? { let count = list.filter { kinds.contains($0.kind ?? .image) }.count; return count == 0 ? nil : count == 1 ? one : "\(count) \(many)" }
        let parts = [words([.image, .live, .gif, .sticker], "Foto", "Fotos"), words([.video], "Video", "Videos"), words([.audio], "Sprachnachricht", "Sprachnachrichten"), words([.file], "Datei", "Dateien")].compactMap { $0 }
        return parts.joined(separator: ", ") + " nicht mehr auf dem Server"
    }
}

/// When something goes out by itself: a clock time in its own time zone, once or again and again (13.3).
struct ChatPlanTime: Codable, Hashable, Sendable {
    enum Rhythm: String, Codable, Sendable, CaseIterable { case none, daily, weekdays, weekly, monthly, yearly }
    var startLocal: String
    var timezone: String
    var rhythm = Rhythm.none
    /// 0 is Monday.
    var days: [Int] = []
    var until: String?
    var body: [String: Any] { ["start_local": startLocal, "timezone": timezone, "repeat": rhythm.rawValue, "days": days, "until": until ?? NSNull()] }
    static func format(_ zone: String, _ pattern: String = "yyyy-MM-dd'T'HH:mm") -> DateFormatter { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = TimeZone(identifier: zone) ?? .current; f.dateFormat = pattern; return f }
    var date: Date? { Self.format(timezone).date(from: startLocal) }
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
    /// Where it arrived: "phone", "watch" or both, with the time. From server 13.5.0 on.
    var deliveredOn: [String: String]?
    /// How far the other one listened to each recording. From server 13.6.0 on.
    var heard: [String: Heard]?
    struct Heard: Codable, Hashable, Sendable {
        var share: Double; var at: String?
        var whole: Bool { share >= 1 }
        var words: String { whole ? "Ganz angehört" : "Teilweise angehört" }
    }
    var hasPoster: Bool
    /// Whether a protected picture was opened, is gone, or somebody tried to capture it (13.10).
    var guardState: ChatGuardState?
    /// Parsed once; lists sort and group by it all the time.
    let date: Date
    enum CodingKeys: String, CodingKey {
        case id, seq, payload, deleted, reactions, heard
        case guardState = "guard"
        case ownerID = "owner_id", createdAt = "created_at", updatedAt = "updated_at", pinnedAt = "pinned_at", readAt = "read_at", deliveredAt = "delivered_at", deliveredOn = "delivered_on", hasPoster = "has_poster"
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
        deliveredOn = try? box.decodeIfPresent([String: String].self, forKey: .deliveredOn)
        heard = try? box.decodeIfPresent([String: Heard].self, forKey: .heard)
        hasPoster = try box.decodeIfPresent(Bool.self, forKey: .hasPoster) ?? false
        guardState = try? box.decodeIfPresent(ChatGuardState.self, forKey: .guardState)
        date = ChatClock.date(createdAt) ?? .distantPast
    }
    init(id: String, ownerID: String, date: Date, payload: ChatPayload, reactions: [ChatReaction] = [], pinnedAt: String? = nil, readAt: String? = nil, deliveredAt: String? = nil, deleted: Bool = false) {
        self.id = id; self.ownerID = ownerID; self.date = date; self.payload = payload; self.reactions = reactions
        createdAt = ChatClock.text(date); updatedAt = createdAt; seq = 0; self.deleted = deleted
        self.pinnedAt = pinnedAt; self.readAt = readAt; self.deliveredAt = deliveredAt; hasPoster = false
    }
    /// Symbols of the devices it reached, the iPhone first.
    var reached: [String] { [("phone", "iphone"), ("watch", "applewatch")].filter { deliveredOn?[$0.0] != nil }.map(\.1) }
    static func < (a: ChatMessage, b: ChatMessage) -> Bool { a.createdAt == b.createdAt ? a.id < b.id : a.date == b.date ? a.createdAt < b.createdAt : a.date < b.date }
}

enum ChatClock {
    private static let fraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plain = Date.ISO8601FormatStyle()
    static func date(_ text: String) -> Date? { (try? fraction.parse(text)) ?? (try? plain.parse(text)) }
    static func text(_ date: Date) -> String { fraction.format(date) }
}
