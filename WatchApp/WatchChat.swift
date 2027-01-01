import SwiftUI
import WatchKit

struct WatchChat: View {
    @Environment(WatchModel.self) private var model
    @State private var position = ScrollPosition(edge: .bottom)
    /// Whoever reads further up stays there.
    @State private var atEnd = true
    @State private var moved = Date.now
    @State private var chosen: ChatMessage?
    @State private var quick = false
    @State private var voice = false
    @State private var picture: ChatAttachment?
    var body: some View {
            ScrollView {
                LazyVStack(spacing: 2) {
                    if model.hasOlder { ProgressView().frame(height: 26).task { await model.loadOlder() } }
                    if model.rows.isEmpty { Text(model.loaded ? "Noch keine Nachrichten.\nSchreib das Erste." : "Lädt …").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 30) }
                    ForEach(model.rows) { row in WatchRowView(row: row, theme: model.theme, choose: { chosen = $0 }, show: { picture = $0 }).equatable() }
                    if model.typing != nil { WatchTyping(kind: model.typing).transition(.scale(scale: 0.7, anchor: .bottomLeading).combined(with: .opacity)) }
                }.padding(.horizontal, 2).padding(.bottom, 50)
            }
            // Filled for the first time: a fresh list begins at its end. watchOS 26 otherwise shows nothing until you scroll.
            .defaultScrollAnchor(.bottom).scrollPosition($position).id(model.rows.isEmpty)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height > $0.contentSize.height - 90 } action: { _, now in if Date.now.timeIntervalSince(moved) > 0.6 { atEnd = now } }
            .onChange(of: model.rows) { old, _ in if atEnd, !old.isEmpty { follow() } }.onChange(of: model.typing) { if atEnd { follow() } }
        // First the bar, then the full height for both: on watchOS 26 a bar laid over it afterwards stays above the rounded edge.
        .overlay(alignment: .bottom) { bar }.ignoresSafeArea(edges: .bottom)
        .overlay { if let show = model.show { ChatScreenEffect(effect: show.effect, custom: show.custom, text: show.text, quiet: show.quiet, tint: model.theme.tint, message: show.message, scale: 0.5) { if model.show?.key == show.key { model.show = nil } }.id(show.key) } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button { model.path.append(.partner) } label: { WatchFace(size: 30) }.buttonStyle(.plain).accessibilityLabel("Profil von \(model.name)") }
        }
        .navigationTitle(model.name).navigationBarTitleDisplayMode(.inline)
        .sheet(item: $chosen) { WatchMessageSheet(id: $0.id) }
        .sheet(isPresented: $quick) { WatchQuick { model.send($0, silent: $1, with: $2) } }
        .sheet(isPresented: $voice) { WatchVoice() }
        .sheet(item: $picture) { WatchPicture(item: $0) }
        .onAppear { model.greet(); model.markRead() }.onDisappear { model.show = nil }
    }
    private func follow() {
        moved = .now
        Task {
            try? await Task.sleep(for: .milliseconds(60)); withAnimation(.smooth(duration: 0.25)) { position.scrollTo(edge: .bottom) }
            // The height of a new row is only known once it is there: then the last bit, so nothing stays under the bar.
            try? await Task.sleep(for: .milliseconds(400)); moved = .now; withAnimation(.smooth(duration: 0.2)) { position = ScrollPosition(edge: .bottom) }
        }
    }
    /// Always in reach: speak, write, or answer with one tap.
    private var bar: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                Button { voice = true } label: { round("mic.fill") }.accessibilityLabel("Sprachnachricht").accessibilityIdentifier("voice")
                TextFieldLink(prompt: Text("Nachricht")) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { Image(systemName: "square.and.pencil"); Text("Schreiben").lineLimit(1) }.padding(.horizontal, 6)
                        Image(systemName: "square.and.pencil").font(.system(size: 17, weight: .semibold))
                    }.font(.footnote.weight(.semibold)).foregroundStyle(model.theme.ink)
                        .frame(maxWidth: .infinity).frame(height: 40).glassEffect(.regular.tint(model.theme.tint).interactive(), in: Capsule())
                } onSubmit: { model.send($0) }.accessibilityLabel("Nachricht schreiben").accessibilityIdentifier("write")
                Button { quick = true } label: { round("face.smiling") }.accessibilityLabel("Schnell antworten").accessibilityIdentifier("quick")
            }
        }.buttonStyle(.plain).padding(.horizontal, 13).padding(.bottom, 9)
        .background(alignment: .bottom) { LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).frame(height: 76).padding(.bottom, -9).allowsHitTesting(false) }
    }
    private func round(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 40, height: 40).glassEffect(.regular.interactive(), in: Circle()) }
}
extension ChatAttachment: Identifiable { var id: String { assetID } }

