import SwiftUI

extension AppState {
    /// The original behind a card or a search result.
    func openOriginal(_ kind: String, _ id: String?) {
        switch kind {
        case "chat": if let id { chatJump = id }; openChat()
        case "fart": studioFocus = id; open(.studio)
        case "heart": showingSearch = false; notificationDestination = nil; open(AppPlace.hearts)
        case "call": showingSearch = false; open(AppPlace.calls)
        case "lovenote": open(.loveNotes)
        case "question": open(.question)
        case "visit": open(.timeline)
        case "poop": open(.poop)
        case "group": open(.groupChat)
        case "diary": open(.diary)
        case "photo_request": if let request = incomingPhotoRequests.first(where: { $0.id == id }) { showingSearch = false; pendingPhotoRequest = request } else { open(.instant) }
        case "document": showLater(NotificationRoute(target: "documents", identifier: id))
        default: showLater(NotificationRoute(target: "record", identifier: id))
        }
    }
    /// The search has to be closed before another sheet can open.
    private func showLater(_ route: NotificationRoute) {
        guard showingSearch else { notificationDestination = route; return }
        showingSearch = false; Task { try? await Task.sleep(for: .milliseconds(450)); notificationDestination = route }
    }
}

struct ChatEventView: View {
    let event: ChatEvent
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let actions: ChatActions
    @State private var pressed = false
    @State private var pull: CGFloat = 0
    var body: some View {
        Group {
            if event.kind == "fart", let clip = event.details.clip { sided { ChatFartCard(clip: clip, mine: mine, theme: theme, partner: partner, open: open) } }
            else if event.kind == "call" { sided { ChatCallCard(event: event, mine: mine, theme: theme, partner: partner, open: open) } }
            else if event.kind == "instant", event.details.picture == true { sided { ChatInstantCard(event: event, mine: mine, partner: partner, original: open) } }
            else if event.quiet { line.frame(maxWidth: .infinity).padding(.vertical, 5) }
            else { sided { card } }
        }
        .scaleEffect(pressed ? 0.97 : 1).animation(.spring(duration: 0.3, bounce: 0.3), value: pressed)
        .offset(x: pull)
        .overlay(alignment: .leading) { if pull > 4 { Image(systemName: "arrowshape.turn.up.left.fill").font(.subheadline).foregroundStyle(theme.tint).frame(width: 32, height: 32).background(.regularMaterial, in: Circle()).scaleEffect(min(1, pull / 52)).opacity(min(1, pull / 40)) } }
        .overlay(alignment: .bottomTrailing) { Text(event.date.formatted(date: .omitted, time: .shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 54, alignment: .leading).offset(x: 78, y: -6).accessibilityHidden(true) }
        .gesture(ChatSwipe(replyable: true) { pull = $0 } ended: { reply in withAnimation(.spring(duration: 0.35, bounce: 0.3)) { pull = 0 }; if reply { actions.answer(event) } })
        .accessibilityElement(children: .contain).accessibilityAction(named: "Antworten") { actions.answer(event) }.accessibilityIdentifier("chat-event-" + event.kind)
    }
    private func open() { actions.original(event) }
    private var hold: ChatHold { ChatHold(pressing: { pressed = $0 }) { actions.more(event) } }
    private func sided<Card: View>(@ViewBuilder _ card: () -> Card) -> some View { HStack(spacing: 0) { if mine { Spacer(minLength: 58) }; card().gesture(hold); if !mine { Spacer(minLength: 58) } }.padding(.vertical, 5) }
    private var line: some View {
        Button(action: open) {
            HStack(spacing: 6) { symbol(.caption); Text(event.title(mine: mine, partner: partner)).multilineTextAlignment(.center); Text(event.date.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary).monospacedDigit() }
                .font(.caption.weight(.medium)).foregroundStyle(.primary.opacity(0.8)).padding(.horizontal, 13).padding(.vertical, 7).background(Color.chatPage.opacity(theme.backdrop == "none" ? 0 : 0.6), in: Capsule()).background { if theme.backdrop == "none" { Capsule().fill(event.group.tint.opacity(0.09)) } }.contentShape(Capsule())
        }.buttonStyle(.plain).gesture(hold)
    }
    @ViewBuilder private func symbol(_ font: Font) -> some View {
        if let emoji = event.details.emoji, !emoji.isEmpty { Text(emoji).font(font) } else { Image(systemName: event.group.symbol).font(font.weight(.semibold)).foregroundStyle(event.group.tint) }
    }
    private var card: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                if event.details.picture == true, let id = event.refs.last { ChatEventPicture(path: event.kind == "lovenote" ? "/v1/love-notes/\(id)/image" : "/v1/moments/\(id)/thumbnail", fit: event.kind == "lovenote").frame(width: 236, height: 170).clipped() }
                HStack(alignment: .top, spacing: 11) {
                    symbol(.body).frame(width: 34, height: 34).background(event.group.tint.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title(mine: mine, partner: partner)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        if let detail = event.detail { Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(3) }
                    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }.padding(12).frame(width: event.details.picture == true ? 236 : nil, alignment: .leading)
            }.background(Color.chatTheirs).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain)
    }
}

