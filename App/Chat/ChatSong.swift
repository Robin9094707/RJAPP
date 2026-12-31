import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI

/// What the other one is playing in the chat right now.
struct ChatHearing: Decodable, Equatable {
    let recordID: String, assetID: String, title: String
    var artist: String?
    let position: Double, duration: Double
    let playing: Bool
    let at: String
    enum CodingKeys: String, CodingKey { case title, artist, position, duration, playing, at; case recordID = "record_id", assetID = "asset_id" }
    /// The other iPhone only tells about changes. In between this one counts on by itself.
    @MainActor func seconds() -> Double {
        let now = ChatStore.shared.now
        guard playing, let begun = ChatClock.date(at) else { return position }
        return min(duration, max(0, position + now.timeIntervalSince(begun)))
    }
    @MainActor func share() -> Double { duration > 0 ? seconds() / duration : 0 }
}

/// Title, artist and cover as they are written in the file itself.
@MainActor @Observable final class SongShelf {
    static let shared = SongShelf()
    struct Facts { var title: String?; var artist: String?; var album: String?; var cover: UIImage?; var seconds: Double? }
    private(set) var facts: [String: Facts] = [:]
    @ObservationIgnored private var running: Set<String> = []
    /// Small enough to get it before somebody presses play, so that the cover is there.
    private static let early = 15_000_000.0
    func look(_ item: ChatAttachment, api: APIClient, waiting: Bool = true) {
        let id = item.assetID
        guard !id.isEmpty, facts[id] == nil, !running.contains(id), !waiting || ChatMedia.shared.stored(item) != nil || (item.size ?? .infinity) < Self.early else { return }
        running.insert(id)
        Task {
            defer { running.remove(id) }
            guard let file = try? await ChatMedia.shared.file(item, api: api) else { return }
            facts[id] = await Self.read(file)
            if ChatAudio.shared.song?.item.assetID == id { ChatAudio.shared.announce() }
        }
    }
    nonisolated private static func read(_ file: URL) async -> Facts {
        let asset = AVURLAsset(url: file); var found = Facts()
        found.seconds = try? await asset.load(.duration).seconds
        for item in (try? await asset.load(.commonMetadata)) ?? [] {
            switch item.commonKey {
            case .commonKeyTitle: found.title = clean(try? await item.load(.stringValue))
            case .commonKeyArtist: found.artist = clean(try? await item.load(.stringValue))
            case .commonKeyAlbumName: found.album = clean(try? await item.load(.stringValue))
            case .commonKeyArtwork: if found.cover == nil, let data = try? await item.load(.dataValue) { found.cover = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 900, height: 900)) }
            default: break
            }
        }
        return found
    }
    nonisolated private static func clean(_ text: String??) -> String? { guard let text = text ?? nil else { return nil }; let plain = text.trimmingCharacters(in: .whitespacesAndNewlines); return plain.isEmpty ? nil : plain }
    /// Asked for by iOS on a thread of its own.
    nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }
    static func clock(_ seconds: Double) -> String { Duration.seconds(max(0, seconds.isFinite ? seconds : 0)).formatted(seconds >= 3600 ? .time(pattern: .hourMinuteSecond) : .time(pattern: .minuteSecond)) }
}

struct SongCover: View {
    let item: ChatAttachment
    var size: CGFloat = 54
    var body: some View {
        let cover = SongShelf.shared.facts[item.assetID]?.cover
        ZStack {
            LinearGradient(colors: [LovePalette.pink, LovePalette.violet], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
            if let cover { Image(uiImage: cover).resizable().scaledToFill().transition(.opacity) }
        }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: min(24, size * 0.19), style: .continuous))
        .animation(.easeOut(duration: 0.25), value: cover != nil).accessibilityHidden(true)
    }
}