struct WatchRowView: View, Equatable {
    let row: WatchRow
    let theme: ChatTheme
    let choose: (ChatMessage) -> Void
    let show: (ChatAttachment) -> Void
    static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.theme == b.theme }
    var body: some View {
        switch row.kind {
        case .day(let words): Text(words).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 9).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
        case .event(let event): WatchEventLine(event: event)
        case .outgoing(let item): outgoing(item)
        case .message(let message): WatchBubble(message: message, last: row.last, status: row.status, theme: theme, choose: choose, show: show)
        }
    }
    private func outgoing(_ item: WatchOutgoing) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(item.file != nil ? "🎙️ Sprachnachricht" : item.payload.words).font(.body).foregroundStyle(theme.ink).padding(.horizontal, 11).padding(.vertical, 7).background(theme.gradient, in: WatchBubbleShape(mine: true, tail: true)).opacity(0.6)
            if let failure = item.failure {
                Button { WatchOutbox.shared.retry(item.id) } label: { Label(failure, systemImage: "exclamationmark.circle.fill").font(.caption2).foregroundStyle(.red) }.buttonStyle(.plain)
            } else { Text(WatchModel.shared.online ? "Wird gesendet …" : "Wartet auf Verbindung").font(.caption2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 22)
    }
}

struct WatchBubbleShape: Shape {
    let mine: Bool
    let tail: Bool
    func path(in rect: CGRect) -> Path {
        let r = min(16, rect.height / 2), small: CGFloat = tail ? 5 : r
        return Path(roundedRect: rect, cornerRadii: .init(topLeading: r, bottomLeading: mine ? r : small, bottomTrailing: mine ? small : r, topTrailing: r), style: .continuous)
    }
}