/// A BeReal the way it is meant: large, upright, with its time. Below it stands whether the other one has seen it.
struct ChatInstantCard: View {
    let event: ChatEvent
    let mine: Bool
    let partner: String
    let original: () -> Void
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var page: String?
    @State private var viewing: ChatViewerItem?
    @State private var visible = false
    /// Older servers only name the pictures; the rest then comes from the own copy.
    private var pictures: [ChatEvent.Picture] {
        if let given = event.details.pictures, !given.isEmpty { return given }
        return event.refs.map { id in
            let record = app.records.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
            return ChatEvent.Picture(id: record?.id ?? id, assetID: record?.payload.assetIDs?.first, caption: record?.payload.caption ?? (id == event.refs.last ? event.details.caption : nil), capturedAt: record?.payload.capturedAt)
        }
    }
    private func seen(_ picture: ChatEvent.Picture) -> Date? { (picture.seenAt ?? app.openedRecords.first { $0.recordID == picture.id && $0.userID != event.ownerID }?.openedAt)?.rjDate }
    private func viewerItem(_ picture: ChatEvent.Picture) -> ChatViewerItem? {
        guard let asset = picture.assetID else { return nil }
        var payload = ChatPayload(); payload.text = picture.caption; payload.attachments = [ChatAttachment(assetID: asset, kind: .image, name: "BeReal.jpg", mime: "image/jpeg")]
        return ChatViewerItem(message: ChatMessage(id: picture.id, ownerID: event.ownerID, date: picture.capturedAt?.rjDate ?? event.date, payload: payload), index: 0)
    }
    var body: some View {
        let all = pictures, current = all.first { $0.id == page } ?? all.first
        VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
            ScrollView(.horizontal) { HStack(spacing: 0) { ForEach(all) { tile($0).id($0.id) } }.scrollTargetLayout() }
                .scrollTargetBehavior(.paging).scrollPosition(id: $page).scrollIndicators(.hidden).scrollDisabled(all.count < 2)
                .frame(width: 232, height: 309)
                .overlay(alignment: .topLeading) { Label("BeReal", systemImage: "camera.fill").font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule()).padding(10).allowsHitTesting(false) }
                .overlay(alignment: .topTrailing) { if all.count > 1 { Text("\((all.firstIndex { $0.id == current?.id } ?? 0) + 1)/\(all.count)").font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule()).padding(10).allowsHitTesting(false) } }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            if mine, let current {
                let when = seen(current)
                Label(when.map { "Angesehen " + (Calendar.current.isDateInToday($0) ? "" : $0.formatted(.dateTime.day().month(.abbreviated)) + ", ") + $0.formatted(date: .omitted, time: .shortened) } ?? "Noch nicht angesehen", systemImage: when == nil ? "eye.slash" : "eye.fill")
                    .font(.caption2.weight(.medium)).foregroundStyle(when == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.blue)).contentTransition(.opacity).animation(.easeOut(duration: 0.25), value: when).padding(.trailing, 6).accessibilityIdentifier("instant-seen")
            }
        }
        .onScrollVisibilityChange(threshold: 0.6) { visible = $0; tell() }
        .onChange(of: page) { _, _ in tell() }.onChange(of: phase) { _, _ in tell() }.onChange(of: app.path.isEmpty) { _, _ in tell() }
        .fullScreenCover(item: $viewing) { item in ChatViewer(items: all.compactMap(viewerItem), selection: item.id) }
    }
    private func tile(_ picture: ChatEvent.Picture) -> some View {
        Button { tell(picture); if let item = viewerItem(picture) { viewing = item } else { original() } } label: {
            ChatEventPicture(path: "/v1/moments/\(picture.id)/thumbnail")
                .overlay { if let item = viewerItem(picture) { SharpPicture(item: item) } }
                .frame(width: 232, height: 309).clipped()
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        if let caption = picture.caption, !caption.isEmpty { Text(caption).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading) }
                        Text((picture.capturedAt?.rjDate ?? event.date).formatted(date: .omitted, time: .shortened)).font(.caption.weight(.medium)).monospacedDigit().opacity(0.9)
                    }.foregroundStyle(.white).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("BeReal von \(mine ? "dir" : partner)" + (picture.caption.map { ", " + $0 } ?? "")).accessibilityHint("Groß ansehen")
    }
    /// Seen means: it was really on the screen, with the app open in front.
    private func tell(_ picture: ChatEvent.Picture? = nil) {
        guard !mine, phase == .active, picture != nil || visible && app.path.isEmpty, let shown = picture ?? pictures.first(where: { $0.id == page }) ?? pictures.first else { return }
        app.sawInstant(shown.id, already: seen(shown) != nil)
    }
}
/// Lies over the small preview as soon as the real picture is there.
private struct SharpPicture: View {
    let item: ChatViewerItem
    @Environment(AppState.self) private var app
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image = image ?? ChatMedia.shared.peek(item.attachment.assetID) { Image(uiImage: image).resizable().aspectRatio(contentMode: .fill).transition(.opacity) } }
            .task(id: item.id) { if let sharp = await ChatMedia.shared.thumbnail(item.attachment, of: item.message, api: app.api) { withAnimation(.easeOut(duration: 0.2)) { image = sharp } } }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
