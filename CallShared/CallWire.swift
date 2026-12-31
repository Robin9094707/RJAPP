import Foundation

/// One call as the server tells it, the same for iPhone and watch.
struct CallWire: Decodable, Equatable, Sendable {
    struct Effect: Decodable, Equatable, Sendable { let number: Int, effect: String }
    let id: String, state: String, callerID: String, createdAt: String
    let answeredAt: String?, reason: String, version: Int
    let device: String?, partnerDevice: String?, partnerMuted: Bool, partnerRinging: Bool, seconds: Double
    let effects: [Effect], key: String?
    enum CodingKeys: String, CodingKey {
        case id, state, reason, version, device, seconds, effects, key
        case callerID = "caller_id", createdAt = "created_at", answeredAt = "answered_at", partnerDevice = "partner_device", partnerMuted = "partner_muted", partnerRinging = "partner_ringing"
    }
}
struct CallHint: Decodable, Equatable, Sendable { let id: String, state: String, callerID: String; enum CodingKeys: String, CodingKey { case id, state; case callerID = "caller_id" } }
struct CallRecord: Decodable, Identifiable, Equatable, Sendable {
    let id: String, callerID: String, createdAt: String, reason: String, seconds: Int
    enum CodingKeys: String, CodingKey { case id, reason, seconds; case callerID = "caller_id", createdAt = "created_at" }
}
struct CallHistory: Decodable { let calls: [CallRecord] }

/// Small things to send each other while talking.
enum CallEffect: String, CaseIterable, Identifiable {
    case heart, kiss, hug, laugh, confetti, fireworks, stars
    var id: String { rawValue }
    var emoji: String { switch self { case .heart: "❤️"; case .kiss: "😘"; case .hug: "🤗"; case .laugh: "😂"; case .confetti: "🎉"; case .fireworks: "🎆"; case .stars: "✨" } }
    var title: String { switch self { case .heart: "Herzen"; case .kiss: "Küsse"; case .hug: "Umarmung"; case .laugh: "Lachen"; case .confetti: "Konfetti"; case .fireworks: "Feuerwerk"; case .stars: "Sterne" } }
}

enum CallText {
    static func clock(_ seconds: Double) -> String {
        let value = max(0, Int(seconds)); return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%d:%02d", value / 60, value % 60)
    }
    static func ended(_ reason: String, mine: Bool, name: String) -> String {
        switch reason {
        case "missed": mine ? "\(name) hat nicht abgenommen" : "Verpasster Anruf"
        case "cancelled": mine ? "Abgebrochen" : "Verpasster Anruf"
        case "declined": mine ? "\(name) kann gerade nicht" : "Abgelehnt"
        case "busy": mine ? "\(name) spricht gerade" : "Verpasst, du hast gesprochen"
        case "lost": "Verbindung verloren"
        default: "Anruf beendet"
        }
    }
}
