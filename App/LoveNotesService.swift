import Foundation
import Observation
import UIKit
import WidgetKit

extension APIClient {
    func loveNotes() async throws -> [LoveNote] {
        struct Page: Decodable { let notes: [LoveNote] }
        return try await execute(try request(path: "/v1/love-notes", method: "GET"), as: Page.self).notes
    }
    func sendLoveNote(id: String, kind: String, image: Data? = nil, caption: String = "", signal: String = "") async throws -> LoveNote {
        var body = ["id": id, "kind": kind, "caption": caption, "signal": signal]
        if let image { body["image"] = image.base64EncodedString() }
        return try await execute(try request(path: "/v1/love-notes", method: "POST", body: encoder.encode(body)), as: LoveNote.self)
    }
    func loveNoteImage(_ id: String) async throws -> Data {
        let (data, response) = try await session.data(for: try request(path: "/v1/love-notes/\(id)/image", method: "GET"))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIClientError.invalidResponse }
        return data
    }
    func deleteLoveNote(_ id: String) async throws { _ = try await execute(try request(path: "/v1/love-notes/\(id)", method: "DELETE"), as: EmptyResponse.self) }
    func seenLoveNotes() async throws { _ = try await execute(try request(path: "/v1/love-notes/seen", method: "POST", body: Data("{}".utf8)), as: EmptyResponse.self) }
}

@MainActor @Observable final class LoveNotesService {
    static let shared = LoveNotesService()
    private(set) var notes: [LoveNote] = []
    private(set) var sending = false
    var composing = false
    var error: String?
    @ObservationIgnored private var images = NSCache<NSString, UIImage>()

    /// The widgets reach your server with this private address, without a sign-in.
    static func adopt(address: String?, base: String? = nil) {
        guard let address, let defaults = LoveWidgetLink.defaults else { return }
        var value = address
        if let base, let path = address.range(of: "/widget/") { value = base.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + address[path.lowerBound...] }
        else if let known = defaults.string(forKey: LoveWidgetLink.addressKey), let a = known.range(of: "/widget/"), let b = address.range(of: "/widget/"), known[a.lowerBound...] == address[b.lowerBound...] { return }
        if defaults.string(forKey: LoveWidgetLink.addressKey) != value { defaults.set(value, forKey: LoveWidgetLink.addressKey) }
    }
    func refresh(app: AppState) async {
        guard app.features?.loveNotesEnabled == true else { return }
        if let token = LoveWidgetLink.defaults?.string(forKey: LoveWidgetLink.tokenKey), !LoveWidgetLink.pushRegistered { _ = await LoveWidgetLink.registerPush(token) }
        guard let next = try? await app.api.loveNotes(), next != notes else { return }
        notes = next
        _ = await LoveWidgetLink.refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }
    func send(app: AppState, kind: String, image: Data? = nil, caption: String = "", signal: String = "") async -> Bool {
        guard !sending else { return false }
        sending = true; error = nil; defer { sending = false }
        let id = UUID().uuidString
        for attempt in 0..<2 {
            do {
                let note = try await app.api.sendLoveNote(id: id, kind: kind, image: image, caption: caption, signal: signal)
                notes.removeAll { $0.id == note.id }; notes.insert(note, at: 0)
                if let image, let picture = UIImage(data: image) { images.setObject(picture, forKey: note.id as NSString) }
                Haptics.success(); return true
            } catch APIClientError.transport where attempt == 0 { try? await Task.sleep(for: .milliseconds(700)) }
            catch { self.error = error.localizedDescription; Haptics.warning(); return false }
        }
        return false
    }
    func image(_ note: LoveNote, api: APIClient) async -> UIImage? {
        if let known = images.object(forKey: note.id as NSString) { return known }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return PreviewFixtures.drawing() }
        #endif
        guard note.hasImage, let data = try? await api.loveNoteImage(note.id), let picture = UIImage(data: data) else { return nil }
        images.setObject(picture, forKey: note.id as NSString); return picture
    }
    func delete(_ note: LoveNote, app: AppState) async {
        do { try await app.api.deleteLoveNote(note.id); notes.removeAll { $0.id == note.id }; _ = await LoveWidgetLink.refresh(); WidgetCenter.shared.reloadAllTimelines() }
        catch { self.error = error.localizedDescription }
    }
    func seen(app: AppState) async {
        guard notes.contains(where: { $0.targetID == app.me?.id && $0.seenAt == nil }) else { return }
        try? await app.api.seenLoveNotes()
        for index in notes.indices where notes[index].targetID == app.me?.id && notes[index].seenAt == nil { notes[index].seenAt = Date.now.rjISO8601 }
    }
    func reset() { notes = []; images.removeAllObjects(); LoveWidgetLink.clear() }
    #if DEBUG
    func preview() { notes = PreviewFixtures.notes() }
    #endif
}
