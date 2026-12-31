import Foundation
import Network
import Observation

/// Something chosen to be sent, before it gets a place in the outbox.
struct ChatDraft: Identifiable, Sendable {
    let id = UUID()
    var kind: ChatAttachment.Kind
    var file: URL
    var mime: String
    var name: String
    var video: URL? = nil
    var thumb: Data? = nil
    var preview: String? = nil
    var width: Double? = nil
    var height: Double? = nil
    var duration: Double? = nil
    var waveform: [Double]? = nil
    /// The picture as it was before it was cut.
    var original: URL? = nil
    var size: Int64 { Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
}

struct OutboxFile: Codable, Hashable, Sendable {
    var file: String, name: String, mime: String
    var index: Int
    var isVideo: Bool
    var thumb: String?
    var assetID: String?
    var sha: String?
    var size: Int64 = 0
    var done = false
}
struct OutboxItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var date: Date
    var payload: ChatPayload
    var files: [OutboxFile]
    var failure: String?
    /// Kept by the server until its time has come (13.3).
    var plan: ChatPlanTime?
    /// Answered in a notification (13.6): "notification", or "wrist" for the watch. "siri": spoken to Siri (13.7).
    var reply: String?
    /// Pictures and videos still have to be made smaller (13.8).
    var shrink: Bool?
}

/// Messages on their way. Each has a folder of its own that survives a crash, a restart and a dead connection.
/// It disappears only after the server has confirmed the message, and the server knows its ID: nothing is lost, nothing arrives twice.
enum ChatOutbox {
    static let folder: URL = {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ChatAccess.group) ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("chat-outbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues(); values.isExcludedFromBackup = true; var copy = folder; try? copy.setResourceValues(values)
        return folder
    }()
    static func home(_ id: String) -> URL { folder.appendingPathComponent(id, isDirectory: true) }
    static func write(_ item: OutboxItem) throws { try JSONEncoder().encode(item).write(to: home(item.id).appendingPathComponent("item.json"), options: .atomic) }
    static func remove(_ id: String) { try? FileManager.default.removeItem(at: home(id)) }

    static func add(payload: ChatPayload, drafts: [ChatDraft], id: String = UUID().uuidString, plan: ChatPlanTime? = nil, reply: String? = nil, shrink: Bool = false) throws -> OutboxItem {
        let home = home(id); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        do {
            var item = OutboxItem(id: id, date: .now, payload: payload, files: [], plan: plan, reply: reply, shrink: shrink && !drafts.isEmpty ? true : nil)
            var attachments = payload.attachments ?? []
            for draft in drafts {
                let secret = payload.guarded != nil
                let index = attachments.count
                for (source, video) in [(draft.file, false), (secret ? nil : draft.video, true)] {
                    guard let source else { continue }
                    let ending = source.pathExtension.isEmpty ? "bin" : source.pathExtension
                    let name = "\(index)\(video ? "v" : "").\(ending)"
                    try FileManager.default.copyItem(at: source, to: home.appendingPathComponent(name))  // a clone on APFS: instant, no extra space
                    var thumb: String?
                    if !video, !secret, let data = draft.thumb { thumb = "thumb-\(index).jpg"; try data.write(to: home.appendingPathComponent(thumb!)) }
                    item.files.append(OutboxFile(file: name, name: video ? "live.mov" : draft.name, mime: video ? "video/quicktime" : draft.mime, index: index, isVideo: video, thumb: thumb))
                }
                attachments.append(ChatAttachment(assetID: "", kind: secret && draft.kind == .live ? .image : draft.kind, name: draft.name, mime: draft.mime, preview: secret ? nil : draft.preview, width: draft.width, height: draft.height, size: Double(draft.size), duration: draft.duration, waveform: draft.waveform))
            }
            item.payload.attachments = attachments.isEmpty ? nil : attachments
            try write(item)
            return item
        } catch { remove(id); throw error }
    }
    static func all() -> [OutboxItem] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { try? JSONDecoder().decode(OutboxItem.self, from: Data(contentsOf: $0.appendingPathComponent("item.json"))) }.sorted { $0.date < $1.date }
    }
    /// The extension marks what it is sending right now, so the app does not start the same upload next to it.
    static func claim(_ id: String) { try? Data().write(to: home(id).appendingPathComponent("claimed")) }
    static func claimed(_ id: String) -> Bool {
        guard let date = try? home(id).appendingPathComponent("claimed").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
        return Date.now.timeIntervalSince(date) < 25
    }

    static func deliver(_ original: OutboxItem, over transport: ChatTransport, claiming: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws -> (OutboxItem, ChatMessage) {
        var item = original
        if item.shrink == true { item = try await ChatShrink.run(item, claiming: claiming) }
        let home = home(item.id)
        for index in item.files.indices where item.files[index].sha == nil {
            let (sha, size) = try await Task.detached { [name = item.files[index].file] in try ChatTransport.fingerprint(home.appendingPathComponent(name)) }.value
            guard size > 0 else { throw ChatSendError.refused(400, "„\(item.files[index].name)“ ist leer.") }
            item.files[index].sha = sha; item.files[index].size = size
        }
        let total = max(1, item.files.reduce(0) { $0 + $1.size })
        var before: Int64 = 0
        for index in item.files.indices {
            var entry = item.files[index]
            if claiming { claim(item.id) }
            if !entry.done {
                var position: Int64 = 0
                if let id = entry.assetID {
                    if let known = try await transport.state(id) { position = known.ready == true ? entry.size : known.received ?? 0 } else { entry.assetID = nil }
                }
                if entry.assetID == nil {
                    entry.assetID = try await transport.begin(name: entry.name, mime: entry.mime, size: entry.size, sha: entry.sha ?? "")
                    item.files[index] = entry; try write(item)
                }
                let done = before, id = item.id
                try await transport.upload(home.appendingPathComponent(entry.file), id: entry.assetID!, from: position, size: entry.size) { sent in
                    if claiming { claim(id) }
                    progress(Double(done + sent) / Double(total))
                }
                if let thumb = entry.thumb, let data = try? Data(contentsOf: home.appendingPathComponent(thumb)) { try await transport.thumbnail(entry.assetID!, data) }
                entry.done = true; item.files[index] = entry; try write(item)
            }
            before += entry.size
            if entry.isVideo { item.payload.attachments?[entry.index].videoID = entry.assetID } else { item.payload.attachments?[entry.index].assetID = entry.assetID! }
        }
        progress(1)
        // A protected one travels as a note with the address of its file, never as an attachment.
        if item.payload.guarded != nil { item.payload.guarded?.assetID = item.files.first?.assetID; item.payload.attachments = nil }
        do {
            // A single one whose moment passed while this iPhone had no connection goes out now.
            if let plan = item.plan, plan.rhythm != .none || (plan.date ?? .distantPast) > .now.addingTimeInterval(-60) {
                try await transport.schedule(id: item.id, payload: item.payload, plan: plan)
                return (item, ChatMessage(id: item.id, ownerID: "", date: .now, payload: item.payload))
            }
            item.plan = nil
            return (item, try await transport.send(id: item.id, payload: item.payload, reply: item.reply))
        }
        catch ChatSendError.refused(409, let message) where item.files.contains(where: \.done) {
            // The server cleaned up after days of silence: upload once more.
            for index in item.files.indices { item.files[index].done = false; item.files[index].assetID = nil }
            try write(item); throw ChatSendError.offline(message)
        }
    }
}

