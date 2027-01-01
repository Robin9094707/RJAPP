import CryptoKit
import AVFoundation
import BackgroundTasks
import ImageIO
import LinkPresentation
import SwiftUI
import UniformTypeIdentifiers

/// Pictures and files of the chat on this iPhone. Everything here is only a copy: the original stays on the server,
/// so old copies can be thrown away at any time and come back when they are looked at.
@MainActor @Observable final class ChatMedia {
    static let shared = ChatMedia()
    var automatic: Bool { didSet { UserDefaults.standard.set(automatic, forKey: "rjlove.cache-auto"); Task { await tidy() } } }
    var limitMB: Int { didSet { UserDefaults.standard.set(limitMB, forKey: "rjlove.cache-limit-mb"); Task { await tidy() } } }
    private(set) var usedBytes: Int64 = 0
    @ObservationIgnored private let memory = NSCache<NSString, UIImage>()
    @ObservationIgnored private var running: [String: Task<UIImage?, Never>] = [:]
    @ObservationIgnored private var written: Int64 = 0

    nonisolated static let folder: URL = {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("chat-media", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return folder
    }()
    private init() {
        automatic = UserDefaults.standard.object(forKey: "rjlove.cache-auto") as? Bool ?? true
        limitMB = UserDefaults.standard.object(forKey: "rjlove.cache-limit-mb") as? Int ?? 500
        memory.totalCostLimit = 80 << 20
    }
    func reloadPreferences() {
        automatic = UserDefaults.standard.object(forKey: "rjlove.cache-auto") as? Bool ?? true
        limitMB = UserDefaults.standard.object(forKey: "rjlove.cache-limit-mb") as? Int ?? 500
    }

    // MARK: Small pictures

    func peek(_ id: String) -> UIImage? { id.isEmpty ? nil : memory.object(forKey: id as NSString) }
    func keep(_ image: UIImage, for id: String) { memory.setObject(image, forKey: id as NSString, cost: Int(image.size.width * image.scale * image.size.height * image.scale * 4)) }

    /// For small tiles: a tenth of the memory of the picture in the conversation.
    func tile(_ item: ChatAttachment, of message: ChatMessage, api: APIClient) async -> UIImage? {
        let id = item.assetID, key = id + "-small"
        if let image = peek(key) ?? peek(id) { return image }
        let file = Self.folder.appendingPathComponent("thumb-" + id + ".jpg")
        guard !id.isEmpty, FileManager.default.fileExists(atPath: file.path), let image = await Self.decode(file, pixels: 420) else { return await thumbnail(item, of: message, api: api) }
        Self.touch(file); keep(image, for: key); return image
    }
    /// The preview only, a few hundred kilobytes at most, never the original of a large photo.
    func thumbnail(_ item: ChatAttachment, of message: ChatMessage, api: APIClient) async -> UIImage? {
        let id = item.assetID
        if id.isEmpty { return local(item, of: message) }
        if let image = peek(id) { return image }
        if let task = running[id] { return await task.value }
        let task = Task { () -> UIImage? in
            let file = Self.folder.appendingPathComponent("thumb-" + id + ".jpg")
            if let image = await Self.decode(file, pixels: 1000) { Self.touch(file); return image }
            var data: Data?
            if message.hasPoster { data = await Self.load(api, "/v1/chat/messages/\(message.id)/poster") }
            if data == nil { data = await Self.load(api, "/v1/assets/\(id)/thumbnail") }
            if let data { try? data.write(to: file, options: .atomic); count(data.count) }
            else if [.image, .gif, .live].contains(item.kind), let full = try? await self.file(item, api: api) { return await Self.decode(full, pixels: 1000) }
            else if item.kind == .video, let url = try? await api.playbackURL(assetID: id), let frame = await MomentPreparation.videoPoster(file: url) { try? frame.write(to: file, options: .atomic) }
            return await Self.decode(file, pixels: 1000)
        }
        running[id] = task
        let image = await task.value
        running[id] = nil
        if let image { keep(image, for: id) }
        return image
    }
    private static func load(_ api: APIClient, _ path: String) async -> Data? {
        guard let request = try? api.request(path: path, method: "GET"), let (data, response) = try? await api.session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
    /// Still in the outbox: the picture lies next to the message.
    private func local(_ item: ChatAttachment, of message: ChatMessage) -> UIImage? {
        guard let index = message.payload.attachments?.firstIndex(of: item) else { return nil }
        let key = "\(message.id)#\(index)"
        if let image = peek(key) { return image }
        guard let entry = ChatSender.shared.items.first(where: { $0.id == message.id })?.files.first(where: { $0.index == index && !$0.isVideo }), let image = UIImage(contentsOfFile: ChatOutbox.home(message.id).appendingPathComponent(entry.thumb ?? entry.file).path) else { return nil }
        keep(image, for: key); return image
    }
    nonisolated static func decode(_ file: URL, pixels: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }.value
    }

    // MARK: Originals

    nonisolated static func ending(_ item: ChatAttachment, video: Bool = false) -> String {
        if video { return "mov" }
        if let own = item.name.map({ ($0 as NSString).pathExtension.lowercased() }), !own.isEmpty, own.count < 9 { return own }
        if let type = item.mime.flatMap({ UTType(mimeType: $0) })?.preferredFilenameExtension { return type }
        return switch item.kind { case .video: "mov"; case .audio: "m4a"; case .gif: "gif"; case .sticker: "png"; case .file: "bin"; default: "jpg" }
    }
    func stored(_ item: ChatAttachment, video: Bool = false) -> URL? {
        let file = Self.folder.appendingPathComponent("full-" + (video ? item.videoID ?? "" : item.assetID) + "." + Self.ending(item, video: video))
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }
    func file(_ item: ChatAttachment, video: Bool = false, api: APIClient, progress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        if let known = stored(item, video: video) { Self.touch(known); return known }
        let id = video ? item.videoID ?? "" : item.assetID
        var request = try api.request(path: "/v1/assets/\(id)", method: "GET"); request.timeoutInterval = 60
        let configuration = URLSessionConfiguration.default; configuration.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: configuration); defer { session.finishTasksAndInvalidate() }
        let (temporary, response) = try await session.download(for: request, delegate: progress.map(DownloadProgress.init))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIClientError.transport("Dieser Anhang ist nicht mehr da oder gerade nicht erreichbar.") }
        let target = Self.folder.appendingPathComponent("full-" + id + "." + Self.ending(item, video: video))
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temporary, to: target)
        count((try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        return target
    }
    /// For sharing and saving the file gets its real name back.
    func named(_ item: ChatAttachment, api: APIClient, progress: (@Sendable (Double) -> Void)? = nil) async throws -> URL {
        let source = try await file(item, api: api, progress: progress)
        guard let name = item.name?.replacingOccurrences(of: "/", with: "-"), !name.isEmpty else { return source }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("teilen-" + item.assetID, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent((name as NSString).pathExtension.isEmpty ? name + "." + source.pathExtension : name)
        if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: source, to: target) }
        return target
    }
    /// What was just sent does not have to be downloaded again.
    func adopt(_ item: OutboxItem, as message: ChatMessage) {
        for entry in item.files {
            guard let id = entry.assetID, let attachment = message.payload.attachments?[safe: entry.index] else { continue }
            let home = ChatOutbox.home(item.id)
            if let image = peek("\(item.id)#\(entry.index)"), !entry.isVideo { keep(image, for: id) }
            if let thumb = entry.thumb { try? FileManager.default.moveItem(at: home.appendingPathComponent(thumb), to: Self.folder.appendingPathComponent("thumb-" + id + ".jpg")) }
            if attachment.kind == .video && !entry.isVideo ? !VideoStreaming.streams(Double(entry.size)) : entry.size < 60 << 20 {
                try? FileManager.default.moveItem(at: home.appendingPathComponent(entry.file), to: Self.folder.appendingPathComponent("full-" + id + "." + Self.ending(attachment, video: entry.isVideo)))
                count(Int(entry.size))
            }
        }
    }
    func drop(_ item: ChatAttachment) { if let file = stored(item) { try? FileManager.default.removeItem(at: file) } }
    func forget(_ message: ChatMessage) {
        for item in message.payload.items { for id in [item.assetID, item.videoID ?? ""] where !id.isEmpty {
            memory.removeObject(forKey: id as NSString); memory.removeObject(forKey: (id + "-small") as NSString)
            for file in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent.contains(id) { try? FileManager.default.removeItem(at: file) }
        } }
    }

    // MARK: Tidying up

    private nonisolated static func touch(_ file: URL) { try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path) }
    private func count(_ bytes: Int) { written += Int64(bytes); if written > 30 << 20 { written = 0; Task { await tidy() } } }
    /// Removes the copies nobody has looked at for the longest time, until everything fits again.
    func tidy(all: Bool = false) async {
        let limit = all ? 0 : automatic ? Int64(limitMB) << 20 : .max
        let old = automatic || all
        usedBytes = await Task.detached(priority: .utility) { if old { Self.leftovers() }; return Self.sweep(limit: limit) }.value
    }
    func clear() { memory.removeAllObjects(); Task { await tidy(all: true) } }
    /// Copies a closed app left behind while choosing or sharing something. Nothing older than two days is still in use.
    nonisolated static func leftovers(in folder: URL = FileManager.default.temporaryDirectory, now: Date = .now) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey])) ?? []
        for file in files where file.lastPathComponent.hasPrefix("teilen-") || UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil {
            let facts = try? file.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
            if let newest = [facts?.contentModificationDate, facts?.creationDate].compactMap({ $0 }).max(), now.timeIntervalSince(newest) > 172800 { try? FileManager.default.removeItem(at: file) }
        }
    }
    nonisolated static func sweep(limit: Int64, folders: [URL]? = nil) -> Int64 {
        let places = folders ?? [folder, FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("group-voice")]
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        var files = places.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: Array(keys))) ?? [] }.map { file -> (URL, Date, Int64) in
            let values = try? file.resourceValues(forKeys: keys)
            return (file, values?.contentModificationDate ?? .distantPast, Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0))
        }
        var total = files.reduce(Int64(0)) { $0 + $1.2 }
        guard total > limit else { return total }
        files.sort { $0.1 < $1.1 }
        for (file, _, size) in files where total > limit * 8 / 10 { if (try? FileManager.default.removeItem(at: file)) != nil { total -= size } }
        return total
    }
}
private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let report: @Sendable (Double) -> Void
    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) { if totalBytesExpectedToWrite > 0 { report(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) } }
}
extension Array { subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil } }

