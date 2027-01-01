import SwiftUI

/// What happened outside the conversation, shown as a small card between the messages. The original stays where it is.
struct ChatEvent: Codable, Hashable, Identifiable {
    /// One BeReal behind a card, with the moment the other one saw it.
    struct Picture: Codable, Hashable, Identifiable {
        let id: String
        var assetID, caption, capturedAt, seenAt: String?
        enum CodingKeys: String, CodingKey { case id, caption; case assetID = "asset_id", capturedAt = "captured_at", seenAt = "seen_at" }
    }
    struct Details: Codable, Hashable {
        var pictures: [Picture]?
        var clip: FartClip?
        var night: SleepBrief?
        var title, text, message, caption, emoji, startAt, dueAt, mediaKind, recurrence, entryType, day, noteKind, reason: String?
        var seconds: Int?
        var rating: Double?
        var completed, picture, answered, both: Bool?
        enum CodingKeys: String, CodingKey { case pictures, clip, night, title, text, message, caption, emoji, recurrence, day, reason, seconds, rating, completed, picture, answered, both; case startAt = "start_at", dueAt = "due_at", mediaKind = "media_kind", entryType = "entry_type", noteKind = "note_kind" }
        init() {}
        /// One unexpected value must not hide the whole card.
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            func words(_ key: CodingKeys) -> String? { try? box.decodeIfPresent(String.self, forKey: key) }
            func flag(_ key: CodingKeys) -> Bool? { try? box.decodeIfPresent(Bool.self, forKey: key) }
            clip = try? box.decodeIfPresent(FartClip.self, forKey: .clip)
            night = try? box.decodeIfPresent(SleepBrief.self, forKey: .night)
            pictures = try? box.decodeIfPresent([Picture].self, forKey: .pictures)
            title = words(.title); text = words(.text); message = words(.message); caption = words(.caption); emoji = words(.emoji); startAt = words(.startAt); dueAt = words(.dueAt); mediaKind = words(.mediaKind); recurrence = words(.recurrence); entryType = words(.entryType); day = words(.day); noteKind = words(.noteKind)
            reason = words(.reason); seconds = try? box.decodeIfPresent(Int.self, forKey: .seconds)
            rating = try? box.decodeIfPresent(Double.self, forKey: .rating)
            completed = flag(.completed); picture = flag(.picture); answered = flag(.answered); both = flag(.both)
        }
    }
    let id, kind, ownerID: String
    var count: Int
    let createdAt: String
    var updatedAt: String
    var seq: Int
    var refs: [String]
    var details: Details
    var deleted: Bool
    let date: Date
    enum CodingKeys: String, CodingKey { case id, kind, count, seq, refs, details, deleted; case ownerID = "owner_id", createdAt = "created_at", updatedAt = "updated_at" }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id); kind = try box.decode(String.self, forKey: .kind); ownerID = try box.decode(String.self, forKey: .ownerID)
        count = try box.decodeIfPresent(Int.self, forKey: .count) ?? 1; createdAt = try box.decode(String.self, forKey: .createdAt); updatedAt = try box.decodeIfPresent(String.self, forKey: .updatedAt) ?? createdAt
        seq = try box.decodeIfPresent(Int.self, forKey: .seq) ?? 0; refs = try box.decodeIfPresent([String].self, forKey: .refs) ?? []; details = try box.decodeIfPresent(Details.self, forKey: .details) ?? Details(); deleted = try box.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        date = ChatClock.date(createdAt) ?? .distantPast
    }
    init(id: String, kind: String, ownerID: String, date: Date, count: Int = 1, refs: [String] = ["x"], details: Details = Details()) { self.id = id; self.kind = kind; self.ownerID = ownerID; self.date = date; self.count = count; self.refs = refs; self.details = details; createdAt = ChatClock.text(date); updatedAt = createdAt; seq = 0; deleted = false }

    var group: ChatEventGroup { ChatEventGroup.allCases.first { $0.kinds.contains(kind) } ?? .plans }
    /// Little things are one quiet line; what has something to see gets a card.
    var quiet: Bool { ["heart", "checkin", "poop", "gratitude"].contains(kind) && (detail ?? "").isEmpty || kind == "heart" }
    func title(mine: Bool, partner: String) -> String {
        let many = count > 1
        func who(_ me: String, _ other: String) -> String { mine ? "Du hast " + me : partner + " hat " + other }
        func both(_ words: String) -> String { who(words, words) }
        switch kind {
        case "heart": return (mine ? "Du hast an \(partner) gedacht" : "\(partner) hat an dich gedacht") + (many ? " · \(count)-mal" : "")
        case "moment": return both(many ? "\(count) Momente geteilt" : "einen Moment geteilt")
        case "instant": return both(many ? "\(count) BeReals geschickt" : "ein BeReal geschickt")
        case "photo_request": return details.completed == true ? "Fotowunsch erfüllt" : mine ? "Du wünschst dir ein Foto" : "\(partner) wünscht sich ein Foto von dir"
        case "calendar": return both(many ? "\(count) Termine eingetragen" : "einen Termin eingetragen")
        case "reminder": return many ? both("\(count) Erinnerungen angelegt") : details.completed == true ? "Erinnerung erledigt" : both("eine Erinnerung angelegt")
        case "milestone": return both("einen besonderen Tag eingetragen")
        case "wish": return many ? both("\(count) Wünsche notiert") : details.completed == true ? "Wunsch erfüllt" : both("einen Wunsch notiert")
        case "coupon": return details.completed == true ? "Gutschein eingelöst" : both("einen Gutschein geschenkt")
        case "gratitude": return both("etwas Liebes gesagt")
        case "checkin": return mine ? "So fühlst du dich gerade" : "So fühlt sich \(partner) gerade"
        case "ritual": return both("das Abendritual gemacht")
        case "poop": return both("einen Drop gesetzt")
        case "diary": return both(details.entryType == "together" ? "in euer Tagebuch geschrieben" : "eine Tagebuchseite geteilt")
        case "note": return both("eine Notiz geschrieben")
        case "fart": return details.clip?.title ?? "Neuer Furz"
        case "lovenote": return details.noteKind == "drawing" ? both("dir etwas gemalt".replacingOccurrences(of: "dir ", with: mine ? "" : "dir ")) : details.noteKind == "photo" ? both("ein Bild aufs Widget geschickt") : both("ein kleines Zeichen geschickt")
        case "question": return details.both == true ? "Ihr habt beide geantwortet" : mine ? "Du hast die Frage des Tages beantwortet" : details.answered == true ? "\(partner) hat geantwortet" : "\(partner) hat geantwortet. Du bist dran!"
        case "call": return (details.seconds ?? 0) > 0 ? "Anruf · " + CallText.clock(Double(details.seconds ?? 0)) : CallText.ended(details.reason ?? "", mine: mine, name: partner)
        case "sleep": return mine ? "Deine Nacht" : "☀️ \(partner) ist wach"
        case "document": return both(many ? "\(count) Dokumente abgelegt" : "ein Dokument abgelegt")
        default: return "Etwas Neues von " + (mine ? "dir" : partner)
        }
    }
    var detail: String? {
        let when = (details.startAt ?? details.dueAt)?.rjDate.map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
        if kind == "heart" { return nil }
        if kind == "sleep" { return details.night.map { $0.length + " geschlafen" + ($0.score.map { " · Schlafindex \($0)" } ?? "") } }
        if kind == "fart" { return details.clip.flatMap { $0.caption.isEmpty ? nil : $0.caption } }
        let words = [details.title, details.caption ?? details.message ?? details.text].compactMap { $0 }.filter { !$0.isEmpty }
        let line = ([when].compactMap { $0 } + (kind == "lovenote" ? [details.text ?? ""] : kind == "checkin" ? [words.first ?? ""] : words)).filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }
    /// How the card looks when a message answers it.
    func quote(partner: String, me: String) -> ChatMessage { var payload = ChatPayload(); payload.text = (kind == "fart" ? "💨 " : "") + ([title(mine: ownerID == me, partner: partner)] + (quiet ? [] : [detail].compactMap { $0 })).joined(separator: ": "); return ChatMessage(id: id, ownerID: ownerID, date: date, payload: payload, deleted: deleted) }
}

