import Foundation

/// Something prepared for the other one. It plays exactly once, the next time the screen is free over there.
struct ChatSurprise: Decodable, Identifiable, Equatable {
    struct Waiting: Decodable, Identifiable, Equatable { let id, effect, text: String; let color: String?; let revision: Int }
    let id, effect, text: String
    let color, notBefore: String?
    let createdAt: String
    let seenAt: String?
    let revision: Int
    enum CodingKeys: String, CodingKey { case id, effect, text, color, revision; case notBefore = "not_before", createdAt = "created_at", seenAt = "seen_at" }
    var scene: SurpriseEffect { SurpriseEffect(rawValue: effect) ?? .lanterns }
}