struct WatchBubble: View {
    let message: ChatMessage
    let last: Bool
    let status: String?
    let theme: ChatTheme
    let choose: (ChatMessage) -> Void
    let show: (ChatAttachment) -> Void
    @Environment(WatchModel.self) private var model
    @State private var revealed = false
    private var mine: Bool { message.ownerID == model.account?.userID }
    private var look: ChatTheme? { theme.painted(message.payload.color) ?? (mine ? theme : nil) }
    private var ink: Color { look?.ink ?? .white }
    private var big: Bool { let words = message.payload.words; return words.count <= 3 && !words.isEmpty && words.allSatisfy { $0.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } } && message.payload.items.isEmpty }
    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
            if message.deleted { Text("Nachricht gelöscht").font(.footnote.italic()).foregroundStyle(.secondary).padding(.horizontal, 11).padding(.vertical, 6).overlay(WatchBubbleShape(mine: mine, tail: last).stroke(.white.opacity(0.18))) }
            else { content.padding(.bottom, message.reactions.isEmpty ? 0 : 11).overlay(alignment: mine ? .bottomLeading : .bottomTrailing) { reactions }.modifier(EffectDance(id: message.id, active: message.payload.playable?.fullScreen == true)) }
            if message.payload.bySiri, !message.deleted { Label("Per Siri", systemImage: "waveform").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary) }
            else if message.payload.fromWatch || message.payload.quickReply, !message.deleted { Label(!message.payload.fromWatch ? "Schnellantwort" : message.payload.quickReply ? "Schnell per Uhr" : "Per Apple Watch", systemImage: message.payload.fromWatch ? "applewatch" : "arrowshape.turn.up.left.fill").labelStyle(.titleAndIcon).font(.system(size: 11)).foregroundStyle(.secondary) }
            if let status {
                HStack(spacing: 3) {
                    Text(status + (message.payload.editedAt != nil ? " · Bearbeitet" : "")).contentTransition(.opacity)
                    ForEach(message.reached, id: \.self) { Image(systemName: $0).font(.system(size: 9, weight: .semibold)).accessibilityLabel($0 == "iphone" ? "auf dem iPhone" : "auf der Apple Watch") }
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(mine ? .leading : .trailing, 20).padding(.bottom, last ? 5 : 0)
    }
    private var content: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            if let quote = model.quote(message) {
                HStack(spacing: 5) { Capsule().fill(theme.tint).frame(width: 2.5); Text(quote.deleted ? "Gelöscht" : quote.payload.summary).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
            if let guarded = message.payload.guarded { shielded(guarded) } else {
            ForEach(message.payload.items) { item in attachment(item) }
            if let place = message.payload.place { Button { choose(message) } label: { bubble(Label(place.name ?? "Standort", systemImage: "mappin.circle.fill").font(.body)) }.buttonStyle(.plain) }
            if !message.payload.words.isEmpty || (message.payload.items.isEmpty && message.payload.place == nil) { words }
            }
        }
    }
    /// Protected pictures never come to the watch: it has no camera that could look who is watching.
    private func shielded(_ guarded: ChatGuarded) -> some View {
        let gone = message.guardState?.goneAt != nil
        return Button { choose(message) } label: { bubble(HStack(spacing: 7) {
            Image(systemName: gone ? "checkmark.shield" : "lock.shield.fill").font(.title3)
            VStack(alignment: .leading, spacing: 1) { Text(guarded.title.replacingOccurrences(of: "🔒 ", with: "")).font(.footnote.weight(.semibold)); Text(gone ? "Angesehen und gelöscht" : mine ? "Geschützt gesendet" : "Nur am iPhone ansehen").font(.caption2).opacity(0.75) }.multilineTextAlignment(.leading)
        }) }.buttonStyle(.plain)
    }
    private var words: some View {
        let hidden = message.payload.effect == "ink" && !mine && !revealed
        return Button { if hidden { withAnimation(.easeOut(duration: 0.5)) { revealed = true } } else if let covers = message.payload.formats, RichOpen.shared.closed(covers, message.id) { RichOpen.shared.openAll(covers, message.id) } else { choose(message) } } label: {
            if big { Text(message.payload.words).font(.system(size: 40)) }
            else if let formats = message.payload.formats, !formats.isEmpty { bubble(RichWords(text: message.payload.words, spans: formats, key: message.id, ink: ink, ground: look?.tint ?? Color(white: 0.17), moving: !hidden, touch: false).font(.body).multilineTextAlignment(.leading).modifier(WatchInk(hides: message.payload.effect == "ink" && !mine, hidden: hidden))) }
            else { bubble(Text(message.payload.words.isEmpty ? message.payload.summary : message.payload.words).font(.body).multilineTextAlignment(.leading).modifier(WatchInk(hides: message.payload.effect == "ink" && !mine, hidden: hidden))) }
        }.buttonStyle(.plain).privacySensitive().accessibilityLabel(hidden ? "Geheimtinte, tippe zum Lesen" : message.payload.formats.map { RichOpen.shared.closed($0, message.id) ? message.payload.shownWords : message.payload.words } ?? message.payload.words)
    }
    private func bubble(_ inside: some View) -> some View {
        inside.foregroundStyle(ink).padding(.horizontal, 11).padding(.vertical, 7).background(look.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Color.white.opacity(0.17)), in: WatchBubbleShape(mine: mine, tail: last))
    }
    @ViewBuilder private func attachment(_ item: ChatAttachment) -> some View {
        switch item.kind {
        case .audio: WatchVoiceBubble(id: item.assetID, path: "/v1/assets/" + item.assetID, wave: item.waveform ?? [0.3], seconds: item.duration ?? 0, transcript: message.payload.transcript, mine: mine, last: last, theme: look, heard: mine ? message.heard?[item.assetID] : nil, ended: { model.listened(item.assetID, of: message, share: $0) }) { choose(message) }
        case .file: Button { choose(message) } label: { bubble(Label(item.name ?? "Datei", systemImage: "doc.fill").font(.footnote).lineLimit(2)) }.buttonStyle(.plain)
        default:
            Button { show(item) } label: { WatchThumb(item: item).clipShape(WatchBubbleShape(mine: mine, tail: last)) }.buttonStyle(.plain)
                .accessibilityLabel(message.payload.summary).simultaneousGesture(LongPressGesture().onEnded { _ in choose(message) })
        }
    }
    @ViewBuilder private var reactions: some View {
        if !message.reactions.isEmpty {
            HStack(spacing: 1) { ForEach(message.reactions, id: \.self) { Text($0.emoji).font(.system(size: $0.big == true ? 19 : 14)) } }.padding(.horizontal, 6).padding(.vertical, 2).background(Color(white: 0.2), in: Capsule()).overlay(Capsule().stroke(.black, lineWidth: 1.5)).offset(x: mine ? -8 : 8).transition(.scale)
        }
    }
}

