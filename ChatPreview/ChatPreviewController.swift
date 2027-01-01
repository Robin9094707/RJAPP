import AVFoundation
import ImageIO
import SwiftUI
import UserNotifications
import UserNotificationsUI

/// Holding a chat notification shows the end of the conversation, and voice messages play right there, also on the Lock Screen.
final class ChatPreviewController: UIViewController, UNNotificationContentExtension {
    private let model = PreviewModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: PreviewList(model: model) { [weak self] height in
            guard let self else { return }
            // iOS opens the keyboard for the answer at once. Anything taller than this would hide the newest message behind it.
            let room = (view.window?.windowScene?.screen.bounds.height ?? 800) * 0.32, height = min(room, max(70, height))
            guard abs(preferredContentSize.height - height) > 1 else { return }
            preferredContentSize = CGSize(width: view.bounds.width, height: height)
        })
        host.view.backgroundColor = .clear; host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host); view.addSubview(host.view); host.didMove(toParent: self)
        NSLayoutConstraint.activate([host.view.topAnchor.constraint(equalTo: view.topAnchor), host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor), host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor), host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
    }
    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        model.show(words: content.body.isEmpty ? content.title : content.body)
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); model.stop() }
}

@MainActor @Observable final class PreviewModel: NSObject, AVAudioPlayerDelegate {
    private(set) var messages: [ChatMessage] = []
    private(set) var theme = ChatTheme()
    /// What the notification itself says, until the conversation is there or when it cannot be reached.
    private(set) var words = ""
    private(set) var loading = true
    private(set) var playing: String?
    private(set) var fetching: String?
    private(set) var share = 0.0
    private(set) var problem: String?
    @ObservationIgnored private(set) var me = ""
    @ObservationIgnored private var transport: ChatTransport?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var asked = 0

    func show(words: String) {
        self.words = words
        let account = ChatAccess.load(); me = account?.userID ?? ""; transport = ChatTransport(account)
        asked += 1; let run = asked
        Task {
            defer { if run == asked { loading = false } }
            guard let transport, let page = try? await transport.recent(14), run == asked else { return }
            var look = ChatTheme()
            if let theirs = page.theme { look.theme = theirs.theme ?? look.theme; look.bubble = theirs.bubble; look.bubble2 = theirs.bubble2 }
            let shown = page.messages.filter { !$0.deleted }
            // Locked: only what the notifications tell anyway, never the older conversation.
            messages = Self.unlocked ? shown : shown.filter { $0.ownerID != me && $0.readAt == nil }
            theme = look
        }
    }
    /// The app keeps a small file that iOS only opens while the iPhone is unlocked.
    private static var unlocked: Bool {
        guard let file = ChatAccess.unlockedMark, FileManager.default.fileExists(atPath: file.path) else { return false }
        return (try? Data(contentsOf: file)) != nil
    }
    func picture(_ item: ChatAttachment) async -> UIImage? {
        guard let transport else { return nil }
        var data = try? await transport.asset(item.assetID, small: true)
        // Without a small picture on the server only an original that is small itself; an extension has little memory.
        if data == nil, item.kind != .video, (item.size ?? 0) < 6_000_000 { data = try? await transport.asset(item.assetID) }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 600] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    // MARK: Voice

    func toggle(_ message: ChatMessage, _ item: ChatAttachment) {
        let id = item.assetID
        if playing == id, let player {
            if player.isPlaying { player.pause(); clock?.cancel(); playing = nil; report(message, item) } else { player.play() }
            return
        }
        if let player, loaded == id { start(player, message, item); return }
        stop(); problem = nil; fetching = id
        Task {
            defer { if fetching == id { fetching = nil } }
            do {
                guard let transport else { throw ChatSendError.signedOut }
                let data = try await transport.asset(id)
                guard fetching == id else { return }
                let next = try AVAudioPlayer(data: data); next.delegate = self
                loaded = id; player = next; start(next, message, item)
            } catch { problem = "Die Aufnahme lässt sich gerade nicht abspielen." }
        }
    }
    @ObservationIgnored private var loaded: String?
    @ObservationIgnored private var finished: (() -> Void)?
    private func start(_ player: AVAudioPlayer, _ message: ChatMessage, _ item: ChatAttachment) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio); try? AVAudioSession.sharedInstance().setActive(true)
        guard player.play() else { problem = "Die Aufnahme lässt sich gerade nicht abspielen."; return }
        playing = item.assetID
        finished = { [weak self] in self?.share = 1; self?.report(message, item); self?.share = 0; self?.playing = nil }
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled, let self, let player = self.player { if player.isPlaying { share = player.currentTime / max(0.1, player.duration) }; try? await Task.sleep(for: .milliseconds(80)) }
        }
    }
    /// The other one sees "angehört", exactly as if it had been played in the app.
    private func report(_ message: ChatMessage, _ item: ChatAttachment) {
        guard message.ownerID != me, let transport else { return }
        let part = min(1, share); Task { await transport.heard(message.id, item.assetID, part) }
    }
    func stop() {
        clock?.cancel(); clock = nil; if player != nil { player?.stop(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        player = nil; loaded = nil; playing = nil; fetching = nil; share = 0; finished = nil
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in clock?.cancel(); finished?(); try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}

private struct PreviewList: View {
    let model: PreviewModel
    let resize: (CGFloat) -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                if model.messages.isEmpty {
                    if !model.words.isEmpty { PreviewWords(text: model.words, mine: false, theme: model.theme).frame(maxWidth: .infinity, alignment: .leading) }
                    if model.loading { ProgressView().padding(8) }
                }
                ForEach(model.messages) { message in PreviewRow(message: message, mine: message.ownerID == model.me, model: model) }
                if let problem = model.problem { Text(problem).font(.footnote).foregroundStyle(.secondary).padding(.top, 6) }
            }
            .padding(.horizontal, 14).padding(.vertical, 14)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resize($0) }
        }
        .defaultScrollAnchor(.bottom).scrollBounceBehavior(.basedOnSize)
        .background(Color.chatPage)
    }
}

