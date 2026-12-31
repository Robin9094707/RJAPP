import Intents

/// Makes RJ Love one of the apps Siri can write messages with, also while the app is closed.
/// iOS starts this small helper much faster than the whole app.
final class SiriExtension: INExtension {
    override func handler(for intent: INIntent) -> Any { intent is INSendMessageIntent ? SiriMessageHandler { await Self.send($0) } : self }

    /// Into the shared outbox first, so a missing connection only delays it: the app then sends it later.
    @MainActor static func send(_ words: String) async -> Bool {
        var payload = ChatPayload(); payload.text = String(words.prefix(4000))
        guard let item = try? ChatOutbox.add(payload: payload, drafts: [], reply: "siri") else { return false }
        ChatOutbox.claim(item.id)
        if let transport = ChatTransport(), (try? await ChatOutbox.deliver(item, over: transport, claiming: true) { _ in }) != nil { ChatOutbox.remove(item.id); return true }
        try? FileManager.default.removeItem(at: ChatOutbox.home(item.id).appendingPathComponent("claimed"))
        return false
    }
}