/// Only secret ink gets a blur. Even one of zero would be a layer of its own for every message.
private struct WatchInk: ViewModifier {
    let hides: Bool, hidden: Bool
    @ViewBuilder func body(content: Content) -> some View { if hides { content.blur(radius: hidden ? 7 : 0) } else { content } }
}

struct WatchThumb: View {
    /// The tiny previews inside the messages, opened once and not in every pass.
    private static let stills: NSCache<NSString, UIImage> = { let cache = NSCache<NSString, UIImage>(); cache.countLimit = 60; return cache }()
    private var still: UIImage? {
        if let known = Self.stills.object(forKey: item.assetID as NSString) { return known }
        guard let text = item.preview, let data = Data(base64Encoded: text.components(separatedBy: ",").last ?? text), let image = UIImage(data: data) else { return nil }
        Self.stills.setObject(image, forKey: item.assetID as NSString); return image
    }
    let item: ChatAttachment
    @Environment(WatchModel.self) private var model
    @State private var picture: UIImage?
    var body: some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.1))
            if let shown = picture ?? WatchMedia.known("/v1/assets/\(item.assetID)/thumbnail", pixels: 420) ?? still { Image(uiImage: shown).resizable().scaledToFill().blur(radius: picture == nil ? 6 : 0) } else { Image(systemName: "photo").foregroundStyle(.secondary) }
            if item.kind == .video { Image(systemName: "play.fill").font(.title3).padding(11).background(.ultraThinMaterial, in: Circle()) }
        }
        .aspectRatio(item.kind == .sticker ? 1 : item.ratio, contentMode: .fit).frame(maxWidth: item.ratio < 1 ? 112 : 150)
        .task(id: item.assetID) {
            guard picture == nil, let api = model.api else { return }
            picture = await WatchMedia.picture("/v1/assets/\(item.assetID)/thumbnail", pixels: 420, api)
            // Small pictures and stickers have no thumbnail of their own.
            if picture == nil, item.kind != .video, (item.size ?? 0) < 6e6 { picture = await WatchMedia.picture("/v1/assets/" + item.assetID, pixels: 420, api) }
        }
    }
}