/// Three bars that dance while something plays.
struct SongBars: View {
    let moving: Bool
    var height: CGFloat = 12
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.resting) private var resting
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving || calm || resting)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { index in
                    let wave: Double = abs(sin(time * (3.1 + Double(index) * 1.3) + Double(index)))
                    Capsule().frame(width: 2.6, height: height * CGFloat(moving ? 0.3 + 0.7 * wave : 0.3))
                }
            }.frame(height: height, alignment: .bottom)
        }.accessibilityHidden(true)
    }
}

/// The bar of a song: drag to jump. The picture of the other one rides along where they are right now.
struct SongScrubber: View {
    let item: ChatAttachment
    let ink: Color
    var thick: CGFloat = 5
    let partner: String
    @State private var pulled: Double?
    var body: some View {
        let audio = ChatAudio.shared, active = audio.loaded == item.assetID, theirs = ChatStore.shared.hearing.flatMap { $0.assetID == item.assetID ? $0 : nil }
        let share: Double = pulled ?? (active ? audio.position : 0)
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.22)).frame(height: thick)
                Capsule().fill(ink).frame(width: max(active ? thick : 0, space.size.width * share), height: thick)
                if active { Circle().fill(ink).frame(width: thick * 2.4, height: thick * 2.4).scaleEffect(pulled == nil ? 1 : 1.35).offset(x: space.size.width * share - thick * 1.2) }
                if let theirs {
                    TimelineView(.periodic(from: .now, by: theirs.playing ? 0.5 : 60)) { _ in
                        PartnerAvatar(name: partner, size: 17).overlay { Circle().strokeBorder(ink, lineWidth: 1.5) }
                            .offset(x: (space.size.width - 17) * theirs.share()).animation(.linear(duration: 0.5), value: theirs.share())
                    }.transition(.scale.combined(with: .opacity)).accessibilityHidden(true)
                }
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 3).onChanged { if active { pulled = min(1, max(0, $0.location.x / space.size.width)) } }.onEnded { _ in if let pulled { audio.seek(pulled); Haptics.selection() }; pulled = nil }, including: active ? .all : .none)
            .onTapGesture { place in if active { audio.seek(place.x / space.size.width) } }
        }
        .frame(height: 22).animation(.spring(duration: 0.25), value: pulled == nil)
        .accessibilityElement().accessibilityLabel("Position im Lied").accessibilityValue("\(Int(share * 100)) Prozent")
        .accessibilityAdjustableAction { if active { audio.skip($0 == .increment ? 15 : -15) } }
    }
}

/// "Schatzi hört gerade · 1:12", with a clock that runs by itself.
struct HearingWords: View {
    let hearing: ChatHearing
    let partner: String
    var body: some View {
        HStack(spacing: 6) {
            SongBars(moving: hearing.playing, height: 10)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(partner + (hearing.playing ? " hört gerade · " : " hat pausiert · ") + SongShelf.clock(hearing.seconds())).monospacedDigit().lineLimit(1).contentTransition(.numericText())
            }
        }.accessibilityElement(children: .combine).accessibilityIdentifier("hearing-words")
    }
}