extension AppState {
    /// Told once per BeReal. Without a connection the next look tries again.
    func sawInstant(_ id: String, already: Bool = false) {
        guard !already, let me = self.me?.id, !openedRecords.contains(where: { $0.recordID == id && $0.userID == me }) else { return }
        let entry = OpenedRecord(recordID: id, userID: me, openedAt: Date.now.rjISO8601); openedRecords.append(entry)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return }
        #endif
        Task { do { try await api.markOpened(id: id) } catch { openedRecords.removeAll { $0.recordID == id && $0.userID == me } } }
    }
}

struct ChatEventPicture: View {
    let path: String
    var fit = false
    @Environment(AppState.self) private var app
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()
    var body: some View {
        ZStack { Rectangle().fill(.quaternary); if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill).transition(.opacity) } else { Image(systemName: "photo").foregroundStyle(.tertiary) } }
            .task(id: path) {
                if let known = Self.cache.object(forKey: path as NSString) { image = known; return }
                guard let data = try? await app.api.eventPicture(path), let picture = UIImage(data: data) else { return }
                let small = await picture.byPreparingThumbnail(ofSize: CGSize(width: 720, height: 720 * picture.size.height / max(1, picture.size.width))) ?? picture
                Self.cache.setObject(small, forKey: path as NSString); withAnimation(.easeOut(duration: 0.2)) { image = small }
            }.accessibilityHidden(true)
    }
}
extension APIClient {
    func eventPicture(_ path: String) async throws -> Data {
        let (data, answer) = try await URLSession.shared.data(for: try request(path: path, method: "GET"))
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw APIClientError.invalidResponse }
        return data
    }
}