/// Lets a running upload finish after the app was left. iOS shows it with its progress and can stop it.
/// iOS vibrates and animates for that on its own, which no app can switch off. So it is asked only when somebody leaves
/// RJ Love while something large is still on its way; voice messages are small and always finish without it.
@MainActor final class ChatUploadKeeper {
    static let shared = ChatUploadKeeper()
    private var short: UIBackgroundTaskIdentifier = .invalid
    private var running = false
    private var identifier: String?
    private var work: Task<Void, Never>?
    private static let prefix = "de.rj.love.upload."

    /// The app is about to leave the screen; later iOS would no longer accept the request.
    func leaving() {
        let large = ChatSender.shared.items.contains { item in item.failure == nil && !item.files.isEmpty && item.payload.items.contains { $0.kind != .audio } }
        guard !running, large, ChatSender.shared.busyFiles else { return }
        running = true
        let identifier = Self.prefix + UUID().uuidString.lowercased(); self.identifier = identifier
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            // Back in the app before iOS got to it.
            guard self.identifier == identifier else { task.setTaskCompleted(success: true); return }
            task.progress.totalUnitCount = 1000
            let work = Task { @MainActor in
                while ChatSender.shared.busyFiles, !Task.isCancelled {
                    let active = ChatSender.shared.items.filter { !$0.files.isEmpty && $0.failure == nil }
                    let done = active.reduce(0) { $0 + (ChatSender.shared.progress[$1.id] ?? 0) } / Double(max(1, active.count))
                    task.progress.completedUnitCount = Int64(done * 1000)
                    try? await Task.sleep(for: .seconds(1))
                }
                let returned = self.identifier != identifier
                if !returned { self.running = false; self.identifier = nil; self.work = nil }
                task.setTaskCompleted(success: returned || !Task.isCancelled)
            }
            self.work = work
            task.expirationHandler = { work.cancel() }
        }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: "Anhang wird gesendet", subtitle: "Für deinen Lieblingsmenschen")
        request.strategy = .queue
        do { try BGTaskScheduler.shared.submit(request) } catch { running = false; self.identifier = nil; briefly() }
    }
    /// Back on screen: the upload simply goes on inside the app and the display of iOS disappears.
    func returned() {
        if let identifier { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier) }
        identifier = nil; running = false; work?.cancel(); work = nil
    }
    /// What iOS always grants: about half a minute. The rest continues with the next opening.
    func briefly() {
        guard short == .invalid, !ChatSender.shared.items.isEmpty else { return }
        short = UIApplication.shared.beginBackgroundTask(withName: "Chat") { self.end() }
        Task { while !ChatSender.shared.items.allSatisfy({ $0.failure != nil }), short != .invalid { try? await Task.sleep(for: .seconds(1)) }; end() }
    }
    private func end() { if short != .invalid { UIApplication.shared.endBackgroundTask(short); short = .invalid } }
}

