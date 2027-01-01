import AVFoundation
import Foundation
import Observation
import PushToTalk
import UIKit

struct RadioState: Decodable, Equatable {
    let joined: Bool, partnerJoined: Bool, pushReady: Bool, partnerQuiet: Bool
    /// Wished loudness, set by either person. `nil` on older servers.
    var volume: Double? = nil, partnerVolume: Double? = nil, partnerVolumeLocked: Bool? = nil
    var pauseUntil: String? = nil, partnerPauseUntil: String? = nil, partnerPauseMessage: String? = nil
    enum CodingKeys: String, CodingKey {
        case joined, volume; case partnerJoined = "partner_joined", pushReady = "push_ready", partnerQuiet = "partner_quiet"
        case partnerVolume = "partner_volume", partnerVolumeLocked = "partner_volume_locked"
        case pauseUntil = "pause_until", partnerPauseUntil = "partner_pause_until", partnerPauseMessage = "partner_pause_message"
    }
    /// End of the partner's radio break, while it lasts.
    var partnerPause: Date? { partnerPauseUntil?.rjDate.flatMap { $0 > .now ? $0 : nil } }
    var pause: Date? { pauseUntil?.rjDate.flatMap { $0 > .now ? $0 : nil } }
}
struct RadioStream: Decodable {
    struct Chunk: Decodable { let index: Int; let audio: String }
    let chunks: [Chunk]; let ended: Bool
}

extension APIClient {
    func radio<T: Decodable>(_ action: String, _ body: [String: Any] = [:], as type: T.Type) async throws -> T {
        try await execute(try request(path: "/v1/radio/" + action, method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: type)
    }
    func radioState() async throws -> RadioState { try await execute(try request(path: "/v1/radio/state", method: "GET"), as: RadioState.self) }
    func radioStream(_ transmission: String, after: Int, wait: Int) async throws -> RadioStream {
        var req = try request(path: "/v1/radio/stream", method: "GET")
        var url = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)!
        url.queryItems = [.init(name: "transmission", value: transmission), .init(name: "after", value: String(after)), .init(name: "wait", value: String(wait))]
        req.url = url.url
        return try await execute(req, as: RadioStream.self)
    }
    /// A session from the saved sign-in, usable when iOS started the app only for a push.
    @MainActor static func saved() -> APIClient? {
        guard let bytes = UserDefaults.standard.data(forKey: AppState.profileKey),
              let profile = try? JSONDecoder().decode(ServerProfile.self, from: bytes),
              let url = AppState.normalizedServerURL(profile.baseURL), let token = KeychainStore.get(AppState.tokenKey) else { return nil }
        let api = APIClient(background: true); api.configure(baseURL: url, token: token); return api
    }
}

/// The only place that switches the audio session off. While the walkie-talkie channel uses it, the session belongs
/// to iOS: switching it off then silences the voice, above all when iOS started RJ Love just for a transmission.
@MainActor enum AudioSessionGate {
    /// Switching the session takes iOS up to a fifth of a second. On this queue the screen never waits for it.
    nonisolated private static let queue = DispatchQueue(label: "rjlove.audio-session", qos: .userInitiated)
    private static var turn = 0
    /// Somebody is recording. Nobody else may switch the session off or change it until that is over.
    /// The camera of the chat is open and may be filming.
    static var filming = false
    static var recording: Bool {
        filming ||
        CallCenter.shared.usesSound || AudioStudioService.shared.hasRecording || VoiceNoteService.shared.starting || VoiceNoteService.shared.recording
            || WalkieService.shared.recording || RadioTones.shared.recording != nil || LiveTranscriber.listening || HomeCameraSessions.shared.speaking
    }
    /// Lets go shortly afterwards, unless something else plays or records by then.
    static func release() {
        turn += 1; let mine = turn
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            let voice = VoiceNoteService.shared
            guard mine == turn, !RadioService.shared.ownsSession, !recording, !voice.playing, !ChatAudio.shared.sounding, !HomeCameraSessions.shared.sounding else { return }
            await withCheckedContinuation { done in queue.async { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation); done.resume() } }
            if mine == turn { RadioService.shared.standBy() }
        }
    }
    /// Before anyone switches the session on: a pending release is dropped, a running one finished.
    /// What plays from the chat makes room for everything else that wants to be heard.
    static func settle() { ChatAudio.shared.makeRoom(); turn += 1; queue.sync {} }
    /// Prepares sound away from the screen.
    static func prepare<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        ChatAudio.shared.makeRoom(); turn += 1
        return try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result(catching: work)) } }
    }
}