/// A new fart is a message of its own: listen, see its shape, rate, react. Tapping it opens the studio.
struct ChatFartCard: View {
    let clip: FartClip
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let open: () -> Void
    @Environment(AppState.self) private var app
    @State private var rating = false
    @State private var comments = false
    private var live: FartClip { app.farts.first { $0.id == clip.id && ($0.revision ?? 0) >= (clip.revision ?? 0) } ?? clip }
    var body: some View {
        let clip = live, studio = app.studio, playing = studio.playingID == clip.id, ink: Color = mine ? theme.ink : .primary
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                HStack(spacing: 9) {
                    Text(FartCategory(rawValue: clip.category)?.emoji ?? "💨").font(.title3)
                    VStack(alignment: .leading, spacing: 0) { Text(clip.title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading); Text(clip.category).font(.caption).opacity(0.75) }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.bold)).opacity(0.5)
                }.contentShape(Rectangle())
            }.accessibilityHint("Öffnet das Furzstudio")
            HStack(spacing: 10) {
                Button { Haptics.impact(.light); studio.togglePlayback(clip, api: app.api) } label: {
                    ZStack { if studio.loadingID == clip.id { ProgressView().tint(mine ? theme.tint : .white) } else { Image(systemName: playing ? "stop.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) } }
                        .font(.body.weight(.semibold)).foregroundStyle(mine ? AnyShapeStyle(theme.tint) : AnyShapeStyle(.white)).frame(width: 38, height: 38).background(mine ? AnyShapeStyle(theme.ink) : AnyShapeStyle(LovePalette.violet), in: Circle()).contentShape(Circle())
                }.accessibilityLabel(playing ? "Wiedergabe stoppen" : "Furz abspielen").accessibilityIdentifier("chat-fart-play")
                AudioWaveform(values: clip.waveform, tint: mine ? theme.ink : LovePalette.violet, progress: playing && studio.playbackDuration > 0 ? studio.playbackTime / studio.playbackDuration : 0).frame(height: 30)
                Text(String(format: "%.1f s", clip.duration)).font(.caption.monospacedDigit()).opacity(0.8)
            }
            if !clip.caption.isEmpty { Text(clip.caption).font(.footnote).opacity(0.9) }
            FartStateLine(clip: clip, mine: mine)
            HStack(spacing: 3) {
                Button { if mine { open() } else { rating = true } } label: { HStack(spacing: 2) { ForEach(1...5, id: \.self) { Image(systemName: (clip.stars ?? 0) >= $0 ? "star.fill" : "star") } }.font(.caption).foregroundStyle(mine ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.orange)).frame(minHeight: 30).contentShape(Rectangle()) }
                    .accessibilityLabel(clip.stars.map { "\($0) von 5 Sternen" } ?? "Noch keine Bewertung").accessibilityHint(mine ? "" : "Bewerten")
                Spacer(minLength: 8)
                Button { comments = true } label: { Label("\(clip.commentCount ?? 0)", systemImage: "bubble.left.fill").font(.caption.weight(.semibold)).frame(minWidth: 34, minHeight: 30).contentShape(Rectangle()) }.accessibilityLabel("\(clip.commentCount ?? 0) Kommentare")
            }
            HStack(spacing: 6) {
                ForEach(["😂", "💨", "❤️", "🏆"], id: \.self) { emoji in
                    let chosen = clip.reactions.contains { $0.userID == app.me?.id && $0.emoji == emoji }, count = clip.reactions.filter { $0.emoji == emoji }.count
                    Button { Haptics.selection(); Task { await app.reactToFart(clip, emoji: emoji) } } label: { HStack(spacing: 2) { Text(emoji).font(.footnote); if count > 0 { Text("\(count)").font(.caption2.weight(.bold)) } }.frame(maxWidth: .infinity).frame(height: 30).background((mine ? theme.ink : Color.primary).opacity(chosen ? 0.28 : 0.08), in: Capsule()).contentShape(Capsule()) }.accessibilityLabel("Reaktion " + emoji).accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }
        .buttonStyle(.plain).foregroundStyle(ink).padding(13).frame(width: 272).background { BubbleFill(mine: mine, theme: theme) }
        .sheet(isPresented: $rating) { FartRatingView(clip: clip) }.sheet(isPresented: $comments) { FartCommentsView(clip: clip) }
    }
}