/// Title and picture of a web page, loaded by this iPhone itself and remembered.
@MainActor final class ChatLinks {
    static let shared = ChatLinks()
    struct Card { let title: String?; let host: String; let image: UIImage?; var author: String? = nil }
    private var cards: [URL: Card] = [:]
    private var running: [URL: Task<Card, Never>] = [:]
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    static func first(in text: String) -> URL? {
        guard text.contains("."), let match = detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let url = match.url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }
    func peek(_ url: URL) -> Card? { cards[url] }
    func card(_ url: URL) async -> Card {
        if let card = cards[url] { return card }
        if let task = running[url] { return await task.value }
        let task = Task { () -> Card in
            let host = (url.host() ?? "").replacingOccurrences(of: "www.", with: "")
            if let saved = await LinkShelf.read(url) { return Card(title: saved.0.title, host: host, image: saved.1, author: saved.0.author) }
            // The services say title and picture themselves, much faster than reading their whole page.
            if let about = LinkVideo.find(url)?.about, let (data, answer) = try? await URLSession.shared.data(for: URLRequest(url: about, timeoutInterval: 10)), (answer as? HTTPURLResponse)?.statusCode == 200, let told = try? JSONDecoder().decode(LinkShelf.About.self, from: data), told.title?.isEmpty == false || told.author?.isEmpty == false {
                var image: UIImage?
                if let source = told.thumbnail.flatMap(URL.init(string:)), source.scheme == "https", let (bytes, _) = try? await URLSession.shared.data(from: source) { image = await LinkShelf.small(bytes) }
                let note = LinkShelf.Note(title: told.title?.nonEmpty ?? told.author.map { "Video von " + $0 }, author: told.author)
                if image != nil { LinkShelf.write(url, note, image) }
                return Card(title: note.title, host: host, image: image, author: note.author)
            }
            let provider = LPMetadataProvider(); provider.timeout = 12
            guard let data = try? await provider.startFetchingMetadata(for: url) else { return Card(title: nil, host: host, image: nil) }
            var image: UIImage?
            if let source = data.imageProvider ?? data.iconProvider { image = await withCheckedContinuation { done in _ = source.loadObject(ofClass: UIImage.self) { value, _ in done.resume(returning: (value as? UIImage)?.preparingThumbnail(of: CGSize(width: 700, height: 700 * ((value as? UIImage).map { $0.size.height / max(1, $0.size.width) } ?? 1)))) } } }
            if data.title != nil { LinkShelf.write(url, .init(title: data.title, author: nil), image) }
            return Card(title: data.title, host: host, image: image)
        }
        running[url] = task; let card = await task.value; running[url] = nil
        if cards.count > 120 { cards.removeAll() }
        cards[url] = card; return card
    }
}