/// Always-on walkie-talkie with Apple's PushToTalk framework. The system keeps the channel, wakes RJ Love
/// for an incoming voice and owns the audio session; this class only streams what is being said.
@MainActor @Observable final class RadioService: NSObject {
    static let shared = RadioService()
    enum Phase: Equatable { case off, connecting, ready, talking, listening, unavailable }

    private(set) var phase: Phase = .off { didSet { if phase != oldValue { LiveActivityService.shared.radioChanged(activityState) } } }
    /// Short state for the Live Activity; `nil` while live radio is off.
    var activityState: String? {
        guard UserDefaults.standard.object(forKey: "rjlove.radio-activity") as? Bool ?? true else { return nil }
        return switch phase {
        case .off, .unavailable, .connecting: nil
        case .talking: "talking"
        case .listening: "listening"
        case .ready: server?.partnerJoined == false ? "alone" : "ready"
        }
    }
    private(set) var level = 0.0
    private(set) var seconds = 0.0
    private(set) var speaker: String?
    private(set) var server: RadioState?
    private(set) var delivering = false
    var error: String?

    /// Each person decides for their own iPhone. Off means: no channel and no live voice.
    private(set) var enabled = UserDefaults.standard.object(forKey: "rjlove.radio-enabled") as? Bool ?? false
    var canTalk: Bool { enabled && manager != nil && joined }
    var audioActive: Bool { capture != nil || talkID != nil || wantsToTalk || incoming != nil }
    /// From the first system callback until iOS took the audio session back.
    var ownsSession: Bool { audioActive || sessionActive }
    /// Transmissions already heard live; their stored copies must not play again.
    private(set) var heard = Set<String>()

    nonisolated static let channel = UUID(uuidString: "6B1F4A52-9D3E-4C61-8E27-52A4C0D7E910")!
    @ObservationIgnored private var manager: PTChannelManager?
    @ObservationIgnored private var preparing = false
    private(set) var joined = false
    @ObservationIgnored private var capture: RadioCapture?
    @ObservationIgnored private var talkID: String?
    @ObservationIgnored private var discard = false
    @ObservationIgnored private var talkTask: Task<Void, Never>?
    @ObservationIgnored private var wantsToTalk = false
    @ObservationIgnored private var incoming: String?
    @ObservationIgnored private var playback: RadioPlayback?
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

    // MARK: Returning to the radio

    /// iOS does not tell an app that it was opened from the system's radio controls. So RJ Love returns to the
    /// radio when somebody just spoke, when the radio was the last open screen, or always if chosen.
    var alwaysOpen = UserDefaults.standard.bool(forKey: "rjlove.radio-always-open") { didSet { UserDefaults.standard.set(alwaysOpen, forKey: "rjlove.radio-always-open") } }
    var screenVisible = false { didSet { UserDefaults.standard.set(screenVisible, forKey: "rjlove.radio-screen") } }
    @ObservationIgnored private var lastBackgroundUse = Date.distantPast
    private func touched() { if UIApplication.shared.applicationState != .active { lastBackgroundUse = .now } }
    /// Asked once each time the app comes to the front.
    func shouldOpenScreen() -> Bool {
        guard enabled, !screenVisible else { return false }
        let recent = audioActive || Date.now.timeIntervalSince(lastBackgroundUse) < 180
        lastBackgroundUse = .distantPast
        // The app opens in the chat. Only a transmission a moment ago, or the switch in the radio, brings the radio back.
        return alwaysOpen || recent
    }

    // MARK: Channel

