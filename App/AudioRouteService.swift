import AVFoundation
import MediaPlayer
import SwiftUI

/// Watches where the sound goes and, if wanted, what Apple Music plays.
@MainActor @Observable final class AudioRouteService {
    static let shared = AudioRouteService()
    private(set) var route = AudioPresence(kind: "speaker")
    private(set) var music: MusicPresence?
    var share: Bool { didSet { UserDefaults.standard.set(share, forKey: "rjlove.share-audio"); changed?() } }
    /// Off until somebody turns it on: iOS then asks for the media library.
    var shareMusic: Bool { didSet { UserDefaults.standard.set(shareMusic, forKey: "rjlove.share-music"); shareMusic ? startMusic(ask: true) : stopMusic(); changed?() } }
    private(set) var musicDenied = false
    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var volume: NSKeyValueObservation?
    @ObservationIgnored private var since: Date?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var listening = false

    private init() {
        share = UserDefaults.standard.object(forKey: "rjlove.share-audio") as? Bool ?? true
        shareMusic = UserDefaults.standard.bool(forKey: "rjlove.share-music")
    }
    func reloadPreferences() {
        let audio = UserDefaults.standard.object(forKey: "rjlove.share-audio") as? Bool ?? true, songs = UserDefaults.standard.bool(forKey: "rjlove.share-music")
        if audio != share { share = audio }; if songs != shareMusic { shareMusic = songs }
    }
    func start() {
        guard !started else { return }
        started = true; refresh(); if shareMusic { startMusic(ask: false) }
        for name in [AVAudioSession.routeChangeNotification, AVAudioSession.silenceSecondaryAudioHintNotification, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in AudioRouteService.shared.refresh() } }
        }
        volume = AVAudioSession.sharedInstance().observe(\.outputVolume) { _, _ in Task { @MainActor in AudioRouteService.shared.refresh() } }
    }
    /// iOS names the kind of connection and the device's own name, nothing more. AirPods that were renamed to
    /// something entirely different therefore appear as "Bluetooth-Gerät" with that name.
    static func classify(_ port: AVAudioSession.Port, _ name: String) -> String {
        let text = name.lowercased()
        switch port {
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
            if text.contains("airpods") { return text.contains("max") ? "airpods_max" : text.contains("pro") ? "airpods_pro" : "airpods" }
            if text.contains("beats") || text.contains("powerbeats") { return "beats" }
            if port == .bluetoothLE && (text.contains("hör") || text.contains("hearing")) { return "hearing" }
            return "bluetooth"
        case .headphones, .usbAudio, .lineOut: return "wired"
        case .carAudio: return "car"
        case .airPlay, .HDMI: return "airplay"
        default: return "speaker"
        }
    }
    func refresh() {
        let session = AVAudioSession.sharedInstance(), output = session.currentRoute.outputs.first
        var next = AudioPresence(kind: output.map { Self.classify($0.portType, $0.portName) } ?? "speaker")
        if next.kind != "speaker" { next.name = output?.portName }
        if next.kind != route.kind || next.name != route.name || since == nil { since = .now }
        next.since = since?.rjISO8601
        next.volume = (Double(session.outputVolume) * 20).rounded() / 20
        next.playing = session.isOtherAudioPlaying
        next.limit = RadioVolume.shared.bluetoothLimit; next.limitOn = RadioVolume.shared.limitsBluetooth
        if shareMusic { readMusic() }
        guard next != route else { return }
        route = next; report()
    }
    /// The volume buttons fire many times in a row; the other iPhone only needs the result.
    private func report() { pending?.cancel(); pending = Task { try? await Task.sleep(for: .seconds(1.2)); if !Task.isCancelled { changed?() } } }

    private func startMusic(ask: Bool) {
        if MPMediaLibrary.authorizationStatus() == .notDetermined {
            guard ask else { return }
            MPMediaLibrary.requestAuthorization { _ in Task { @MainActor in self.startMusic(ask: false) } }; return
        }
        musicDenied = MPMediaLibrary.authorizationStatus() != .authorized
        guard !musicDenied, !listening else { return }
        listening = true
        let player = MPMusicPlayerController.systemMusicPlayer; player.beginGeneratingPlaybackNotifications()
        for name in [NSNotification.Name.MPMusicPlayerControllerNowPlayingItemDidChange, .MPMusicPlayerControllerPlaybackStateDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: player, queue: .main) { _ in Task { @MainActor in AudioRouteService.shared.readMusic(); AudioRouteService.shared.report() } }
        }
        readMusic(); report()
    }
    private func stopMusic() { music = nil }
    /// Only Apple Music tells other apps what is playing. Spotify and the rest stay "Musik läuft".
    private func readMusic() {
        guard shareMusic, listening else { music = nil; return }
        let player = MPMusicPlayerController.systemMusicPlayer
        guard player.playbackState == .playing, let item = player.nowPlayingItem, let title = item.title, !title.isEmpty else { music = nil; return }
        music = MusicPresence(title: title, artist: item.artist, album: item.albumTitle, source: "Apple Music")
    }
}
