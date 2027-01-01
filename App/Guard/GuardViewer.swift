import AVFoundation
import SwiftUI
import UIKit

@MainActor @Observable final class GuardCenter {
    static let shared = GuardCenter()
    var open: ChatMessage?
}
struct GuardHost: ViewModifier {
    @State private var center = GuardCenter.shared
    func body(content: Content) -> some View { content.fullScreenCover(item: $center.open) { GuardViewer(message: $0) } }
}

/// Shows a protected picture or video, and only while nothing speaks against it. Everything stays in memory.
struct GuardViewer: View {
    let message: ChatMessage
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var eye = GuardEye()
    @State private var picture: UIImage?
    @State private var film: GuardFilm?
    @State private var problem: String?
    @State private var loading = false
    @State private var captured = false
    @State private var shot = false
    @State private var away = false
    @State private var gone = false
    private var guarded: ChatGuarded { message.payload.guarded ?? ChatGuarded(mode: "always", kind: "image") }
    private var mine: Bool { message.ownerID == app.me?.id }
    private var visible: Bool { eye.clear && !captured && !shot && !away && phase == .active && problem == nil && (picture != nil || film != nil) }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            GuardCanvas(picture: picture, player: film?.player, shown: visible, failed: { problem = "Dieses iPhone kann das Bild gerade nicht sicher schützen. Deshalb bleibt es zu." }).ignoresSafeArea().opacity(visible ? 1 : 0).accessibilityHidden(true)
            if !visible { reason.transition(.identity) }
        }
        .background { CaptureProbe { captured = $0; if $0 { report() } }.frame(width: 1, height: 1).allowsHitTesting(false) }
        .overlay(alignment: .top) {
            HStack {
                Button("Schließen", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 46, height: 46).glassEffect(.regular.interactive(), in: Circle()).accessibilityIdentifier("guard-close")
                Spacer()
                Label(guarded.once ? "Einmal ansehen" : "Geschützt", systemImage: "lock.fill").font(.subheadline.weight(.semibold)).padding(.horizontal, 15).padding(.vertical, 11).glassEffect(.regular, in: Capsule())
            }.padding(.horizontal, 18).padding(.top, 6)
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).statusBarHidden()
        .task { await eye.start() }
        // On its own: a short look away must not break off the only download there is.
        .onChange(of: eye.clear && !captured && !away, initial: true) { _, free in if free { Task { await load() } } }
        .onChange(of: visible) { _, now in now ? film?.play() : film?.pause() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in away = true }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in away = false }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in dismiss() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
            shot = true; report(); Task { try? await Task.sleep(for: .seconds(2)); shot = false }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; end() }
        .accessibilityIdentifier("guard-viewer")
    }

    @ViewBuilder private var reason: some View {
        let words = explanation
        VStack(spacing: 16) {
            if loading, eye.clear, problem == nil { ProgressView().controlSize(.large).tint(.white) } else { Image(systemName: words.symbol).font(.system(size: 52, weight: .medium)).symbolRenderingMode(.hierarchical) }
            Text(words.title).font(.title3.weight(.bold))
            Text(words.text).font(.subheadline).foregroundStyle(.white.opacity(0.7))
            if eye.sight == .denied, problem == nil { Button("Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }.buttonStyle(.glassProminent) }
        }.multilineTextAlignment(.center).padding(36).frame(maxWidth: 420).accessibilityElement(children: .combine).accessibilityIdentifier("guard-reason")
    }
    private var explanation: (symbol: String, title: String, text: String) {
        if let problem { return ("lock.slash.fill", "Nicht zu sehen", problem) }
        if captured { return ("rectangle.dashed.badge.record", "Der Bildschirm wird übertragen", "Beende die Aufnahme oder Synchronisierung, dann geht es weiter.") }
        if shot { return ("camera.metering.none", "Kein Bildschirmfoto", "Darauf ist nichts zu sehen, und dein Gegenüber erfährt davon.") }
        if loading, eye.clear { return ("lock.fill", "Wird geladen …", "Es bleibt nur im Arbeitsspeicher.") }
        return switch eye.sight {
        case .starting: ("faceid", "Einen Moment", "Schau ruhig aufs iPhone. Die Frontkamera prüft nur hier auf dem Gerät und speichert nichts.")
        case .clear: ("lock.fill", "Gleich da", "")
        case .nobody: ("person.crop.circle.badge.questionmark", "Kein Gesicht zu sehen", "Halte das iPhone so, dass die Frontkamera dich sieht.")
        case .several: ("person.2.slash.fill", "Nur für dich", "Es ist mehr als eine Person im Bild.")
        case .device: ("iphone.slash", "Da ist etwas im Bild", "Ein Handy, eine Kamera oder etwas vor deinem Gesicht. Sobald es weg ist, geht es weiter.")
        case .far: ("arrow.down.forward.and.arrow.up.backward", "Komm näher", "Halte das iPhone nah vor dein Gesicht, etwa eine Unterarmlänge.")
        case .flat: ("faceid", "Kein echtes Gesicht erkannt", "Schau direkt aufs iPhone. Fotos und Bildschirme zählen nicht.")
        case .blind: ("eye.slash.fill", "Die Kamera sieht nichts", "Vielleicht ist sie verdeckt oder es ist zu dunkel.")
        case .denied: ("video.slash.fill", "Ohne Kamera geht es nicht", "Zum Ansehen muss die Frontkamera mitschauen. Erlaube RJ Love die Kamera in den Einstellungen.")
        case .unavailable: ("video.slash.fill", "Keine Kamera verfügbar", "Zum Ansehen muss die Frontkamera mitschauen.")
        }
    }

    /// Only now does it leave the server: the camera is running and sees one person.
    private func load() async {
        guard picture == nil, film == nil, !loading, problem == nil else { return }
        loading = true; defer { loading = false }
        struct Grant: Decodable { let grant: String }
        do {
            let given = try await app.api.chatPost("/messages/\(message.id)/guard", ["action": "open"], as: Grant.self)
            var request = try app.api.request(path: "/v1/chat/messages/\(message.id)/guarded", method: "GET"); request.setValue(given.grant, forHTTPHeaderField: "X-RJ-Guard"); request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData; request.timeoutInterval = 110
            // Without any cache: not a single byte reaches the storage of this iPhone.
            let setup = URLSessionConfiguration.ephemeral; setup.urlCache = nil; let session = URLSession(configuration: setup); defer { session.finishTasksAndInvalidate() }
            let (data, answer) = try await session.data(for: request)
            guard let http = answer as? HTTPURLResponse, http.statusCode == 200 else { throw APIClientError.server(status: (answer as? HTTPURLResponse)?.statusCode ?? 0, message: "Das Bild ist nicht mehr da.") }
            guard !gone else { finish(); return }
            if guarded.kind == "video" { film = GuardFilm(data, type: http.mimeType ?? "video/mp4"); AudioSessionGate.settle(); if !AudioSessionGate.recording { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); try? AVAudioSession.sharedInstance().setActive(true) }; if visible { film?.play() } }
            else {
                guard let image = await Task.detached(operation: { UIImage(data: data)?.preparingForDisplay() }).value else { problem = "Dieses Bild lässt sich nicht öffnen."; return }
                guard !gone else { finish(); return }; picture = image
            }
        } catch is CancellationError {} catch let error as URLError where error.code == .cancelled {} catch { problem = error.localizedDescription }
    }
    private func report() { guard !mine else { return }; Task { _ = try? await app.api.chatPost("/messages/\(message.id)/guard", ["action": "captured"], as: EmptyResponse.self) } }
    private func end() {
        guard !gone else { return }
        let seen = picture != nil || film != nil
        gone = true; eye.stop(); film?.stop(); film = nil; picture = nil; if guarded.kind == "video" { AudioSessionGate.release() }
        if seen { finish() }
    }
    /// "Einmal" ends here: the server deletes the file now. If this never arrives, it does so by itself a little later.
    private func finish() {
        guard !mine else { return }
        let api = app.api, id = message.id, time = UIApplication.shared.beginBackgroundTask(withName: "Geschütztes Bild löschen")
        Task { for _ in 0..<3 { if (try? await api.chatPost("/messages/\(id)/guard", ["action": "close"], as: EmptyResponse.self)) != nil { break }; try? await Task.sleep(for: .seconds(1)) }; UIApplication.shared.endBackgroundTask(time) }
    }
}

