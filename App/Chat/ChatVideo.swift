import AVKit
import Network
import SwiftUI

/// Above this size a video is always streamed and never kept as a copy on this iPhone.
@MainActor enum VideoStreaming {
    static let key = "rjlove.video-stream-limit-mb"
    static let steps = [10, 30, 60, 100, 200]
    static var limitMB: Int { let value = UserDefaults.standard.integer(forKey: key); return value > 0 ? value : 30 }
    static func streams(_ bytes: Double?) -> Bool { (bytes ?? .infinity) > Double(limitMB) * 1_048_576 }
}

/// One video of the chat: starts from the stream at once, survives weak reception and goes on where it was.
@MainActor @Observable final class ChatVideoModel {
    private(set) var player: AVPlayer?
    /// The first picture is really on the screen; until then the preview stays in front, so nothing flashes black.
    var visible = false
    private(set) var waiting = false
    private(set) var weak = false
    private(set) var error: String?
    @ObservationIgnored private let owner = UUID()
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var opening = false
    @ObservationIgnored private var item: ChatAttachment?
    @ObservationIgnored private var api: APIClient?
    @ObservationIgnored private var position = CMTime.zero
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var floating = false

    func start(_ item: ChatAttachment, api: APIClient) async {
        self.item = item; self.api = api
        if player != nil { return }
        tries = 0; await open(playing: true)
    }
    private func open(playing: Bool) async {
        guard !opening, let item, let api else { return }
        opening = true; defer { opening = false }
        error = nil; waiting = true
        do {
            let url: URL = if let stored = ChatMedia.shared.stored(item) { stored } else { try await api.playbackURL(assetID: item.assetID) }
            guard !Task.isCancelled, self.item == item else { return }
            ChatAudio.shared.stop()
            let content = AVPlayerItem(url: url)
            // Starts with little and fetches the rest while playing.
            content.canUseNetworkResourcesForLiveStreamingWhilePaused = true
            let next = player ?? AVPlayer()
            next.automaticallyWaitsToMinimizeStalling = true; next.audiovisualBackgroundPlaybackPolicy = .automatic
            next.replaceCurrentItem(with: content)
            if position.seconds > 0.3 { await next.seek(to: position, toleranceBefore: CMTime(seconds: 1, preferredTimescale: 600), toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)) }
            try MomentVideoAudio.shared.activate(next, owner: owner)
            player = next; if playing { next.play() }
            follow()
        } catch { if !Task.isCancelled { await stumble(error) } }
    }
    private func follow() {
        watch?.cancel()
        watch = Task { [weak self] in
            var stalled = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, let player = self.player, let content = player.currentItem else { return }
                if content.status == .failed { let reason = content.error ?? MediaError.unreadable; await self.stumble(reason); return }
                let time = player.currentTime(); if content.status == .readyToPlay, time.seconds > 0.3 { self.position = time }
                let holding = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                stalled = holding ? stalled + 0.25 : 0
                if !holding, player.timeControlStatus == .playing { self.tries = 0 }
                if self.waiting != (stalled > 0.4) { withAnimation(.smooth(duration: 0.2)) { self.waiting = stalled > 0.4 } }
                if self.weak != (stalled > 5) { withAnimation(.smooth(duration: 0.2)) { self.weak = stalled > 5 } }
                // Nothing for a long time: the old connection may be dead. A new one goes on at the same place.
                if stalled > 20 { await self.stumble(URLError(.timedOut)); return }
            }
        }
    }
    /// Reception lost or the link expired: a few new tries at the same second before anybody has to do something.
    private func stumble(_ reason: Error) async {
        tries += 1
        guard tries <= 5 else { waiting = false; weak = false; error = reason is URLError || (reason as NSError).domain == NSURLErrorDomain ? "Der Empfang reicht gerade nicht. Das Video geht dort weiter, wo du warst." : reason.localizedDescription; return }
        withAnimation { waiting = true; weak = tries > 1 }
        let turn = tries
        watch?.cancel(); watch = Task { [weak self] in
            try? await Task.sleep(for: .seconds([0.4, 1.5, 3, 6, 10][turn - 1])); guard !Task.isCancelled else { return }
            Task { await self?.open(playing: true) }  // not cancelled together with the watching
        }
    }
    func retry() { tries = 0; Task { await open(playing: true) } }
    func pause() { if !floating { player?.pause() } }
    func floats(_ on: Bool) { floating = on }
    func stop() {
        guard !floating else { return }
        watch?.cancel(); watch = nil; if let player { player.pause(); player.replaceCurrentItem(with: nil); MomentVideoAudio.shared.release(owner: owner) }
        player = nil; item = nil; visible = false; waiting = false; weak = false; error = nil; position = .zero
    }
}