/// Full screen; the Digital Crown zooms, a finger moves the picture.
struct WatchPicture: View {
    let item: ChatAttachment
    @Environment(WatchModel.self) private var model
    @State private var picture: UIImage?
    @State private var zoom = 1.0
    @State private var shift = CGSize.zero
    @State private var held = CGSize.zero
    var body: some View {
        GeometryReader { room in
            ZStack {
                Color.black
                if let picture { Image(uiImage: picture).resizable().scaledToFit().scaleEffect(zoom).offset(shift) } else { ProgressView() }
                if item.kind == .video { Label("Video am iPhone ansehen", systemImage: "iphone").font(.caption2).padding(8).background(.ultraThinMaterial, in: Capsule()).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 6) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { value in guard zoom > 1 else { return }; shift = bounded(CGSize(width: held.width + value.translation.width, height: held.height + value.translation.height), room.size) }.onEnded { _ in held = shift })
            .onTapGesture(count: 2) { withAnimation(.spring) { zoom = zoom > 1 ? 1 : 2.5; if zoom == 1 { shift = .zero; held = .zero } } }
            .onChange(of: zoom) { shift = zoom <= 1.01 ? .zero : bounded(shift, room.size); held = shift }
        }
        .ignoresSafeArea().focusable().digitalCrownRotation($zoom, from: 1, through: 5, by: 0.1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .task {
            guard let api = model.api else { return }
            picture = await WatchMedia.picture("/v1/assets/\(item.assetID)/thumbnail", pixels: 420, api)
            guard item.kind != .video, (item.size ?? 0) < 25e6 else { return }
            if let sharp = await WatchMedia.picture("/v1/assets/" + item.assetID, pixels: 1200, api) { picture = sharp }
        }
    }
    private func bounded(_ value: CGSize, _ size: CGSize) -> CGSize { let x = size.width * (zoom - 1) / 2, y = size.height * (zoom - 1) / 2; return CGSize(width: min(x, max(-x, value.width)), height: min(y, max(-y, value.height))) }
}

struct WatchVoiceBubble: View {
    let id: String
    let path: String
    let wave: [Double]
    let seconds: Double
    var transcript: String?
    let mine: Bool
    let last: Bool
    let theme: ChatTheme?
    /// How far the other one listened, and what was heard here.
    var heard: ChatMessage.Heard?
    var ended: ((Double) -> Void)?
    let more: () -> Void
    var body: some View {
        let player = WatchPlayer.shared, playing = player.playing == id, ink = theme?.ink ?? .white
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Button { player.toggle(id, path: path, ended: ended) } label: {
                    ZStack { if player.loading == id { ProgressView().tint(ink) } else { Image(systemName: playing ? "stop.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) } }.font(.body.weight(.bold)).frame(width: 32, height: 32).background(ink.opacity(0.2), in: Circle())
                }.buttonStyle(.plain).accessibilityLabel(playing ? "Stoppen" : "Sprachnachricht abspielen")
                TimelineView(.animation(minimumInterval: 0.08, paused: !playing)) { _ in
                    VStack(alignment: .leading, spacing: 0) {
                        WatchBars(values: wave, tint: ink, progress: playing ? player.progress : 0).frame(height: 22)
                        HStack { Text(WatchTime.text(playing ? player.time : seconds)).font(.system(size: 11).monospacedDigit()); Spacer(minLength: 0); if playing { Button(player.rate == 1 ? "1×" : player.rate == 1.5 ? "1,5×" : "2×") { player.rate = player.rate == 1 ? 1.5 : player.rate == 1.5 ? 2 : 1 }.font(.system(size: 12, weight: .bold)).buttonStyle(.plain) } }.opacity(0.85)
                    }
                }
            }
            if let heard { Label(heard.words, systemImage: heard.whole ? "ear.fill" : "ear").font(.system(size: 11)).opacity(0.85) }
            if let transcript, !transcript.isEmpty { Text(transcript).font(.caption).opacity(0.9).privacySensitive() }
        }
        .foregroundStyle(ink).padding(.horizontal, 9).padding(.vertical, 7).frame(maxWidth: 158).background(theme.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Color.white.opacity(0.17)), in: WatchBubbleShape(mine: mine, tail: last))
        .onTapGesture(perform: more)
    }
}
enum WatchTime { static func text(_ seconds: Double) -> String { let value = Int(seconds.rounded()); return "\(value / 60):" + String(format: "%02d", value % 60) } }

struct WatchEventLine: View {
    let event: ChatEvent
    @Environment(WatchModel.self) private var model
    var body: some View {
        let mine = event.ownerID == model.account?.userID
        if event.kind == "call" { WatchCallCard(event: event, mine: mine, name: model.name) }
        else if event.kind == "fart", let clip = event.details.clip { WatchFartCard(clip: model.clips.first { $0.id == clip.id } ?? clip, mine: mine).padding(mine ? .leading : .trailing, 14).padding(.vertical, 4) }
        else {
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    if let emoji = event.details.emoji, !emoji.isEmpty { Text(emoji) } else { Image(systemName: event.group.symbol).foregroundStyle(event.group.tint) }
                    Text(event.title(mine: mine, partner: model.name)).multilineTextAlignment(.center)
                }.font(.caption2.weight(.medium))
                if !event.quiet, let detail = event.detail { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center) }
            }.padding(.horizontal, 11).padding(.vertical, 5).background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous)).padding(.vertical, 4).accessibilityElement(children: .combine)
        }
    }
}

struct WatchTyping: View {
    let kind: String?
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.caption).foregroundStyle(.secondary) }
            if kind == "dictate" { Text("diktiert").font(.caption).foregroundStyle(.secondary) }
            TimelineView(.animation(minimumInterval: 1 / 20, paused: calm)) { line in
                HStack(spacing: 4) { ForEach(0..<3, id: \.self) { index in Circle().fill(.white.opacity(calm ? 0.6 : 0.35 + 0.5 * max(0, sin(line.date.timeIntervalSinceReferenceDate * 5 - Double(index) * 0.8)))).frame(width: 7, height: 7) } }
            }
        }.padding(.horizontal, 12).padding(.vertical, 10).background(.white.opacity(0.17), in: WatchBubbleShape(mine: false, tail: true)).frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel(Self.words(kind))
    }
    static func words(_ kind: String?) -> String {
        switch kind { case "audio": "nimmt Sprachnachricht auf"; case "dictate": "diktiert einen Text"; case "send_photo": "sendet ein Foto"; case "send_video": "sendet ein Video"; case "send_audio": "sendet eine Sprachnachricht"; case "send_pdf", "send_file": "sendet eine Datei"; default: "schreibt" }
    }
    private var symbol: String? { switch kind { case "audio", "send_audio": "mic.fill"; case "dictate": "text.bubble.fill"; case "send_photo": "photo"; case "send_video": "video.fill"; case "send_pdf", "send_file": "doc.fill"; default: nil } }
}