private struct PreviewWords: View {
    let text: String
    let mine: Bool
    let theme: ChatTheme
    var formats: [TextSpan]? = nil
    var body: some View {
        Group { if let formats, !formats.isEmpty { RichWords(text: text, spans: formats, key: "", ink: mine ? theme.ink : .primary, ground: mine ? theme.tint : .chatTheirs, moving: false, touch: false) } else { Text(text) } }.font(.body).foregroundStyle(mine ? theme.ink : .primary).lineLimit(12)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(mine ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.chatTheirs), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct PreviewRow: View {
    let message: ChatMessage
    let mine: Bool
    let model: PreviewModel
    private var look: ChatTheme { model.theme.painted(message.payload.color) ?? model.theme }
    private var secret: Bool { message.payload.effect == "ink" }
    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            if let guarded = message.payload.guarded { PreviewWords(text: guarded.title, mine: mine, theme: look) }
            else if secret { PreviewWords(text: "Geheimtinte · in RJ Love aufdecken", mine: mine, theme: look) }
            else {
                ForEach(Array(message.payload.items.enumerated()), id: \.offset) { _, item in attachment(item) }
                if let place = message.payload.place { PreviewWords(text: "📍 " + (place.name ?? place.address ?? "Standort"), mine: mine, theme: look) }
                if !message.payload.words.isEmpty { PreviewWords(text: message.payload.words, mine: mine || message.payload.color != nil, theme: look, formats: message.payload.formats) }
            }
            if let faces = faces { Text(faces).font(.callout) }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(mine ? .leading : .trailing, 46)
        .accessibilityElement(children: .contain).accessibilityLabel(mine ? "Von dir" : "Für dich")
    }
    private var faces: String? { message.reactions.isEmpty ? nil : message.reactions.map(\.emoji).joined() }
    @ViewBuilder private func attachment(_ item: ChatAttachment) -> some View {
        if item.kind == .audio { PreviewVoice(message: message, item: item, mine: mine, theme: look, model: model) }
        else if item.visual || item.kind == .sticker { PreviewPicture(item: item, model: model) }
        else { PreviewWords(text: "📎 " + (item.name ?? "Datei"), mine: mine, theme: look) }
    }
}

private struct PreviewPicture: View {
    let item: ChatAttachment
    let model: PreviewModel
    @State private var image: UIImage?
    var body: some View {
        let ratio = item.ratio, width = min(190, 210 * ratio)
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            if item.kind == .video { Image(systemName: "play.fill").font(.title3).foregroundStyle(.white).padding(13).background(.black.opacity(0.4), in: Circle()) }
        }
        .frame(width: width, height: width / ratio).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: item.assetID) {
            if let data = item.preview.flatMap({ Data(base64Encoded: $0) }) { image = UIImage(data: data) }
            if let full = await model.picture(item) { image = full }
        }
        .accessibilityLabel(item.kind == .video ? "Video" : "Foto")
    }
}

private struct PreviewVoice: View {
    let message: ChatMessage
    let item: ChatAttachment
    let mine: Bool
    let theme: ChatTheme
    let model: PreviewModel
    private var active: Bool { model.playing == item.assetID }
    private var ink: Color { mine ? theme.ink : .primary }
    private var wave: [Double] {
        let all = item.waveform ?? []; guard !all.isEmpty else { return Array(repeating: 0.35, count: 28) }
        return (0..<28).map { all[min(all.count - 1, $0 * all.count / 28)] }
    }
    var body: some View {
        Button { model.toggle(message, item) } label: {
            HStack(spacing: 11) {
                ZStack {
                    if model.fetching == item.assetID { ProgressView().tint(ink) } else { Image(systemName: active ? "pause.fill" : "play.fill").font(.title3) }
                }.frame(width: 38, height: 38).background(ink.opacity(0.14), in: Circle())
                bars
                Text(Duration.seconds(item.duration ?? 0).formatted(.time(pattern: .minuteSecond))).font(.caption.monospacedDigit().weight(.medium))
            }
            .foregroundStyle(ink).padding(.horizontal, 11).padding(.vertical, 9)
            .background(mine ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.chatTheirs), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityLabel(active ? "Sprachnachricht anhalten" : "Sprachnachricht abspielen").accessibilityIdentifier("preview-voice")
        if let words = message.payload.transcript, !words.isEmpty { Text(words).font(.footnote).foregroundStyle(.secondary).lineLimit(4).padding(.horizontal, 8) }
    }
    private var bars: some View {
        HStack(spacing: 2) {
            ForEach(Array(wave.enumerated()), id: \.offset) { index, height in
                Capsule().frame(width: 2.6, height: max(4, min(1, height) * 26)).opacity(active && Double(index) / 28 > model.share ? 0.35 : 1)
            }
        }.frame(height: 28)
    }
}