/// The player of iOS with its own controls, loading bar and picture in picture.
struct ChatVideoPlayer: UIViewControllerRepresentable {
    let model: ChatVideoModel
    let player: AVPlayer
    /// Keeps a small floating window alive after its page was closed.
    @MainActor private static var floating: (AVPlayerViewController, ChatVideoModel)?
    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let view = AVPlayerViewController(); view.player = player; view.delegate = context.coordinator; view.view.backgroundColor = .clear
        view.allowsPictureInPicturePlayback = true; view.canStartPictureInPictureAutomaticallyFromInline = true; view.videoGravity = .resizeAspect
        context.coordinator.watch = view.observe(\.isReadyForDisplay, options: [.initial, .new]) { view, _ in Task { @MainActor in if view.isReadyForDisplay { withAnimation(.easeOut(duration: 0.2)) { model.visible = true } } } }
        return view
    }
    func updateUIViewController(_ view: AVPlayerViewController, context: Context) { if view.player !== player { view.player = player } }
    @MainActor final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        let model: ChatVideoModel
        var watch: NSKeyValueObservation?
        init(_ model: ChatVideoModel) { self.model = model }
        func playerViewControllerWillStartPictureInPicture(_ view: AVPlayerViewController) { model.floats(true); ChatVideoPlayer.floating = (view, model) }
        func playerViewControllerDidStopPictureInPicture(_ view: AVPlayerViewController) {
            model.floats(false); ChatVideoPlayer.floating = nil
            if view.viewIfLoaded?.window == nil { model.stop() }  // its page is long gone
        }
        func playerViewController(_ view: AVPlayerViewController, failedToStartPictureInPictureWithError error: Error) { model.floats(false); ChatVideoPlayer.floating = nil }
        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ view: AVPlayerViewController) -> Bool { false }
        func playerViewController(_ view: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { done(view.viewIfLoaded?.window != nil) }
    }
}
struct ChatVideoView: View {
    let item: ChatAttachment
    let message: ChatMessage
    let active: Bool
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var model = ChatVideoModel()
    var body: some View {
        ZStack {
            if let player = model.player { ChatVideoPlayer(model: model, player: player) }
            if !model.visible { ChatThumb(item: item, message: message, fit: true).allowsHitTesting(false).transition(.opacity) }
            if let error = model.error { VStack(spacing: 14) { Image(systemName: "wifi.exclamationmark").font(.largeTitle); Text(error).multilineTextAlignment(.center); Button("Weiter versuchen") { model.retry() }.buttonStyle(.glassProminent) }.foregroundStyle(.white).padding(26).background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 26, style: .continuous)).padding(24) }
            else if model.waiting || !model.visible {
                VStack(spacing: 12) { ProgressView().tint(.white).controlSize(.large); if model.weak { Text("Schwacher Empfang. Es geht gleich weiter …").font(.footnote.weight(.medium)).foregroundStyle(.white) } }.padding(20).background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 24, style: .continuous)).allowsHitTesting(false).transition(.opacity)
            }
        }
        .task(id: active) { if active { await model.start(item, api: app.api) } else { model.stop() } }
        .onDisappear { model.stop() }
        .onChange(of: phase) { _, value in if value == .background { Task { try? await Task.sleep(for: .milliseconds(600)); if UIApplication.shared.applicationState == .background { model.pause() } } } }
    }
}