/// Works through the outbox. Words do not wait behind a large video.
@MainActor @Observable final class ChatSender {
    static let shared = ChatSender()
    private(set) var items: [OutboxItem] = []
    private(set) var progress: [String: Double] = [:]
    private(set) var waiting = false
    @ObservationIgnored var transport: () -> ChatTransport? = { ChatTransport() }
    @ObservationIgnored var sent: ((OutboxItem, ChatMessage) -> Void)?
    @ObservationIgnored var changed: (() -> Void)?
    /// Another network or the first one again.
    @ObservationIgnored var connected: (() -> Void)?
    @ObservationIgnored private var lanes: [Bool: Task<Void, Never>] = [:]
    @ObservationIgnored private var pauses: [Bool: Task<Void, Never>] = [:]
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var watching = false

    /// What is on its way right now, in the words the server knows.
    var sendingKind: String? {
        guard !waiting, let item = items.first(where: { !$0.files.isEmpty && $0.failure == nil && $0.plan == nil }), let first = item.payload.attachments?.first else { return nil }
        switch first.kind {
        case .video: return "send_video"
        case .audio: return "send_audio"
        case .file: return item.files.first?.mime == "application/pdf" ? "send_pdf" : "send_file"
        default: return "send_photo"
        }
    }
    var busyFiles: Bool { items.contains { !$0.files.isEmpty && $0.failure == nil } }

    func start() {
        reload()
        if !watching {
            watching = true
            monitor.pathUpdateHandler = { path in if path.status == .satisfied { Task { @MainActor in ChatSender.shared.kick(); ChatSender.shared.connected?() } } }
            monitor.start(queue: .global(qos: .utility))
        }
        kick()
    }
    func reload() { items = ChatOutbox.all(); changed?() }

    @discardableResult func add(_ payload: ChatPayload, drafts: [ChatDraft] = [], plan: ChatPlanTime? = nil, shrink: Bool = ChatShrink.on) throws -> OutboxItem {
        let item = try ChatOutbox.add(payload: payload, drafts: drafts, plan: plan, shrink: shrink)
        items.append(item); changed?(); kick(); SiriPeople.donate()
        return item
    }
    func discard(_ id: String) { ChatOutbox.remove(id); items.removeAll { $0.id == id }; progress[id] = nil; changed?() }
    func retry(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].failure = nil; try? ChatOutbox.write(items[index]); changed?(); kick()
    }
    /// Also ends a waiting pause, for example when the connection returns.
    func kick() {
        for files in [false, true] {
            pauses[files]?.cancel()
            guard lanes[files] == nil else { continue }
            lanes[files] = Task { await work(files: files); lanes[files] = nil }
        }
    }
    private func work(files: Bool) async {
        var troubles = 0
        while let item = items.first(where: { $0.files.isEmpty != files && $0.failure == nil && !ChatOutbox.claimed($0.id) }) {
            guard let transport = transport() else { waiting = true; return }
            do {
                let (finished, message) = try await ChatOutbox.deliver(item, over: transport) { value in Task { @MainActor in if self.items.contains(where: { $0.id == item.id }) { self.progress[item.id] = value } } }
                troubles = 0; waiting = false
                guard items.contains(where: { $0.id == item.id }) else { continue }
                sent?(finished, message)
                ChatOutbox.remove(item.id); items.removeAll { $0.id == item.id }; progress[item.id] = nil; changed?()
            } catch {
                guard let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
                if let stored = ChatOutbox.all().first(where: { $0.id == item.id }) { items[index] = stored }
                if (error as? ChatSendError)?.temporary != false, !(error is CocoaError) {
                    troubles += 1; waiting = true; changed?()
                    let pause = Task { _ = try? await Task.sleep(for: .seconds(min(30, 2 * troubles))) }
                    pauses[files] = pause; await pause.value
                } else {
                    items[index].failure = error.localizedDescription; try? ChatOutbox.write(items[index]); changed?()
                }
            }
        }
        if items.isEmpty { waiting = false }
    }
}