    /// Must run on every launch, also in the background, so iOS can restore the channel.
    func launch() {
        guard enabled else { return }
        standBy()
        #if DEBUG
        if simulateColdStart() { return }
        #endif
        Task { await prepare() }
    }
    /// The category must be ready before iOS opens the microphone or the speaker for a channel; the default allows no recording.
    func standBy() {
        guard enabled, !ownsSession, !AudioSessionGate.recording, !EveningPlaylistService.shared.active, !ChatAudio.shared.sounding else { return }
        configureSession()
    }
    private func log(_ message: String) { DebugLogger.shared.log(message, category: "Funk") }
    /// Shown to the speaker when nobody heard it live.
    var notice: String?
    func notHeard() { notice = "Nicht live angekommen. Dein Lieblingsmensch bekommt eine Mitteilung und kann es anhören." }

    func setEnabled(_ value: Bool) async {
        error = nil
        enabled = value; UserDefaults.standard.set(value, forKey: "rjlove.radio-enabled")
        if value {
            guard await AVAudioApplication.requestRecordPermission() else {
                error = "Bitte erlaube RJ Love in den iPhone-Einstellungen das Mikrofon."
                enabled = false; UserDefaults.standard.set(false, forKey: "rjlove.radio-enabled"); phase = .off; return
            }
            await prepare()
        } else {
            stopTalking(); endListening()
            manager?.leaveChannel(channelUUID: Self.channel)
            joined = false; phase = .off
            server = try? await APIClient.saved()?.radio("leave", as: RadioState.self)
        }
    }

    /// Creates the manager once and joins again whenever the channel was lost.
    func prepare() async {
        #if DEBUG
        if previewing { return }
        #endif
        guard enabled, !preparing else { return }
        preparing = true; defer { preparing = false }
        if manager == nil {
            if !audioActive { phase = .connecting }
            do { manager = try await PTChannelManager.channelManager(delegate: self, restorationDelegate: self) }
            catch {
                phase = .unavailable
                self.error = "Der Dauerfunk ist auf diesem Gerät nicht verfügbar. Sprachnachrichten gehen weiterhin."
                DebugLogger.shared.log("Dauerfunk: " + error.localizedDescription, category: "Funk"); return
            }
        }
        if manager?.activeChannelUUID == Self.channel { joined = true; if phase == .connecting || !audioActive { phase = talkID != nil ? .talking : incoming != nil ? .listening : .ready } }
        else if UIApplication.shared.applicationState == .active {
            phase = .connecting
            manager?.requestJoinChannel(channelUUID: Self.channel, descriptor: Self.descriptor)
        }
        await refresh()
    }
    func refresh() async {
        #if DEBUG
        if previewing { return }
        #endif
        guard let api = APIClient.saved() else { return }
        server = try? await api.radioState()
        RadioVolume.shared.adopt(server?.volume)
        LiveActivityService.shared.radioChanged(activityState)
        // The server forgot this iPhone (new sign-in, restored backup): register again, or join anew for a fresh token.
        if enabled, joined, server?.joined == false {
            if let token { await register(token: token) }
            else if !rejoined, !audioActive, UIApplication.shared.applicationState == .active { rejoined = true; manager?.leaveChannel(channelUUID: Self.channel) }
        }
        if enabled, joined { try? await manager?.setServiceStatus(server == nil ? .unavailable : .ready, channelUUID: Self.channel) }
    }
    nonisolated static var descriptor: PTChannelDescriptor { PTChannelDescriptor(name: "RJ Love Funk", image: UIImage(named: "LaunchMark")) }

    @ObservationIgnored private var token: String?
    @ObservationIgnored private var rejoined = false
    private func register(token: String) async {
        self.token = token
        for attempt in 0..<4 {
            if let api = APIClient.saved(),
               let state = try? await api.radio("join", ["token": token, "environment": SigningProfile.current.pushEnvironment], as: RadioState.self) { server = state; return }
            try? await Task.sleep(for: .seconds(2 << attempt))
        }
        error = "Der Funkkanal konnte sich nicht beim Server anmelden."
    }

    // MARK: Talking

