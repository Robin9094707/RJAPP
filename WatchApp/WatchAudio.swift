import AVFoundation
import SwiftUI
import WatchKit

/// Pictures and recordings that were already loaded once.
enum WatchMedia {
    static let folder: URL = {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); return folder
    }()
    private static let pictures: NSCache<NSString, UIImage> = { let cache = NSCache<NSString, UIImage>(); cache.countLimit = 40; return cache }()
    static func file(_ path: String, _ ending: String) -> URL { folder.appendingPathComponent(path.replacingOccurrences(of: "/", with: "-") + "." + ending) }
    static func load(_ path: String, _ ending: String, _ api: WatchAPI) async throws -> URL {
        let target = file(path, ending)
        if FileManager.default.fileExists(atPath: target.path) { return target }
        let data = try await api.data("GET", path)
        try data.write(to: target, options: .atomic); return target
    }
    static func adopt(_ source: URL, asset: String) { try? FileManager.default.copyItem(at: source, to: file("/v1/assets/" + asset, "m4a")) }
    static func clear() { pictures.removeAllObjects(); for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: item) } }
    /// Keeps the newest files only; everything can be loaded again.
    static func tidy(_ limit: Int = 60 << 20) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { url in (try? url.resourceValues(forKeys: keys)).map { (url, $0.contentModificationDate ?? .distantPast, $0.fileSize ?? 0) } }.sorted { $0.1 > $1.1 }
        var sum = 0
        for (url, _, size) in files { sum += size; if sum > limit { try? FileManager.default.removeItem(at: url) } }
    }
    /// Already here: shown at once when it scrolls back into view.
    static func known(_ path: String, pixels: Int) -> UIImage? { pictures.object(forKey: "\(pixels)" + path as NSString) }
    static func picture(_ path: String, pixels: Int, _ api: WatchAPI) async -> UIImage? {
        let key = "\(pixels)" + path as NSString
        if let known = pictures.object(forKey: key) { return known }
        guard let file = try? await load(path, "img", api) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
        }.value
        if let image { pictures.setObject(image, forKey: key) }
        return image
    }
}

/// One sound at a time, through the speaker of the watch or connected headphones.
@MainActor @Observable final class WatchPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = WatchPlayer()
    private(set) var playing: String?
    private(set) var loading: String?
    var rate: Float = 1 { didSet { player?.rate = rate } }
    @ObservationIgnored private var player: AVAudioPlayer?
    var progress: Double { player.map { $0.duration > 0 ? $0.currentTime / $0.duration : 0 } ?? 0 }
    var time: Double { player?.currentTime ?? 0 }

    /// A recording that is still only here.
    func toggle(_ id: String, file: URL) { toggle(id, path: "", local: file) }
    /// Told once playing ends, with the share that was heard.
    @ObservationIgnored private var ended: ((Double) -> Void)?
    func toggle(_ id: String, path: String, local: URL? = nil, ended: ((Double) -> Void)? = nil) {
        if playing == id || loading == id { stop(); return }
        stop(); loading = id
        Task {
            guard let api = WatchModel.shared.api else { loading = nil; return }
            do {
                let file = if let local { local } else { try await WatchMedia.load(path, "m4a", api) }
                guard loading == id else { return }
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default); try AVAudioSession.sharedInstance().setActive(true)
                let new = try AVAudioPlayer(contentsOf: file); new.enableRate = true; new.delegate = self; new.rate = rate
                guard new.play() else { throw ChatSendError.refused(0, "Der Ton lässt sich gerade nicht abspielen.") }
                player = new; playing = id; loading = nil; self.ended = ended
            } catch {
                loading = nil; if local == nil { try? FileManager.default.removeItem(at: WatchMedia.file(path, "m4a")) }
                WatchModel.shared.notice = (error as? ChatSendError)?.localizedDescription ?? "Der Ton lässt sich gerade nicht abspielen."; WKInterfaceDevice.current().play(.failure)
            }
        }
    }
    func stop(whole: Bool = false) {
        loading = nil; guard player != nil else { return }
        ended?(whole ? 1 : progress); ended = nil
        player?.stop(); player = nil; playing = nil
        if !WatchRecorder.shared.recording { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in if player === self.player { self.stop(whole: flag) } } }
}

/// Records voice messages and farts. What counts at the end is the file, not the clock.
@MainActor @Observable final class WatchRecorder: NSObject, AVAudioRecorderDelegate {
    static let shared = WatchRecorder()
    struct Clip: Equatable { let name: String; let seconds: Double; let wave: [Double]; var file: URL { WatchOutbox.folder.appendingPathComponent(name) } }
    private(set) var recording = false
    private(set) var since = Date.now
    private(set) var levels: [Double] = []
    private(set) var denied = false
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var limit = 60.0

    @discardableResult func start(limit: Double, full: @escaping @MainActor () -> Void) async -> Bool {
        guard !recording else { return true }
        WatchPlayer.shared.stop(); levels = []; self.limit = limit
        guard await AVAudioApplication.requestRecordPermission() else { denied = true; return false }
        denied = false
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default); try session.setActive(true)
            let file = WatchOutbox.folder.appendingPathComponent(UUID().uuidString + ".m4a")
            let new = try AVAudioRecorder(url: file, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000])
            new.isMeteringEnabled = true; new.delegate = self
            guard new.record() else { throw ChatSendError.refused(0, "") }
            recorder = new; recording = true; since = .now; WKInterfaceDevice.current().play(.start)
            meter = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(80))
                    guard let self, let recorder = self.recorder, self.recording, !Task.isCancelled else { return }
                    recorder.updateMeters()
                    self.levels.append(min(1, max(0.03, pow(10, Double(recorder.averagePower(forChannel: 0)) / 32))))
                    if Date.now.timeIntervalSince(self.since) >= limit { full(); return }
                }
            }
            return true
        } catch {
            WatchModel.shared.notice = "Das Mikrofon ist gerade nicht frei."; WKInterfaceDevice.current().play(.failure); cancel(); return false
        }
    }
    func stop() -> Clip? {
        guard recording, let recorder else { return nil }
        let url = recorder.url; end()
        guard let file = try? AVAudioFile(forReading: url) else { try? FileManager.default.removeItem(at: url); return nil }
        let seconds = min(limit, Double(file.length) / file.processingFormat.sampleRate)
        guard seconds >= 0.3 else { try? FileManager.default.removeItem(at: url); return nil }
        WKInterfaceDevice.current().play(.stop)
        return Clip(name: url.lastPathComponent, seconds: seconds, wave: Self.short(levels))
    }
    func cancel() { let url = recorder?.url; end(); if let url { try? FileManager.default.removeItem(at: url) } }
    private func end() { meter?.cancel(); meter = nil; recorder?.stop(); recorder = nil; recording = false; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    /// Forty-eight bars, whatever the length.
    static func short(_ values: [Double], _ count: Int = 48) -> [Double] {
        guard !values.isEmpty else { return [0.05] }
        guard values.count > count else { return values.map { ($0 * 100).rounded() / 100 } }
        return (0..<count).map { bar in
            let from = bar * values.count / count, to = max(from + 1, (bar + 1) * values.count / count)
            return ((values[from..<to].max() ?? 0) * 100).rounded() / 100
        }
    }
}
