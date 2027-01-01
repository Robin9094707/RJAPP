import Foundation
import ImageIO
import Observation
import UIKit
import WidgetKit

extension APIClient {
    func loveNotes() async throws -> [LoveNote] {
        struct Page: Decodable { let notes: [LoveNote] }
        return try await execute(try request(path: "/v1/love-notes", method: "GET"), as: Page.self).notes
    }
    struct AlbumPage: Decodable { let notes: [LoveNote]; let hasMore: Bool; let total: Int; enum CodingKeys: String, CodingKey { case notes, total; case hasMore = "has_more" } }
    /// From server 13.13.0: one page at a time, newest first.
    func album(_ whose: String, before: String?) async throws -> AlbumPage {
        var call = try request(path: "/v1/love-notes", method: "GET")
        call.url?.append(queryItems: [URLQueryItem(name: "limit", value: "30"), URLQueryItem(name: "whose", value: whose)] + (before.map { [URLQueryItem(name: "before", value: $0)] } ?? []))
        return try await execute(call, as: AlbumPage.self)
    }
    func clearLoveNotes(_ body: [String: Any]) async throws { struct Answer: Decodable { let deleted: Int }; _ = try await execute(try request(path: "/v1/love-notes/clear", method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: Answer.self) }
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
    enum Whose: String, CaseIterable { case all, mine, theirs }
    /// What is loaded of the album, newest first.
    private(set) var notes: [LoveNote] = []
    private(set) var whose = Whose.all
    /// How many there are on the server, when it tells.
    private(set) var total: Int?
    private(set) var more = false
    private(set) var loading = false
    private(set) var sending = false
    var composing = false
    var error: String?
    /// Small pictures for the album. The full ones are only opened one at a time.
    @ObservationIgnored private let images: NSCache<NSString, UIImage> = { let cache = NSCache<NSString, UIImage>(); cache.countLimit = 150; return cache }()
    nonisolated private static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("love-notes", isDirectory: true)
    private static func file(_ id: String) -> URL { folder.appendingPathComponent(id.lowercased().filter { $0.isHexDigit || $0 == "-" }) }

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
        var next: [LoveNote]
        if app.features?.loveNotesPaged == true {
            let wanted = whose
            guard let page = try? await app.api.album(wanted.rawValue, before: nil), wanted == whose else { return }
            total = page.total; next = page.notes
            // What was scrolled up already stays, as long as it follows the first page without a gap.
            if page.hasMore, let last = page.notes.last, let index = notes.firstIndex(where: { $0.id == last.id }) { next += notes[(index + 1)...] } else { more = page.hasMore }
        } else {
            guard let all = try? await app.api.loveNotes() else { return }
            next = all; total = nil; more = false
        }
        guard next != notes else { return }
        notes = next
        _ = await LoveWidgetLink.refresh()
        WidgetCenter.shared.reloadAllTimelines()
    }
    func loadMore(app: AppState) async {
        guard more, !loading, app.features?.loveNotesPaged == true, let last = notes.last else { return }
        loading = true; defer { loading = false }
        let wanted = whose
        guard let page = try? await app.api.album(wanted.rawValue, before: last.id), wanted == whose, notes.last?.id == last.id else { return }
        let known = Set(notes.map(\.id)); notes += page.notes.filter { !known.contains($0.id) }; more = page.hasMore; total = page.total
    }
    func choose(_ value: Whose, app: AppState) async {
        guard whose != value else { return }
        whose = value
        if app.features?.loveNotesPaged == true { notes = []; more = false; total = nil; loading = true; await refresh(app: app); loading = false }
    }
    /// Several at once. Older servers only know one after the other.
    func delete(_ ids: Set<String>, app: AppState) async -> Bool {
        do {
            if app.features?.loveNotesPaged == true { try await app.api.clearLoveNotes(["ids": Array(ids)]) } else { for id in ids { try await app.api.deleteLoveNote(id) } }
            await gone(ids, app: app); return true
        } catch { self.error = error.localizedDescription; Haptics.warning(); await refresh(app: app); return false }
    }
    func clear(_ value: Whose, app: AppState) async -> Bool {
        do {
            // What arrives while somebody still reads the question stays. That is only known while everything is shown.
            var body = ["whose": value.rawValue]; if whose == .all, let newest = notes.first { body["until"] = newest.createdAt }
            try await app.api.clearLoveNotes(body)
            let me = app.me?.id
            await gone(Set(notes.filter { value == .all || (value == .mine) == ($0.senderID == me) }.map(\.id)), app: app); return true
        } catch { self.error = error.localizedDescription; Haptics.warning(); return false }
    }
    private func gone(_ ids: Set<String>, app: AppState) async {
        for id in ids { images.removeObject(forKey: id as NSString); try? FileManager.default.removeItem(at: Self.file(id)) }
        notes.removeAll { ids.contains($0.id) }; if let count = total { total = max(0, count - ids.count) }
        Haptics.success()
        await refresh(app: app); _ = await LoveWidgetLink.refresh(); WidgetCenter.shared.reloadAllTimelines()
    }
    func send(app: AppState, kind: String, image: Data? = nil, caption: String = "", signal: String = "") async -> Bool {
        guard !sending else { return false }
        sending = true; error = nil; defer { sending = false }
        let id = UUID().uuidString
        for attempt in 0..<2 {
            do {
                let note = try await app.api.sendLoveNote(id: id, kind: kind, image: image, caption: caption, signal: signal)
                if !notes.contains(where: { $0.id == note.id }), whose != .theirs { notes.insert(note, at: 0); if let count = total { total = count + 1 } }
                if let image { Self.keep(image, note.id) }
                Haptics.success(); return true
            } catch APIClientError.transport where attempt == 0 { try? await Task.sleep(for: .milliseconds(700)) }
            catch { self.error = error.localizedDescription; Haptics.warning(); return false }
        }
        return false
    }
    nonisolated private static func keep(_ data: Data, _ id: String) { Task.detached(priority: .utility) { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? data.write(to: await file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } }
    nonisolated private static func open(_ data: Data, pixels: Int?) -> UIImage? {
        guard let pixels else { return UIImage(data: data)?.preparingForDisplay() }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
    func known(_ note: LoveNote) -> UIImage? { images.object(forKey: note.id as NSString) }
    /// Loaded once from the server and then kept on this iPhone. Opened away from the main thread, so the album scrolls lightly.
    func image(_ note: LoveNote, api: APIClient, small: Bool) async -> UIImage? {
        if small, let known = known(note) { return known }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return PreviewFixtures.drawing() }
        #endif
        guard note.hasImage else { return nil }
        let file = Self.file(note.id)
        var data = await Task.detached { try? Data(contentsOf: file) }.value
        if data == nil { data = try? await api.loveNoteImage(note.id); if let data { Self.keep(data, note.id) } }
        guard let data, let picture = await Task.detached(priority: .userInitiated, operation: { Self.open(data, pixels: small ? 420 : nil) }).value else { return nil }
        if small { images.setObject(picture, forKey: note.id as NSString) }
        return picture
    }
    func seen(app: AppState) async {
        guard notes.contains(where: { $0.targetID == app.me?.id && $0.seenAt == nil }) else { return }
        try? await app.api.seenLoveNotes()
        for index in notes.indices where notes[index].targetID == app.me?.id && notes[index].seenAt == nil { notes[index].seenAt = Date.now.rjISO8601 }
    }
    func reset() { notes = []; total = nil; more = false; whose = .all; try? FileManager.default.removeItem(at: Self.folder); images.removeAllObjects(); LoveWidgetLink.clear() }
    #if DEBUG
    func preview() { notes = PreviewFixtures.notes() }
    #endif
}
