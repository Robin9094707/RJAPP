import Foundation
import WatchKit

/// Something on its way. It survives without a connection and when the watch closes the app.
struct WatchOutgoing: Codable, Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var payload = ChatPayload()
    /// The name of the recording in the folder of the outbox.
    var file: String?
    var seconds = 0.0
    var wave: [Double] = []
    var fart = false
    /// Answered in the notification (13.6).
    var reply: String?
    var date = Date.now
    var failure: String?
}

@MainActor @Observable final class WatchOutbox {
    static let shared = WatchOutbox()
    private(set) var items: [WatchOutgoing] = []
    @ObservationIgnored private var working = false
    nonisolated static let folder: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("outbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); return folder
    }()
    private static let list = folder.appendingPathComponent("list.json")
    private init() { items = (try? Data(contentsOf: Self.list)).flatMap { try? JSONDecoder().decode([WatchOutgoing].self, from: $0) } ?? [] }
    private func save() { try? JSONEncoder().encode(items).write(to: Self.list, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }

    func add(_ item: WatchOutgoing) { items.append(item); save(); WatchModel.shared.rebuild(); kick() }
    func discard(_ id: String) {
        if let file = items.first(where: { $0.id == id })?.file { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(file)) }
        items.removeAll { $0.id == id }; save(); WatchModel.shared.rebuild()
    }
    func retry(_ id: String) { if let index = items.firstIndex(where: { $0.id == id }) { items[index].failure = nil; save(); WatchModel.shared.rebuild() }; kick() }
    func clear() { for item in items { if let file = item.file { try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(file)) } }; items = []; save() }

    /// One after the other, so the order stays.
    func kick() {
        guard !working, items.contains(where: { $0.failure == nil }) else { return }
        working = true
        // Lets the watch finish even when the wrist goes down right after sending.
        ProcessInfo.processInfo.performExpiringActivity(withReason: "RJ Love sendet") { ended in
            guard !ended else { return }
            let done = DispatchSemaphore(value: 0)
            Task { @MainActor in await self.work(); done.signal() }
            _ = done.wait(timeout: .now() + 50)
        }
    }
    private func work() async {
        defer { working = false }
        while let item = items.first(where: { $0.failure == nil }) {
            guard let api = WatchModel.shared.api else { return }
            do {
                if item.fart { try await fart(item, api); await WatchModel.shared.loadFarts() }
                else { let message = try await message(item, api); WatchModel.shared.arrived(message) }
                discard(item.id); WKInterfaceDevice.current().play(.success)
            } catch let error as ChatSendError where error.temporary { return }
            catch is CancellationError { return }
            catch { if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].failure = error.localizedDescription; save(); WatchModel.shared.rebuild(); WKInterfaceDevice.current().play(.failure) } }
        }
    }
    private func message(_ item: WatchOutgoing, _ api: WatchAPI) async throws -> ChatMessage {
        guard let transport = ChatTransport(ChatAccess.Account(base: api.account.base, token: api.account.token, userID: api.account.userID, ready: true)) else { throw ChatSendError.signedOut }
        var payload = item.payload
        if let name = item.file {
            let file = Self.folder.appendingPathComponent(name), (sha, size) = try ChatTransport.fingerprint(file)
            let asset = try await transport.begin(name: "Sprachnachricht.m4a", mime: "audio/mp4", size: size, sha: sha)
            try await transport.upload(file, id: asset, from: 0, size: size) { _ in }
            payload.attachments = [ChatAttachment(assetID: asset, kind: .audio, name: "Sprachnachricht.m4a", mime: "audio/mp4", size: Double(size), duration: item.seconds, waveform: item.wave)]
            WatchMedia.adopt(file, asset: asset)
        }
        return try await transport.send(id: item.id, payload: payload, reply: item.reply)
    }
    private func fart(_ item: WatchOutgoing, _ api: WatchAPI) async throws {
        guard let name = item.file, let audio = try? Data(contentsOf: Self.folder.appendingPathComponent(name)) else { throw ChatSendError.refused(400, "Die Aufnahme ist nicht mehr da.") }
        let words = item.payload.text ?? ""
        let body = FartUpload(id: item.id, title: words.isEmpty ? "Notfallfurz vom Handgelenk" : words, caption: "", category: FartCategory.natural.rawValue, duration: item.seconds, waveform: item.wave, recordedAt: item.date.rjISO8601, audioBase64: audio.base64EncodedString())
        _ = try await api.data("POST", "/v1/farts", body: JSONEncoder().encode(body))
    }
}