/// A video that exists only in memory. AVPlayer asks for its pieces here instead of reading a file.
@MainActor final class GuardFilm {
    let player: AVPlayer
    private let source: Source
    private var loop: NSObjectProtocol?
    final class Source: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
        let data: Data, type: String
        init(_ data: Data, type: String) { self.data = data; self.type = type }
        func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
            if let info = request.contentInformationRequest { info.contentType = type == "video/quicktime" ? AVFileType.mov.rawValue : AVFileType.mp4.rawValue; info.contentLength = Int64(data.count); info.isByteRangeAccessSupported = true }
            if let wanted = request.dataRequest {
                let from = Int(wanted.currentOffset), to = wanted.requestsAllDataToEndOfResource ? data.count : min(data.count, Int(wanted.requestedOffset) + wanted.requestedLength)
                if from < to { wanted.respond(with: data.subdata(in: from..<to)) }
            }
            request.finishLoading(); return true
        }
    }
    init(_ data: Data, type: String) {
        source = Source(data, type: type)
        let asset = AVURLAsset(url: URL(string: "rjguard://film")!); asset.resourceLoader.setDelegate(source, queue: DispatchQueue(label: "rjlove.guard-film"))
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset)); player.allowsExternalPlayback = false; player.actionAtItemEnd = .none
        loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem, queue: .main) { [weak player] _ in player?.seek(to: .zero) }
    }
    func play() { player.play() }
    func pause() { player.pause() }
    func stop() { player.pause(); player.replaceCurrentItem(with: nil); if let loop { NotificationCenter.default.removeObserver(loop) }; loop = nil }
}