/// A song in the conversation: cover, title, bar and buttons.
struct ChatSongCard: View {
    let item: ChatAttachment
    let message: ChatMessage
    let mine: Bool
    let ink: Color
    @Environment(AppState.self) private var app
    private var ready: Bool { !item.assetID.isEmpty }
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        let audio = ChatAudio.shared, active = ready && audio.loaded == item.assetID, facts = SongShelf.shared.facts[item.assetID]
        let whole: Double = item.duration ?? facts?.seconds ?? (active ? audio.song?.duration : nil) ?? 0
        VStack(alignment: .leading, spacing: 7) {
            Button { if ready { SongStage.shared.open = .init(item: item, message: message) } } label: {
                HStack(spacing: 11) {
                    SongCover(item: item)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(facts?.title ?? item.songName).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                        Text(detail(facts)).font(.caption).opacity(0.75).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.accessibilityHint("Öffnet den großen Player").accessibilityIdentifier("song-open")
            SongScrubber(item: item, ink: ink, partner: partner)
            HStack(spacing: 0) {
                Text(SongShelf.clock(active ? audio.position * whole : 0)).frame(width: 46, alignment: .leading)
                Spacer(minLength: 0)
                SongButtons(item: item, message: message, ink: ink, size: 38)
                Spacer(minLength: 0)
                Text(SongShelf.clock(whole)).frame(width: 46, alignment: .trailing)
            }.font(.caption2.monospacedDigit())
            if let hearing = ChatStore.shared.hearing, hearing.assetID == item.assetID { HearingWords(hearing: hearing, partner: partner).font(.caption.weight(.medium)).transition(.opacity.combined(with: .move(edge: .top))) }
            if message.payload.transcript?.isEmpty == false { ChatTranscript(message: message, ink: ink) }
        }
        .foregroundStyle(ink).buttonStyle(.plain).frame(width: 246)
        .task(id: item.assetID) { if ready { SongShelf.shared.look(item, api: app.api) } }
        .accessibilityElement(children: .contain).accessibilityIdentifier("song-card")
    }
    private func detail(_ facts: SongShelf.Facts?) -> String {
        if mine, let state = message.heard?[item.assetID] { return state.whole ? "Ganz angehört" : "Zu \(Int((state.share * 100).rounded())) % angehört" }
        if let artist = facts?.artist { return artist }
        let ending = ((item.name ?? "") as NSString).pathExtension.uppercased()
        return [ending.isEmpty ? "Musik" : ending, item.size.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: " · ")
    }
}

struct SongButtons: View {
    let item: ChatAttachment
    let message: ChatMessage
    let ink: Color
    let size: CGFloat
    @Environment(AppState.self) private var app
    var body: some View {
        let audio = ChatAudio.shared, active = audio.loaded == item.assetID && !item.assetID.isEmpty, playing = active && audio.playing != nil
        HStack(spacing: size * 0.42) {
            Button { audio.skip(-15); Haptics.selection() } label: { Image(systemName: "gobackward.15").font(.system(size: size * 0.46, weight: .medium)).frame(width: size, height: size).contentShape(Circle()) }.disabled(!active).opacity(active ? 1 : 0.4).accessibilityLabel("15 Sekunden zurück")
            Button { Haptics.impact(.light); Task { await audio.toggle(item, of: message, api: app.api) } } label: {
                ZStack {
                    Circle().fill(ink.opacity(0.17))
                    if audio.loading == item.assetID, !item.assetID.isEmpty { ProgressView().tint(ink) } else { Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: size * 0.44)).contentTransition(.symbolEffect(.replace)) }
                }.frame(width: size, height: size).contentShape(Circle())
            }.disabled(item.assetID.isEmpty).accessibilityLabel(playing ? "Pause" : "Lied abspielen").accessibilityIdentifier("song-play")
            Button { audio.skip(15); Haptics.selection() } label: { Image(systemName: "goforward.15").font(.system(size: size * 0.46, weight: .medium)).frame(width: size, height: size).contentShape(Circle()) }.disabled(!active).opacity(active ? 1 : 0.4).accessibilityLabel("15 Sekunden vor")
        }.buttonStyle(.plain)
    }
}

