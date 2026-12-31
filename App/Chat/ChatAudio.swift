import AVFoundation
import MediaPlayer
import SwiftUI

/// Plays voice messages and songs from the chat. It goes on when somebody leaves the chat, the app or locks the iPhone,
/// and is steered from the lock screen like any other player.
@MainActor @Observable final class ChatAudio: NSObject, AVAudioPlayerDelegate {
    static let shared = ChatAudio()
    private(set) var playing: String?
    private(set) var position = 0.0
    private(set) var loading: String?
    private(set) var loaded: String?
    /// What is loaded, as long as it is a song.
    private(set) var song: Song?
    struct Song: Equatable { let item: ChatAttachment; let message: ChatMessage; let duration: Double }
    var speed: Float = 1 { didSet { if song == nil { player?.rate = speed; announce() } } }
    var sounding: Bool { playing != nil }
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var current: (asset: String, message: String, api: APIClient)?
    @ObservationIgnored private var remotes: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var starting = false
    @ObservationIgnored private var interrupted = false
    @ObservationIgnored private var told = Date.distantPast
    @ObservationIgnored private var telling: Task<Void, Never>?

    override private init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let begins = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            let goesOn = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0).contains(.shouldResume)
            MainActor.assumeIsolated { ChatAudio.shared.interruption(begins: begins, goesOn: goesOn) }
        }
        // Headphones taken off: nobody else in the room should hear the rest.
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { ChatAudio.shared.pause() }
        }
    }

    // MARK: Steering

    func toggle(_ item: ChatAttachment, of message: ChatMessage, api: APIClient, at start: Double? = nil) async {
        if loaded == item.assetID, player != nil { if let start { seek(start) }; if playing == nil { resume() } else if start == nil { pause() }; return }
        await self.start(item, of: message, api: api, at: start)
    }
    func pause() {
        guard let player, player.isPlaying else { return }
        listened(); player.pause(); clock?.cancel(); playing = nil; announce(); tell()
    }
    func resume() {
        guard let player, let loaded, !player.isPlaying else { return }
        do { try activate() } catch { return }
        player.play(); playing = loaded; tick(); announce(); tell()
    }
    func seek(_ fraction: Double) {
        guard let player else { return }
        let share = min(1, max(0, fraction)); player.currentTime = min(player.duration - 0.05, player.duration * share); position = share; announce(); tell()
    }
    func skip(_ seconds: Double) { if let player, player.duration > 0 { seek((player.currentTime + seconds) / player.duration) } }
    func stop(keepSession: Bool = false) {
        clock?.cancel(); if player?.isPlaying == true { listened() }
        player?.stop(); player = nil; current = nil; interrupted = false
        let was = loaded != nil
        playing = nil; loaded = nil; position = 0
        if song != nil { song = nil; tell() }
        guard was, !keepSession else { return }
        silence(); AudioSessionGate.release()
    }
    /// Something else wants to be heard or to record.
    func makeRoom() { if !starting { interrupted = false; pause() } }
    private func interruption(begins: Bool, goesOn: Bool) {
        if begins { if playing != nil { interrupted = true; listened(); player?.pause(); clock?.cancel(); playing = nil; announce(); tell() } }
        else if interrupted { interrupted = false; if goesOn { resume() } }
    }

    private func start(_ item: ChatAttachment, of message: ChatMessage, api: APIClient, following: String? = nil, at begin: Double? = nil) async {
        loading = item.assetID; defer { if loading == item.assetID { loading = nil } }
        do {
            let file = try await ChatMedia.shared.file(item, api: api)
            // Somebody chose something else, or stopped, while the next one was loading.
            if loading != item.assetID { return }
            if let following, loaded != following || playing != following { return }
            stop(keepSession: true); try activate(song: item.isSong)
            let next = try AVAudioPlayer(contentsOf: file); next.delegate = self
            if item.isSong { song = Song(item: item, message: message, duration: next.duration); SongShelf.shared.look(item, api: api) }
            else { next.enableRate = true; next.volume = Float(0.15 + 0.85 * (message.payload.urgency ?? 1)); next.rate = speed }
            if let begin { next.currentTime = next.duration * min(0.999, max(0, begin)) }
            guard next.play() else { throw APIClientError.transport("Dieses Format kann das iPhone nicht abspielen.") }
            player = next; loaded = item.assetID; playing = item.assetID; tick()
            UserDefaults.standard.set(true, forKey: "rjlove.opened." + message.id)
            current = (item.assetID, message.id, api)
            listen(); announce(); if item.isSong { tell() }
            if !item.isSong, let (item, _) = Self.following(item.assetID, in: message.id, of: ChatStore.shared.messages) { Task { _ = try? await ChatMedia.shared.file(item, api: api) } }
        } catch {
            if let following { if loaded == following { stop() }; return }
            if player == nil { song = nil; silence(); AudioSessionGate.release() }
            ChatStore.shared.error = "Abspielen nicht möglich: " + error.localizedDescription
        }
    }
    nonisolated static let skipKey = "rjlove.voice-skip-text"
    private static let skipLimit = 5
    /// Voice messages sent one after the other play one after the other. Anything else in between ends the row,
    /// unless this person lets a few written messages pass. Songs stand for themselves.
    static func following(_ asset: String, in message: String, of messages: [ChatMessage], skipping: Bool = UserDefaults.standard.bool(forKey: skipKey)) -> (ChatAttachment, ChatMessage)? {
        guard let index = messages.firstIndex(where: { $0.id == message }) else { return nil }
        let voices = { (message: ChatMessage) in message.payload.items.filter { $0.kind == .audio && !$0.isSong && !$0.assetID.isEmpty } }
        let own = voices(messages[index])
        if let place = own.firstIndex(where: { $0.assetID == asset }), place + 1 < own.count { return (own[place + 1], messages[index]) }
        var written = 0
        for next in messages[(index + 1)...] where !next.deleted {
            if let voice = voices(next).first { return (voice, next) }
            written += 1
            guard skipping, next.payload.items.isEmpty, written <= skipLimit else { return nil }
        }
        return nil
    }
    /// The other one sees how far this was heard.
    private func listened(whole: Bool = false) { if let player, let current { VoiceEars.stopped(current.asset, of: current.message, duration: player.duration, whole: whole) } }
    private func finished() {
        listened(whole: true)
        guard song == nil, let current, loaded == current.asset, let (item, message) = Self.following(current.asset, in: current.message, of: ChatStore.shared.messages) else { stop(); return }
        Task { await start(item, of: message, api: current.api, following: current.asset) }
    }
    private func activate(song wanted: Bool? = nil) throws {
        starting = true; defer { starting = false }
        VoiceNoteService.shared.stop(); MomentVideoAudio.shared.stop(); EveningPlaylistService.shared.stop()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: wanted ?? (song != nil) ? .default : .spokenAudio); AudioSessionGate.settle(); try session.setActive(true)
    }
    private func tick() {
        clock?.cancel()
        clock = Task {
            while !Task.isCancelled, let player {
                let now = player.duration > 0 ? player.currentTime / player.duration : 0
                if position != now { position = now }
                if player.isPlaying, let loaded { VoiceEars.playing(loaded, at: position, of: player.duration) }
                if song != nil, Date.now.timeIntervalSince(told) > 14 { tell() }
                // Nobody sees the bar with a locked iPhone.
                try? await Task.sleep(for: .milliseconds(UIApplication.shared.applicationState == .background ? (song != nil ? 1000 : 100) : (song != nil ? 200 : 50)))
            }
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let ended = ObjectIdentifier(player)
        Task { @MainActor in guard let now = self.player, ObjectIdentifier(now) == ended else { return }; if flag { self.finished() } else { self.stop() } }
    }

    // MARK: Lock screen

    private func listen() {
        guard remotes.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor () -> Void) { command.isEnabled = true; remotes.append((command, command.addTarget { @Sendable _ in Task { @MainActor in action() }; return .success })) }
        add(center.playCommand) { ChatAudio.shared.resume() }
        add(center.pauseCommand) { ChatAudio.shared.pause() }
        add(center.togglePlayPauseCommand) { if ChatAudio.shared.sounding { ChatAudio.shared.pause() } else { ChatAudio.shared.resume() } }
        center.skipBackwardCommand.preferredIntervals = [15]; center.skipForwardCommand.preferredIntervals = [15]
        add(center.skipBackwardCommand) { ChatAudio.shared.skip(-15) }
        add(center.skipForwardCommand) { ChatAudio.shared.skip(15) }
        center.changePlaybackPositionCommand.isEnabled = true
        remotes.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { @Sendable event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in let audio = ChatAudio.shared; if let whole = audio.player?.duration, whole > 0 { audio.seek(time / whole) } }
            return .success
        }))
    }
    private func silence() {
        guard !remotes.isEmpty else { return }
        for (command, target) in remotes { command.removeTarget(target) }
        remotes = []; MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
    /// Title, picture and position for the lock screen.
    func announce() {
        guard let player, let current, !remotes.isEmpty else { return }
        var info: [String: Any] = [MPMediaItemPropertyPlaybackDuration: player.duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: player.currentTime, MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? Double(song == nil ? speed : 1) : 0, MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0]
        if let song {
            let facts = SongShelf.shared.facts[song.item.assetID]
            info[MPMediaItemPropertyTitle] = facts?.title ?? song.item.songName; info[MPMediaItemPropertyArtist] = facts?.artist ?? "RJ Love"
            if let album = facts?.album { info[MPMediaItemPropertyAlbumTitle] = album }
            if let cover = facts?.cover { info[MPMediaItemPropertyArtwork] = SongShelf.artwork(cover) }
        } else {
            let voice = ChatStore.shared.message(current.message), mine = voice?.ownerID == ChatStore.shared.me
            info[MPMediaItemPropertyTitle] = "Sprachnachricht"; info[MPMediaItemPropertyArtist] = mine ? "Von dir" : VoiceEars.app?.partner?.displayName ?? "RJ Love"
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = player.isPlaying ? .playing : .paused
    }

    // MARK: For the other one

    /// Start, pause, jump and end of a song, and a sign of life in between. The other iPhone counts on by itself.
    private func tell() {
        guard let app = VoiceEars.app, app.features?.hearingEnabled == true else { return }
        told = .now
        var body: [String: Any] = ["active": false]
        if let song, let player {
            let facts = SongShelf.shared.facts[song.item.assetID]
            body = ["id": song.message.id, "asset_id": song.item.assetID, "title": String((facts?.title ?? song.item.songName).prefix(200)), "artist": String((facts?.artist ?? "").prefix(200)), "position": player.currentTime, "duration": player.duration, "playing": player.isPlaying]
        }
        let before = telling; before?.cancel()
        telling = Task {
            await before?.value  // in order, and quick changes only once
            try? await Task.sleep(for: .milliseconds(150)); guard !Task.isCancelled else { return }
            if song != nil, let player { body["position"] = player.currentTime }
            guard let data = try? JSONSerialization.data(withJSONObject: body), let request = try? app.api.request(path: "/v1/chat/hearing", method: "POST", body: data) else { return }
            _ = try? await app.api.execute(request, as: EmptyResponse.self)
        }
    }
}