    func startTalking() {
        guard canTalk, capture == nil, !wantsToTalk else { return }
        guard incoming == nil else { error = "Gerade spricht " + (speaker ?? "dein Lieblingsmensch") + "."; Haptics.warning(); return }
        error = nil; notice = nil; discard = false; AudioSessionGate.settle(); wantsToTalk = true
        configureSession()
        manager?.requestBeginTransmitting(channelUUID: Self.channel)
    }
    func stopTalking(discarding: Bool = false) {
        discard = discard || discarding
        guard wantsToTalk || capture != nil else { return }
        wantsToTalk = false
        guard let capture, !closing else { if !closing { manager?.stopTransmitting(channelUUID: Self.channel) }; return }
        // Close the microphone, play the own closing tone, then hand the audio session back.
        closing = true; capture.closeMicrophone()
        let tone = discard ? nil : RadioTones.shared.buffer(.release)
        capture.play(tone, volume: toneVolume)
        Task {
            if let tone { try? await Task.sleep(for: .seconds(RadioTones.seconds(tone) + 0.05)) }
            manager?.stopTransmitting(channelUUID: Self.channel)
        }
    }
    @ObservationIgnored private var closing = false
    private var toneVolume: Float { WalkieService.shared.loud ? 1 : 0.5 }
    private func configureSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
    }
    private func began(byApp: Bool) {
        // Released before iOS had opened the microphone: stop right away.
        log("Sprechen beginnt" + (byApp ? "" : " über die Systemanzeige"))
        if byApp, !wantsToTalk { manager?.stopTransmitting(channelUUID: Self.channel); return }
        // Started from the system controls, possibly in a freshly launched app: nothing has chosen a category yet.
        if !byApp { configureSession() }
        // Whatever was still playing must let go of the speaker before the microphone opens.
        if incoming != nil { endListening(clearSystem: false) }
        capture?.stop(); capture = nil
        notice = nil; error = nil; AudioSessionGate.settle(); wantsToTalk = true; discard = false; closing = false; touched()
        let id = UUID().uuidString
        talkID = id; phase = .talking; seconds = 0; startAttempts = 0
        beginBackground()
        // Normally iOS releases the sound now and `activated` opens the microphone. If the channel still held the
        // sound from listening, no new release follows: then start after a moment, once the switch has settled.
        Task {
            try? await Task.sleep(for: .milliseconds(sessionActive ? 250 : 4000))
            guard talkID == id, capture == nil, startAttempts == 0 else { return }
            if sessionActive { startCapture() }
            else { log("iOS hat das Mikrofon nicht freigegeben"); error = "iOS hat das Mikrofon gerade nicht freigegeben. Versuche es gleich noch einmal."; stopTalking(discarding: true) }
        }
    }
    private func startCapture() {
        guard let id = talkID, capture == nil else { return }
        let recorder = RadioCapture()
        do { try recorder.start() }
        catch {
            // Right after a launch the microphone can need a moment, so try again while the button is held.
            guard startAttempts < 25 else {
                log("Mikrofon nicht verfügbar: " + error.localizedDescription)
                self.error = "Das Mikrofon ist gerade nicht verfügbar."; stopTalking(discarding: true); return
            }
            startAttempts += 1
            if startAttempts % 8 == 1 { configureSession() }
            Task { try? await Task.sleep(for: .milliseconds(120)); if talkID == id, sessionActive { startCapture() } }
            return
        }
        log("Mikrofon läuft")
        capture = recorder; error = nil
        recorder.play(RadioTones.shared.buffer(.press), volume: toneVolume)
        talkTask = Task { await stream(recorder, id: id) }
    }
    @ObservationIgnored private var startAttempts = 0
    private func stream(_ recorder: RadioCapture, id: String) async {
        guard let api = APIClient.saved() else { error = "Bitte zuerst anmelden."; stopTalking(discarding: true); return }
        var live = false
        struct Begin: Decodable { let live: Bool }
        // After a launch in the background the first connection may fail, so ask again while speaking.
        for attempt in 0..<4 {
            do { live = try await api.radio("begin", ["transmission_id": id], as: Begin.self).live; break }
            catch APIClientError.server(let status, let message) {
                if status == 409 { error = message; Haptics.warning(); stopTalking(discarding: true) }
                break
            } catch {
                log("Server beim Sprechen nicht erreicht: " + error.localizedDescription)
                guard attempt < 3, capture === recorder else { break }  // still delivered afterwards
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        delivering = live
        var index = 0, failures = 0, unsent = Data()
        while true {
            let running = capture === recorder
            seconds = recorder.duration; level = recorder.level
            if running, seconds >= WalkieService.maximumSeconds { stopTalking() }
            // Short pieces keep the delay low; a slow network automatically sends larger ones.
            // A piece that failed is sent again unchanged, so nothing is missing in the middle.
            if live, unsent.isEmpty { unsent = recorder.take() }
            if !unsent.isEmpty, failures < 5 {
                do {
                    _ = try await api.radio("audio", ["transmission_id": id, "index": index, "audio": unsent.base64EncodedString()], as: EmptyResponse.self)
                    index += 1; failures = 0; unsent = Data()
                } catch { failures += 1 }
            }
            if !running, unsent.isEmpty || failures >= 5 {
                if live, failures < 5 { unsent = recorder.take(); if !unsent.isEmpty { continue } }
                break
            }
            try? await Task.sleep(for: .milliseconds(160))
        }
        let dropped = discard || recorder.duration < 0.5
        _ = try? await api.radio("end", ["transmission_id": id, "discarded": dropped], as: EmptyResponse.self)
        delivering = false; level = 0
        guard let file = recorder.url else { endBackground(); return }
        if dropped { try? FileManager.default.removeItem(at: file) }
        else {
            // Give the other iPhone a moment to confirm it was heard live, then keep a copy in the history.
            if live { try? await Task.sleep(for: .seconds(2)) }
            await WalkieService.shared.store(file: file, id: id, duration: min(recorder.duration, WalkieService.maximumSeconds), api: api)
        }
        endBackground()
    }
    /// Sends a finished sound as if it had been spoken. No microphone and no channel of this iPhone is needed.
    func send(sound: AVAudioPCMBuffer) async -> Bool {
        guard let api = APIClient.saved() else { error = "Bitte zuerst anmelden."; return false }
        guard !audioActive, !sendingSound else { error = "Einen Moment, gerade läuft schon ein Funkspruch."; return false }
        sendingSound = true; defer { sendingSound = false }
        error = nil; notice = nil; beginBackground(); defer { endBackground() }
        let id = UUID().uuidString, length = Double(sound.frameLength) / sound.format.sampleRate
        struct Begin: Decodable { let live: Bool }
        do {
            let live = try await api.radio("begin", ["transmission_id": id], as: Begin.self).live
            if live {
                for (index, piece) in RadioCodec.pieces(of: sound).enumerated() {
                    let body: [String: Any] = ["transmission_id": id, "index": index, "audio": piece.base64EncodedString()]
                    do { _ = try await api.radio("audio", body, as: EmptyResponse.self) } catch { _ = try await api.radio("audio", body, as: EmptyResponse.self) }
                }
            }
            _ = try? await api.radio("end", ["transmission_id": id], as: EmptyResponse.self)
            Haptics.success()
            let file = try RadioSound.save(sound)
            Task {
                if live { try? await Task.sleep(for: .seconds(2)) }
                await WalkieService.shared.store(file: file, id: id, duration: max(0.4, length), api: api)
            }
            return true
        } catch { self.error = error.localizedDescription; Haptics.warning(); return false }
    }
    private(set) var sendingSound = false

    /// Sets how loud the other iPhone plays the radio.
    func setPartnerVolume(_ level: Double) async {
        guard let api = APIClient.saved() else { return }
        do { server = try await api.radio("volume", ["level": level], as: RadioState.self); Haptics.success() }
        catch { self.error = error.localizedDescription }
    }
    /// Reports the own choice, so the other person sees it.
    func shareVolume() async {
        guard let api = APIClient.saved() else { return }
        server = (try? await api.radio("volume", ["own": RadioVolume.shared.target, "locked": !RadioVolume.shared.partnerMayChange], as: RadioState.self)) ?? server
    }

    private func ended() {
        wantsToTalk = false; touched()
        if let capture, !closing, !discard, let tone = RadioTones.shared.buffer(.release) {
            // Released in the system controls: iOS closes the session right away, so this tone is best effort.
            capture.closeMicrophone(); capture.play(tone, volume: toneVolume)
            Task { try? await Task.sleep(for: .seconds(RadioTones.seconds(tone) + 0.05)); capture.stop() }
        } else { capture?.stop() }
        capture = nil; talkID = nil; closing = false
        phase = enabled ? (incoming == nil ? .ready : .listening) : .off
    }

    // MARK: Listening

    fileprivate func receive(_ transmission: String, from name: String) {
        guard incoming != transmission else { return }
        // A repeated wake for something that was already heard.
        guard !heard.contains(transmission) else { manager?.setActiveRemoteParticipant(nil, channelUUID: Self.channel); return }
        log("Funkspruch trifft ein")
        // iOS just woke the app for the radio: a good moment for a fresh position too.
        if UIApplication.shared.applicationState != .active { LocationService.shared.answerRequest(until: nil) }
        endListening(clearSystem: false)
        AudioSessionGate.settle()
        incoming = transmission  // from here on the session belongs to iOS
        WalkieService.shared.stopPlayback(clearQueue: true)
        speaker = name; phase = .listening; seconds = 0; touched()
        configureSession(); beginBackground()
        let player = RadioPlayback(); playback = player
        player.opening = RadioTones.shared.buffer(.incoming); player.closing = RadioTones.shared.buffer(.over)
        if sessionActive { activated() }
        listenTask = Task { await listen(transmission, player: player) }
    }
    private func listen(_ transmission: String, player: RadioPlayback) async {
        guard let api = APIClient.saved() else { endListening(); return }
        let began = Date.now
        var after = -1, failures = 0
        while !Task.isCancelled {
            do {
                let part = try await api.radioStream(transmission, after: after, wait: 5)
                failures = 0
                for chunk in part.chunks { if let data = Data(base64Encoded: chunk.audio) { player.append(data) }; after = chunk.index }
                level = player.level; seconds = Date.now.timeIntervalSince(began)
                if part.ended { break }
            } catch {
                failures += 1; if failures > 6 { break }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        guard !Task.isCancelled, incoming == transmission else { return }
        player.finish()
        // iOS hands over the audio session separately. Only audio that really played counts as heard.
        for _ in 0..<80 where !sessionActive { try? await Task.sleep(for: .milliseconds(100)) }
        log(sessionActive ? "Wiedergabe: \(after + 1) Teile" : "iOS hat den Ton nicht freigegeben")
        if sessionActive, after >= 0 {
            heard.insert(transmission)
            _ = try? await api.radio("heard", ["transmission_id": transmission], as: EmptyResponse.self)
            let limit = Date.now.addingTimeInterval(player.remaining + 3)
            while !Task.isCancelled, player.remaining > 0.05, Date.now < limit {
                level = min(1, player.level * .random(in: 0.7...1))
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        guard !Task.isCancelled, incoming == transmission else { return }
        endListening()
    }
    private func endListening(clearSystem: Bool = true) {
        guard incoming != nil else { return }
        listenTask?.cancel(); listenTask = nil
        if playback != nil { RadioVolume.shared.restore() }
        playback?.stop(); playback = nil; incoming = nil; speaker = nil; level = 0; touched()
        if clearSystem { manager?.setActiveRemoteParticipant(nil, channelUUID: Self.channel) }
        if phase == .listening { phase = enabled ? .ready : .off }
        endBackground()
    }
    @ObservationIgnored private var sessionActive = false

    private func beginBackground() {
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "rj-radio") { [weak self] in Task { @MainActor in self?.endBackground() } }
    }
    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background); background = .invalid
    }
    fileprivate func activated() {
        AudioSessionGate.settle(); sessionActive = true; log("Ton von iOS freigegeben")
        if talkID != nil { if let capture { capture.resume() } else { startCapture() } }
        else if let playback, let incoming { startPlayback(playback, transmission: incoming) }
    }
    private func startPlayback(_ player: RadioPlayback, transmission: String, attempt: Int = 0) {
        do {
            player.boost = RadioVolume.shared.raise()
            try player.activate(volume: WalkieService.shared.loud ? 1 : 0.6)
            // iOS needs a moment for its own volume; afterwards only the missing part is added.
            Task { try? await Task.sleep(for: .milliseconds(350)); if incoming == transmission { player.boost = RadioVolume.shared.boost() } }
        }
        catch {
            guard attempt < 12 else { log("Lautsprecher nicht verfügbar: " + error.localizedDescription); return }
            Task { try? await Task.sleep(for: .milliseconds(120)); if incoming == transmission, sessionActive { startPlayback(player, transmission: transmission, attempt: attempt + 1) } }
        }
    }
    fileprivate func deactivated() { sessionActive = false; log("Ton zurück an iOS") }
    fileprivate func didJoin() { joined = true; error = nil; if !audioActive { phase = .ready }; Task { await refresh() } }
    fileprivate func didLeave(byUser: Bool) {
        joined = false; endListening(clearSystem: false)
        // Leaving in the system controls is a decision; anything else reconnects on the next opening.
        if byUser { enabled = false; UserDefaults.standard.set(false, forKey: "rjlove.radio-enabled"); phase = .off
            Task { server = try? await APIClient.saved()?.radio("leave", as: RadioState.self) } }
        else { phase = enabled ? .connecting : .off; token = nil; if enabled { Task { await prepare() } } }
    }
    fileprivate func failed(_ message: String) { wantsToTalk = false; if capture == nil { phase = joined ? .ready : .connecting }; error = message; Haptics.warning() }
    /// Signing out ends the channel on this iPhone.
    func reset() async { if enabled { await setEnabled(false) }; heard = [] }

    #if DEBUG
    @ObservationIgnored private var previewing = false
    /// Plays the part of iOS in the simulator, where PushToTalk does not exist: a fresh launch only for the radio.
    private func simulateColdStart() -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        func activate() async {
            try? await Task.sleep(for: .milliseconds(700))
            do { try AVAudioSession.sharedInstance().setActive(true) } catch { log("SIM setActive: " + error.localizedDescription) }
            log("SIM Kategorie " + AVAudioSession.sharedInstance().category.rawValue)
            activated()
        }
        func write(_ text: String) { try? text.write(to: URL.documentsDirectory.appendingPathComponent("sim-radio.txt"), atomically: true, encoding: .utf8) }
        if let index = arguments.firstIndex(of: "--simulate-radio-receive"), index + 1 < arguments.count {
            joined = true
            receive(arguments[index + 1], from: "Test")
            Task {
                await activate(); var peak = 0.0, played = false
                let end = Date.now.addingTimeInterval(12)
                while Date.now < end, incoming != nil { peak = max(peak, level); played = played || (playback?.remaining ?? 0) > 0; try? await Task.sleep(for: .milliseconds(50)) }
                write("receive played=\(played) peak=\(peak) session=\(sessionActive) heard=\(heard.contains(arguments[index + 1])) finished=\(incoming == nil)")
            }
            return true
        }
        // The simulator never delivers silent pushes, so the answer to one is started here.
        if arguments.contains("--simulate-profile-refresh") { Task { try? await Task.sleep(for: .seconds(4)); await ProfileRefresh.answer(); write("refresh done") } }
        if arguments.contains("--simulate-radio-talk") {
            joined = true
            began(byApp: false)
            Task {
                // iOS may take the sound back and release it again while the button is held.
                await activate(); try? await Task.sleep(for: .seconds(2))
                if arguments.contains("--simulate-interruption") { deactivated(); await activate() }
                try? await Task.sleep(for: .seconds(2)); let time = capture?.duration ?? -1; let id = talkID ?? "-"; ended(); deactivated(); write("talk duration=\(time) id=\(id) error=\(error ?? "-")") }
            return true
        }
        return false
    }
    func preview(_ value: Phase) { previewing = true; enabled = value != .off; phase = value; joined = true; level = 0.6; seconds = 7; speaker = "Sonne"
        server = RadioState(joined: true, partnerJoined: true, pushReady: true, partnerQuiet: false) }
    #endif
}

/// PushToTalk calls back on the main queue. Handling it right there keeps the order and claims the audio session
/// before anything else in a freshly launched app can touch it.
private func onMain(_ work: @escaping @MainActor () -> Void) {
    if Thread.isMainThread { MainActor.assumeIsolated(work) } else { DispatchQueue.main.async { MainActor.assumeIsolated(work) } }
}

extension RadioService: PTChannelManagerDelegate, PTChannelRestorationDelegate {
    nonisolated func channelDescriptor(restoredChannelUUID channelUUID: UUID) -> PTChannelDescriptor { Self.descriptor }
    nonisolated func channelManager(_ channelManager: PTChannelManager, didJoinChannel channelUUID: UUID, reason: PTChannelJoinReason) { onMain { self.didJoin() } }
    nonisolated func channelManager(_ channelManager: PTChannelManager, didLeaveChannel channelUUID: UUID, reason: PTChannelLeaveReason) {
        onMain { self.didLeave(byUser: reason == .userRequest) }
    }
    nonisolated func channelManager(_ channelManager: PTChannelManager, channelUUID: UUID, didBeginTransmittingFrom source: PTChannelTransmitRequestSource) {
        onMain { if self.manager == nil { self.manager = channelManager }; self.began(byApp: source == .developerRequest) }
    }
    nonisolated func channelManager(_ channelManager: PTChannelManager, channelUUID: UUID, didEndTransmittingFrom source: PTChannelTransmitRequestSource) { onMain { self.ended() } }
    nonisolated func channelManager(_ channelManager: PTChannelManager, receivedEphemeralPushToken pushToken: Data) {
        let token = pushToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in await self.register(token: token) }
    }
    /// iOS requires an immediate answer: who is speaking, or leave the channel.
    nonisolated func incomingPushResult(channelManager: PTChannelManager, channelUUID: UUID, pushPayload: [String: Any]) -> PTPushResult {
        // Before the first unlock after a restart the setting cannot be read yet; that is no reason to leave.
        if let on = UserDefaults.standard.object(forKey: "rjlove.radio-enabled") as? Bool, !on { return .leaveChannel }
        let name = pushPayload["activeSpeaker"] as? String ?? "Funk"
        let transmission = pushPayload["transmission"] as? String
        let volume = pushPayload["volume"] as? Double
        onMain {
            RadioVolume.shared.adopt(volume)
            if self.manager == nil { self.manager = channelManager }
            if let transmission { self.receive(transmission, from: name) }
            else { channelManager.setActiveRemoteParticipant(nil, channelUUID: channelUUID) }
        }
        return .activeRemoteParticipant(PTParticipant(name: name, image: nil))
    }
    nonisolated func channelManager(_ channelManager: PTChannelManager, didActivate audioSession: AVAudioSession) { onMain { self.activated() } }
    nonisolated func channelManager(_ channelManager: PTChannelManager, didDeactivate audioSession: AVAudioSession) { onMain { self.deactivated() } }
    nonisolated func channelManager(_ channelManager: PTChannelManager, failedToJoinChannel channelUUID: UUID, error: Error) {
        let busy = (error as? PTChannelError)?.code == .channelLimitReached
        Task { @MainActor in self.failed(busy ? "Eine andere Funk-App nutzt gerade den Kanal. Beende sie dort und versuche es erneut." : "Der Funkkanal konnte nicht geöffnet werden.") }
    }
    nonisolated func channelManager(_ channelManager: PTChannelManager, failedToBeginTransmittingInChannel channelUUID: UUID, error: Error) {
        let call = (error as? PTChannelError)?.code == .callActive
        Task { @MainActor in self.failed(call ? "Während eines Anrufs kannst du nicht funken." : "Sprechen ist gerade nicht möglich.") }
    }
    nonisolated func channelManager(_ channelManager: PTChannelManager, failedToStopTransmittingInChannel channelUUID: UUID, error: Error) { onMain { self.ended() } }
}