/// Below the header of the chat: the own song while it is loaded, otherwise what the other one is hearing.
struct ChatMusicBar: View {
    let jump: (String) -> Void
    @Environment(AppState.self) private var app
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        let audio = ChatAudio.shared, hearing = ChatStore.shared.hearing
        Group {
            if let song = audio.song { own(song, audio, hearing) } else if let hearing { theirs(hearing) }
        }.animation(.spring(duration: 0.4, bounce: 0.15), value: audio.song).animation(.spring(duration: 0.4, bounce: 0.15), value: hearing?.assetID)
    }
    private func own(_ song: ChatAudio.Song, _ audio: ChatAudio, _ hearing: ChatHearing?) -> some View {
        let facts = SongShelf.shared.facts[song.item.assetID]
        return HStack(spacing: 10) {
            Button { SongStage.shared.open = .init(item: song.item, message: song.message) } label: {
                HStack(spacing: 10) {
                    SongCover(item: song.item, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(facts?.title ?? song.item.songName).font(.footnote.weight(.semibold)).lineLimit(1)
                        if let hearing, hearing.assetID == song.item.assetID { HearingWords(hearing: hearing, partner: partner).font(.caption2) }
                        else { Text(SongShelf.clock(audio.position * song.duration) + " / " + SongShelf.clock(song.duration)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.accessibilityHint("Öffnet den großen Player")
            Button { if audio.sounding { audio.pause() } else { audio.resume() } } label: { Image(systemName: audio.sounding ? "pause.fill" : "play.fill").font(.body).frame(width: 36, height: 36).contentShape(Rectangle()).contentTransition(.symbolEffect(.replace)) }.accessibilityLabel(audio.sounding ? "Pause" : "Weiter abspielen")
            Button { audio.stop() } label: { Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 30, height: 36).contentShape(Rectangle()) }.accessibilityLabel("Player schließen")
        }.modifier(MusicCapsule(share: audio.position)).accessibilityIdentifier("music-bar")
    }
    private func theirs(_ hearing: ChatHearing) -> some View {
        HStack(spacing: 10) {
            Button { jump(hearing.recordID) } label: {
                HStack(spacing: 10) {
                    PartnerAvatar(name: partner, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hearing.title.isEmpty ? "Ein Lied von euch" : hearing.title).font(.footnote.weight(.semibold)).lineLimit(1)
                        HearingWords(hearing: hearing, partner: partner).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.accessibilityHint("Zeigt das Lied im Chat")
            Button { Task { await join(hearing) } } label: { Label("Mithören", systemImage: "headphones").font(.caption.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 7).background(LovePalette.pink.opacity(0.16), in: Capsule()).foregroundStyle(LovePalette.pink) }.accessibilityIdentifier("hearing-join")
        }.modifier(TheirCapsule(hearing: hearing)).accessibilityIdentifier("hearing-bar")
    }
    /// Starts at the place where the other one is right now.
    private func join(_ hearing: ChatHearing) async {
        guard await ChatStore.shared.bring(hearing.recordID), let message = ChatStore.shared.message(hearing.recordID), let item = message.payload.items.first(where: { $0.assetID == hearing.assetID }) else { ChatStore.shared.error = "Dieses Lied ist nicht mehr da."; return }
        // Loading takes a moment, and the song runs on meanwhile.
        _ = try? await ChatMedia.shared.file(item, api: app.api)
        await ChatAudio.shared.toggle(item, of: message, api: app.api, at: (ChatStore.shared.hearing ?? hearing).share())
    }
}
private struct TheirCapsule: ViewModifier {
    let hearing: ChatHearing
    func body(content: Content) -> some View { TimelineView(.periodic(from: .now, by: hearing.playing ? 1 : 60)) { _ in content.modifier(MusicCapsule(share: hearing.share())) } }
}
private struct MusicCapsule: ViewModifier {
    let share: Double
    func body(content: Content) -> some View {
        content.buttonStyle(.plain).padding(.leading, 9).padding(.trailing, 7).padding(.vertical, 7)
            .overlay(alignment: .bottomLeading) { GeometryReader { space in Capsule().fill(LovePalette.pink).frame(width: max(3, (space.size.width - 36) * share), height: 2.5).offset(x: 18, y: space.size.height - 3).animation(.linear(duration: 0.3), value: share) }.allowsHitTesting(false) }
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 16).frame(maxWidth: 520)
            .transition(.move(edge: .top).combined(with: .opacity)).accessibilityElement(children: .contain)
    }
}

/// The large player. Opened from anywhere, shown by the chat.
@MainActor @Observable final class SongStage {
    static let shared = SongStage()
    struct Show: Identifiable { let item: ChatAttachment; let message: ChatMessage; var id: String { item.assetID } }
    var open: Show?
}
struct SongStageHost: ViewModifier {
    @State private var stage = SongStage.shared
    func body(content: Content) -> some View { content.sheet(item: $stage.open) { SongPlayer(show: $0).presentationDetents([.large]).presentationDragIndicator(.visible) } }
}
struct SongPlayer: View {
    let show: SongStage.Show
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var sharing: ChatDocument?
    private var item: ChatAttachment { show.item }
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        let audio = ChatAudio.shared, active = audio.loaded == item.assetID, facts = SongShelf.shared.facts[item.assetID]
        let whole: Double = (active ? audio.song?.duration : nil) ?? item.duration ?? facts?.seconds ?? 0
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            GeometryReader { space in
                let side = min(space.size.width, space.size.height)
                SongCover(item: item, size: side).shadow(color: .black.opacity(0.28), radius: 26, y: 14)
                    .scaleEffect(active && audio.playing != nil ? 1 : 0.86).animation(.spring(duration: 0.5, bounce: 0.3), value: audio.playing != nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(maxHeight: 340).padding(.horizontal, 36)
            Spacer(minLength: 20)
            VStack(spacing: 5) {
                Text(facts?.title ?? item.songName).font(.title2.weight(.bold)).multilineTextAlignment(.center).lineLimit(2)
                Text([facts?.artist, facts?.album].compactMap { $0 }.joined(separator: " · ")).font(.body).foregroundStyle(.secondary).lineLimit(1)
                Text((show.message.ownerID == ChatStore.shared.me ? "Von dir" : "Von " + partner) + " · " + show.message.date.formatted(.dateTime.day().month(.wide).year())).font(.footnote).foregroundStyle(.tertiary)
            }.padding(.horizontal, 28)
            VStack(spacing: 4) {
                SongScrubber(item: item, ink: .primary, thick: 7, partner: partner)
                HStack { Text(SongShelf.clock(active ? audio.position * whole : 0)); Spacer(); Text("-" + SongShelf.clock(active ? whole * (1 - audio.position) : whole)) }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.horizontal, 28).padding(.top, 22)
            SongButtons(item: item, message: show.message, ink: .primary, size: 68).padding(.top, 14)
            Group {
                if let hearing = ChatStore.shared.hearing, hearing.assetID == item.assetID { HearingWords(hearing: hearing, partner: partner).font(.subheadline.weight(.medium)).foregroundStyle(LovePalette.pink).padding(.horizontal, 15).padding(.vertical, 8).background(LovePalette.pink.opacity(0.13), in: Capsule()).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                else { Color.clear }
            }.frame(height: 38).padding(.top, 16)
            HStack {
                Button { share() } label: { Image(systemName: "square.and.arrow.up").frame(width: 48, height: 48).contentShape(Circle()) }.accessibilityLabel("Datei öffnen oder teilen").accessibilityIdentifier("song-share")
                Spacer()
                if item.kind == .audio, show.message.payload.transcript?.isEmpty != false { ChatTranscriptButton(message: show.message, ink: .secondary); Spacer() }
                RoutePicker().frame(width: 48, height: 48).accessibilityLabel("Wo es spielt")
            }.font(.title3).foregroundStyle(.secondary).padding(.horizontal, 34).padding(.vertical, 12)
        }
        .buttonStyle(.plain).frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background { SongCover(item: item, size: 520).scaleEffect(2.2).blur(radius: 90).opacity(0.32).ignoresSafeArea().allowsHitTesting(false) }
        .task { SongShelf.shared.look(item, api: app.api, waiting: false) }
        .sheet(item: $sharing) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
        .accessibilityIdentifier("song-player")
    }
    private func share() {
        Task { do { sharing = ChatDocument(url: try await ChatMedia.shared.named(item, api: app.api)) } catch { ChatStore.shared.error = error.localizedDescription } }
    }
}
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView { let view = AVRoutePickerView(); view.tintColor = .secondaryLabel; view.activeTintColor = UIColor(LovePalette.pink); return view }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