/// Titles and pictures of links that were shown before. iOS may clear them away whenever it needs the room.
enum LinkShelf {
    struct Note: Codable, Sendable { let title, author: String? }
    struct About: Decodable, Sendable { let title, author, thumbnail: String?; enum CodingKeys: String, CodingKey { case title, author = "author_name", thumbnail = "thumbnail_url" } }
    private static let folder: URL = { let place = URL.cachesDirectory.appending(path: "links"); try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true); return place }()
    private static func base(_ url: URL) -> URL { folder.appending(path: SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()) }
    @concurrent static func read(_ url: URL) async -> (Note, UIImage?)? {
        let base = base(url)
        guard let data = try? Data(contentsOf: base.appendingPathExtension("json")), let note = try? JSONDecoder().decode(Note.self, from: data) else { return nil }
        return (note, UIImage(contentsOfFile: base.appendingPathExtension("jpg").path)?.preparingForDisplay())
    }
    static func write(_ url: URL, _ note: Note, _ image: UIImage?) {
        Task.detached(priority: .utility) {
            let base = base(url)
            if let image { try? image.jpegData(compressionQuality: 0.85)?.write(to: base.appendingPathExtension("jpg"), options: .atomic) }
            try? JSONEncoder().encode(note).write(to: base.appendingPathExtension("json"), options: .atomic)
        }
    }
    @concurrent static func small(_ data: Data) async -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