/// The picture lies in the layer iOS keeps out of every screenshot, recording and mirrored screen: the one for passwords.
/// If a future iOS no longer has it, nothing is shown at all.
private struct GuardCanvas: UIViewRepresentable {
    let picture: UIImage?
    let player: AVPlayer?
    let shown: Bool
    let failed: () -> Void
    final class Film: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self }; var film: AVPlayerLayer { layer as! AVPlayerLayer } }
    final class Host: UIView {
        let field = UITextField(), image = UIImageView(), film = Film()
        private(set) var canvas: UIView?
        override init(frame: CGRect) {
            super.init(frame: frame); backgroundColor = .clear; isUserInteractionEnabled = false
            field.isSecureTextEntry = true; field.isUserInteractionEnabled = false
            guard let safe = field.subviews.first(where: { String(describing: type(of: $0)).contains("Canvas") }) else { return }
            canvas = safe; safe.subviews.forEach { $0.removeFromSuperview() }; safe.isUserInteractionEnabled = false; addSubview(safe)
            image.contentMode = .scaleAspectFit; film.film.videoGravity = .resizeAspect; safe.addSubview(film); safe.addSubview(image)
        }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { super.layoutSubviews(); canvas?.frame = bounds; image.frame = bounds; film.frame = bounds }
    }
    func makeUIView(context: Context) -> Host { let host = Host(); if host.canvas == nil { Task { @MainActor in failed() } }; return host }
    func updateUIView(_ host: Host, context: Context) {
        guard host.canvas != nil else { return }
        host.image.image = shown ? picture : nil; host.image.isHidden = !shown; host.film.isHidden = !shown; if host.film.film.player !== player { host.film.film.player = player }
    }
}
/// Recording, AirPlay and screen mirroring, as iOS reports it for this window.
private struct CaptureProbe: UIViewRepresentable {
    let changed: (Bool) -> Void
    final class Probe: UIView {
        var changed: ((Bool) -> Void)?
        override init(frame: CGRect) { super.init(frame: frame); registerForTraitChanges([UITraitSceneCaptureState.self]) { (view: Probe, _: UITraitCollection) in view.tell() } }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() { super.didMoveToWindow(); tell() }
        private func tell() { let now = traitCollection.sceneCaptureState != .inactive && window != nil; DispatchQueue.main.async { [weak self] in self?.changed?(now) } }
    }
    func makeUIView(context: Context) -> Probe { let probe = Probe(); probe.changed = changed; return probe }
    func updateUIView(_ probe: Probe, context: Context) { probe.changed = changed }
}

/// What stands in the chat instead of the picture. There is never a preview, not even a blurred one.
struct ChatGuardCard: View {
    let message: ChatMessage
    let guarded: ChatGuarded
    let mine: Bool
    let theme: ChatTheme
    let sending: Bool
    private var state: ChatGuardState? { message.guardState }
    private var gone: Bool { state?.goneAt != nil || guarded.once && state?.openedAt != nil }
    private var openable: Bool { !sending && !gone && !(mine && guarded.once) }
    private var line: String {
        func time(_ text: String?) -> String { text.flatMap(ChatClock.date).map { " " + $0.formatted(date: .omitted, time: .shortened) } ?? "" }
        if gone { return (mine ? "Angesehen" : "Von dir angesehen") + time(state?.openedAt) + " · gelöscht" }
        if mine, state?.openedAt != nil { return "Angesehen" + time(state?.openedAt) }
        return guarded.once ? (mine ? "Einmal ansehen" : "Einmal ansehen · tippen") : mine ? "Immer ansehen, geschützt" : "Geschützt · tippen"
    }
    var body: some View {
        let ink: Color = mine ? theme.ink : .primary
        Button { GuardCenter.shared.open = message } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: gone ? "checkmark" : guarded.once ? "1.circle" : "lock.fill").font(.system(size: gone || !guarded.once ? 18 : 24, weight: .semibold)).frame(width: 42, height: 42).background(ink.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guarded.kind == "video" ? "Geschütztes Video" : "Geschütztes Foto").font(.body.weight(.semibold))
                        Text(line + (guarded.kind == "video" && !gone ? guarded.duration.map { " · " + CallText.clock($0) } ?? "" : "")).font(.footnote).opacity(0.75)
                    }.multilineTextAlignment(.leading)
                }
                if let tried = state?.captures, tried > 0, mine { Label(tried == 1 ? "1 Aufnahmeversuch, nichts zu sehen" : "\(tried) Aufnahmeversuche, nichts zu sehen", systemImage: "camera.metering.none").font(.caption.weight(.medium)).opacity(0.85) }
            }.foregroundStyle(ink.opacity(gone ? 0.7 : 1)).padding(.horizontal, 13).padding(.vertical, 10).background { if mine { BubbleShape(mine: true).fill(theme.gradient) } else { BubbleShape(mine: false).fill(Color.chatTheirs) } }.contentShape(BubbleShape(mine: mine))
        }.buttonStyle(.plain).allowsHitTesting(openable).accessibilityIdentifier("chat-guarded")
    }
}
