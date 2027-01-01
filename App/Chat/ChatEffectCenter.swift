import SwiftUI

/// Knows one's own effects and favourites. They live on the server, here is only a copy for the moments without a connection.
@MainActor @Observable final class EffectCenter {
    static let shared = EffectCenter()
    private(set) var shelf = EffectShelf()
    @ObservationIgnored weak var app: AppState?
    @ObservationIgnored private var changing = 0
    private static let key = "rjlove.effect-shelf"
    /// Servers before 13.14 know neither the new effects nor these lists.
    var enabled: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return true }
        #endif
        return ChatStore.shared.features?.effectsEnabled == true
    }
    private init() { if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode(EffectShelf.self, from: data) { shelf = saved } }
    func adopt(_ value: EffectShelf) {
        guard changing == 0, value != shelf else { return }
        withAnimation(.smooth(duration: 0.3)) { shelf = value }
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
    func reset() { shelf = EffectShelf(); UserDefaults.standard.removeObject(forKey: Self.key) }
    func loves(_ key: String) -> Bool { shelf.favorites.contains(key) }

    /// Shown at once, and taken back if the server did not get it.
    func love(_ key: String, _ on: Bool) async throws {
        try await change("favorite", ["effect": key, "on": on]) { $0.favorites.removeAll { $0 == key }; if on { $0.favorites.append(key) } }
    }
    func save(_ effect: OwnEffect) async throws {
        let look = try JSONSerialization.jsonObject(with: JSONEncoder().encode(effect.look))
        try await change("save", ["id": effect.id, "look": look]) { if let index = $0.own.firstIndex(where: { $0.id == effect.id }) { $0.own[index] = effect } else { $0.own.insert(effect, at: 0) } }
    }
    func delete(_ effect: OwnEffect) async throws {
        try await change("delete", ["id": effect.id]) { $0.own.removeAll { $0.id == effect.id }; $0.favorites.removeAll { $0 == effect.key } }
    }
    private func change(_ what: String, _ body: [String: Any], _ edit: (inout EffectShelf) -> Void) async throws {
        let before = shelf; var next = shelf; edit(&next)
        withAnimation(.smooth(duration: 0.3)) { shelf = next }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return }
        #endif
        changing += 1
        do {
            guard let app else { throw CocoaError(.featureUnsupported) }
            let answer = try await app.api.chatPost("/effects/" + what, body, as: EffectShelf.self)
            changing -= 1; adopt(answer)
        } catch { changing -= 1; withAnimation(.smooth(duration: 0.3)) { shelf = before }; throw error }
    }
}