enum ChatEventGroup: String, CaseIterable, Identifiable {
    case farts, hearts, moments, wishes, question, drawings, plans, love, poop, diary, documents, calls, sleep
    var id: String { rawValue }
    var kinds: Set<String> { switch self { case .sleep: ["sleep"]; case .calls: ["call"]; case .farts: ["fart"]; case .hearts: ["heart"]; case .moments: ["moment", "instant"]; case .wishes: ["photo_request"]; case .question: ["question"]; case .drawings: ["lovenote"]; case .plans: ["calendar", "reminder", "milestone"]; case .love: ["wish", "coupon", "gratitude", "checkin"]; case .poop: ["poop"]; case .diary: ["diary", "note", "ritual"]; case .documents: ["document"] } }
    var title: String { switch self { case .sleep: "Schlaf"; case .calls: "Anrufe"; case .farts: "Fürze"; case .hearts: "Herzgedanken"; case .moments: "Momente & BeReal"; case .wishes: "Fotowünsche"; case .question: "Frage des Tages"; case .drawings: "Gemaltes & Zeichen"; case .plans: "Termine & Erinnerungen"; case .love: "Wünsche & Gefühle"; case .poop: "Drop-Poop"; case .diary: "Tagebuch & Notizen"; case .documents: "Dokumente" } }
    var symbol: String { switch self { case .sleep: "moon.zzz.fill"; case .calls: "phone.fill"; case .farts: "wind"; case .hearts: "heart.fill"; case .moments: "photo.stack"; case .wishes: "camera.fill"; case .question: "bubble.left.and.text.bubble.right.fill"; case .drawings: "paintbrush.pointed.fill"; case .plans: "calendar"; case .love: "gift.fill"; case .poop: "toilet.fill"; case .diary: "book.pages.fill"; case .documents: "folder.fill" } }
    var tint: Color { switch self { case .calls: .green; case .farts, .question, .diary, .sleep: LovePalette.violet; case .hearts, .drawings, .love: LovePalette.pink; case .moments, .documents, .wishes: LovePalette.blue; case .plans: LovePalette.cyan; case .poop: LovePalette.coral } }
}
