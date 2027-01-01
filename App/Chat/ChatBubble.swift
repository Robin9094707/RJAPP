import AVFoundation
import MapKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// What a row can ask the conversation to do.
@MainActor final class ChatActions {
    var open: (ChatMessage, Int) -> Void = { _, _ in }
    var hold: (ChatRow, CGRect) -> Void = { _, _ in }
    var reply: (ChatMessage) -> Void = { _ in }
    var jump: (String) -> Void = { _ in }
    var replay: (ChatMessage) -> Void = { _ in }
    var failed: (ChatRow) -> Void = { _ in }
    var original: (ChatEvent) -> Void = { _ in }
    var answer: (ChatEvent) -> Void = { _ in }
    var more: (ChatEvent, CGRect) -> Void = { _, _ in }
}

struct BubbleShape: Shape {
    let mine: Bool
    var tail = true
    /// Pictures are drawn this much wider so that the tail shows the picture too.
    var bleed: CGFloat = 0
    func path(in full: CGRect) -> Path {
        let r = CGRect(x: full.minX + (mine ? 0 : bleed), y: full.minY, width: max(0, full.width - bleed), height: full.height)
        let radius = min(18.5, r.height / 2)
        var path = Path(roundedRect: r, cornerRadius: radius, style: .continuous)
        guard tail else { return path }
        let x = r.maxX, y = r.maxY
        var end = Path()
        end.move(to: CGPoint(x: x, y: y - 17))
        end.addCurve(to: CGPoint(x: x + 6, y: y), control1: CGPoint(x: x, y: y - 7), control2: CGPoint(x: x + 2.2, y: y - 2.4))
        end.addCurve(to: CGPoint(x: x - 10.5, y: y - 3.6), control1: CGPoint(x: x, y: y + 0.6), control2: CGPoint(x: x - 6, y: y - 0.6))
        end.addLine(to: CGPoint(x: x - 15, y: y - 17)); end.closeSubpath()
        path = path.union(end)
        return mine ? path : path.applying(CGAffineTransform(scaleX: -1, y: 1).concatenating(CGAffineTransform(translationX: r.minX + r.maxX, y: 0)))
    }
}

struct BubbleFill: View {
    let mine: Bool
    let theme: ChatTheme
    var tail = true
    /// In its own colour, also on the other side.
    var painted = false
    var body: some View {
        let shape = BubbleShape(mine: mine, tail: tail)
        // Part of the bubble itself. A gradient tied to the place on the screen came loose from the words whenever the keyboard moved.
        if mine || painted { shape.fill(theme.gradient) } else { shape.fill(Color.chatTheirs) }
    }
}

struct ChatRowView: View, Equatable {
    let row: ChatRow
    let mine: Bool
    let theme: ChatTheme
    let quoted: ChatMessage?
    let quotedMine: Bool
    let partner: String
    let highlighted: Bool
    let actions: ChatActions
    static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.mine == b.mine && a.theme == b.theme && a.quoted == b.quoted && a.quotedMine == b.quotedMine && a.highlighted == b.highlighted && a.partner == b.partner }

    @State private var pressed = false
    @State private var frame = FrameBox()
    /// Set in the conversation. There the row does not hear when the list scrolls, so its place is asked for when it is needed.
    @Environment(\.chatRowBox) private var box
    @State private var pull: CGFloat = 0
    @State private var arrival = 0
    private final class FrameBox {
        var rect = CGRect.zero, size = CGSize.zero
        /// The bubble shrinks a little under the finger; lifted out it needs its full size, or its words would wrap anew.
        var full: CGRect { CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height) }
    }

    var body: some View {
        switch row.kind {
        case .day(let date): dayLine(date)
        case .message: if let message = row.message { line(message) }
        case .event: if let event = row.event { ChatEventView(event: event, mine: mine, theme: theme, partner: partner, actions: actions) }
        }
    }
    private func dayLine(_ date: Date) -> some View {
        let day = Calendar.current.isDateInToday(date) ? "Heute" : Calendar.current.isDateInYesterday(date) ? "Gestern" : Date.now.timeIntervalSince(date) < 6 * 86400 ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).year(Calendar.current.isDate(date, equalTo: .now, toGranularity: .year) ? .omitted : .defaultDigits))
        return (Text(day).fontWeight(.semibold) + Text(" " + date.formatted(date: .omitted, time: .shortened)))
            .font(.caption2).foregroundStyle(theme.backdrop == "none" ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary.opacity(0.7)))
            .frame(maxWidth: .infinity).padding(.top, 18).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
    }
    private func line(_ message: ChatMessage) -> some View {
        let effect = message.payload.playable
        return VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
            if let quoted, !message.deleted { quote(quoted) }
            HStack(alignment: .bottom, spacing: 8) {
                if mine { Spacer(minLength: 58) }
                if row.outgoing?.failure != nil { Button { actions.failed(row) } label: { Image(systemName: "exclamationmark.circle.fill").font(.title2).foregroundStyle(.red) }.accessibilityLabel("Nicht gesendet. Optionen") }
                ChatBubbleContent(row: row, message: message, mine: mine, theme: theme, partner: partner, actions: actions)
                    .modifier(ChatArrival(effect: effect, trigger: arrival, mine: mine)).modifier(EffectDance(id: message.id, active: effect?.fullScreen == true))
                    .overlay(alignment: mine ? .topLeading : .topTrailing) { if !message.reactions.isEmpty { ReactionBadge(reactions: message.reactions, own: ChatStore.shared.me, theme: theme).offset(x: mine ? -15 : 15, y: -19) } }
                    .onGeometryChange(for: CGRect.self) { [inside = box != nil] in inside ? $0.frame(in: .named("chat-row")) : $0.frame(in: .global) } action: { [frame, box] value in frame.rect = value; box?.bubble = value }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { [frame] value in frame.size = value }
                    .modifier(ChatLiftedAway(id: row.id))
                    .scaleEffect(pressed ? 0.955 : 1).animation(.spring(duration: 0.3, bounce: 0.3), value: pressed)
                    .gesture(ChatHold(pressing: { pressed = $0 && !message.deleted }) {
                        if row.outgoing != nil { actions.failed(row) } else if !message.deleted { Haptics.impact(.medium); actions.hold(row, box?.onScreen(frame.full) ?? frame.full) }
                    })
                if !mine { Spacer(minLength: 58) }
            }
            if effect != nil, !message.deleted { Button { replay(message, effect!) } label: { Label("Mit \(message.payload.effectTitle ?? effect!.title) gesendet", systemImage: "arrow.counterclockwise").font(.caption2.weight(.semibold)) }.tint(theme.tint).padding(.horizontal, 6).padding(.top, 1) }
            if message.payload.editedAt != nil, !message.deleted { Text("Bearbeitet").font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 6) }
            if message.payload.hasOrigin, !message.deleted { ChatFromWatch(watch: message.payload.fromWatch, quick: message.payload.quickReply, siri: message.payload.bySiri) }
            if mine, message.payload.silent == true, !message.deleted { Image(systemName: "bell.slash.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary).padding(.horizontal, 6).accessibilityLabel("Still gesendet").accessibilityIdentifier("chat-silent") }
            if row.outgoing != nil { sending(message) }
            else if let status = row.status { ChatDelivery(status: status, symbols: message.deliveredAt == nil && message.readAt == nil ? [] : message.reached) }
        }
        .padding(.top, message.reactions.isEmpty || message.deleted ? 0 : 17)
        .padding(.top, row.first ? 7 : 0)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .background { if highlighted { RoundedRectangle(cornerRadius: 16).fill(theme.tint.opacity(0.16)).padding(.horizontal, -8).padding(.vertical, -4).transition(.opacity) } }
        .offset(x: pull)
        .overlay(alignment: .leading) { if pull > 4 { Image(systemName: "arrowshape.turn.up.left.fill").font(.subheadline).foregroundStyle(theme.tint).frame(width: 32, height: 32).background(.regularMaterial, in: Circle()).scaleEffect(min(1, pull / 52)).opacity(min(1, pull / 40)) } }
        .overlay(alignment: .bottomTrailing) { Text(message.date.formatted(date: .omitted, time: .shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 54, alignment: .leading).offset(x: 78, y: -6).modifier(ChatRevealOnly()).accessibilityHidden(true) }
        .gesture(ChatSwipe(replyable: !message.deleted && row.outgoing == nil) { distance in pull = distance } ended: { reply in withAnimation(.spring(duration: 0.35, bounce: 0.3)) { pull = 0 }; if reply { actions.reply(message) } })
        .onAppear {
            guard effect != nil, arrival == 0 else { return }
            if mine { if Date.now.timeIntervalSince(message.date) < 20 { arrival = 1 } } else if ChatStore.shared.landing == message.id { ChatStore.shared.landing = nil; arrival = 1 }
        }
        .onReceive(NotificationCenter.default.publisher(for: .chatEffectLanded)) { note in if effect != nil, note.object as? String == message.id { ChatStore.shared.landing = nil; arrival += 1 } }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Antworten") { actions.reply(message) }
        .accessibilityAction(named: "Reaktion und mehr") { actions.hold(row, box?.onScreen(frame.full) ?? frame.full) }
    }
    private func replay(_ message: ChatMessage, _ effect: ChatEffect) { if effect.fullScreen { actions.replay(message) } else { arrival += 1 } }
    @ViewBuilder private func sending(_ message: ChatMessage) -> some View {
        if let failure = row.outgoing?.failure { Button { actions.failed(row) } label: { Text("Nicht gesendet · " + failure).font(.caption2.weight(.medium)).multilineTextAlignment(.trailing) }.tint(.red).padding(.horizontal, 6) }
        else { ChatSendingLine(id: message.id, hasFiles: row.outgoing?.hasFiles == true, tint: theme.tint) }
    }
    /// The quoted message, small and outlined, joined by a line like in Messages.
    private func quote(_ message: ChatMessage) -> some View {
        Button { actions.jump(message.id) } label: {
            HStack(spacing: 7) {
                if let item = message.payload.items.first, item.visual || item.kind == .sticker, !message.deleted { ChatThumb(item: item, message: message, small: true).frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(quotedMine ? "Du" : partner).font(.caption2.weight(.semibold))
                    Text(message.deleted ? "Nachricht wurde gelöscht" : message.payload.effect == "ink" ? "Geheimtinte" : message.payload.summary).font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color.chatPage.opacity(theme.backdrop == "none" ? 0 : 0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(quotedMine ? theme.tint.opacity(0.45) : Color.secondary.opacity(0.35), lineWidth: 1.2) }
        }.buttonStyle(.plain).frame(maxWidth: 260, alignment: mine ? .trailing : .leading).padding(.top, 5).accessibilityLabel("Antwort auf: " + message.payload.summary)
    }
}

private struct ChatSendingLine: View {
    let id: String
    let hasFiles: Bool
    let tint: Color
    var body: some View {
        let sender = ChatSender.shared, value = sender.progress[id]
        HStack(spacing: 6) {
            if hasFiles, let value { ProgressView(value: value).frame(width: 74).tint(tint); Text("\(Int(value * 100)) %").monospacedDigit() }
            Text(sender.waiting ? "Eingereiht · wartet auf Internet" : "Wird gesendet …")
        }.font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 6)
    }
}

private struct ReactionRing: View {
    let emoji: String
    let big: Bool
    var body: some View {
        if big { Circle().strokeBorder(LinearGradient(colors: ChatSuperEffect.Mood(emoji).colors, startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5) }
        else { Circle().strokeBorder(Color.chatPage, lineWidth: 2) }
    }
}
private struct ReactionDot: View {
    let emoji: String
    let big: Bool
    let fill: AnyShapeStyle
    var body: some View {
        let size: CGFloat = big ? 21 : 17
        Text(emoji).font(.system(size: size)).frame(width: 33, height: 33)
            .background { Circle().fill(fill) }
            .overlay { ReactionRing(emoji: emoji, big: big) }
    }
}
struct ReactionBadge: View {
    let reactions: [ChatReaction]
    let own: String
    let theme: ChatTheme
    var body: some View {
        HStack(spacing: -7) {
            ForEach(reactions, id: \.userID) { reaction in
                ReactionDot(emoji: reaction.emoji, big: reaction.big == true, fill: reaction.userID == own ? AnyShapeStyle(theme.tint.gradient) : AnyShapeStyle(Color.chatTheirs))
                    .transition(.scale(scale: 0.1, anchor: .bottom).combined(with: .opacity))
                    .id(reaction.userID + reaction.emoji)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel("Reaktionen: " + reactions.map(\.emoji).joined(separator: ", "))
    }
}

/// Holding a bubble. A SwiftUI long press loses against buttons inside, so holding a picture opened it instead of the menu.
struct ChatHold: UIGestureRecognizerRepresentable {
    let pressing: (Bool) -> Void
    let held: () -> Void
    final class Recognizer: UILongPressGestureRecognizer {
        var pressing: ((Bool) -> Void)?
        private var soon: DispatchWorkItem?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            // Not at once: a finger that only scrolls should not make bubbles twitch.
            let work = DispatchWorkItem { [weak self] in if self?.state == .possible { self?.pressing?(true) } }
            soon?.cancel(); soon = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
        }
        override func reset() { super.reset(); soon?.cancel(); pressing?(false) }
    }
    final class Judge: NSObject, UIGestureRecognizerDelegate {
        /// Buttons and links wait until the finger is lifted early; scrolling and swiping do not.
        func gestureRecognizer(_ hold: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { !(other is UIPanGestureRecognizer) }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func makeUIGestureRecognizer(context: Context) -> Recognizer { let hold = Recognizer(); hold.delegate = context.coordinator; hold.minimumPressDuration = 0.34; hold.allowableMovement = 12; hold.pressing = pressing; return hold }
    func updateUIGestureRecognizer(_ recognizer: Recognizer, context: Context) { recognizer.pressing = pressing }
    func handleUIGestureRecognizerAction(_ recognizer: Recognizer, context: Context) { if recognizer.state == .began { pressing(false); held() } }
}

/// Horizontal only: scrolling stays untouched, and going back from the very edge as well.
struct ChatSwipe: UIGestureRecognizerRepresentable {
    let replyable: Bool
    let moved: (CGFloat) -> Void
    let ended: (Bool) -> Void
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var replyable = true, armed = false
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let speed = pan.velocity(in: view)
            guard abs(speed.x) > abs(speed.y) * 1.5 else { return false }
            return speed.x < 0 || (replyable && pan.location(in: view.window).x > 34)
        }
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer && !(other.view is UIScrollView) }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let pan = UIPanGestureRecognizer(); pan.delegate = context.coordinator; pan.maximumNumberOfTouches = 1; return pan }
    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) { context.coordinator.replyable = replyable }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: pan.view).x, state = context.coordinator
        switch pan.state {
        case .changed:
            if x < 0 { ChatReveal.shared.offset = -min(66, -x * 0.7); moved(0) }
            else if ChatReveal.shared.offset == 0, replyable {
                let distance = x < 70 ? x * 0.8 : 56 + (x - 70) * 0.15; moved(distance)
                if (distance > 50) != state.armed { state.armed.toggle(); if state.armed { Haptics.impact(.light) } }
            }
        case .ended, .cancelled, .failed:
            withAnimation(.spring(duration: 0.35, bounce: 0.1)) { ChatReveal.shared.offset = 0 }
            ended(state.armed && pan.state == .ended); state.armed = false
        default: break
        }
    }
}
/// While a message is lifted out, its place in the conversation is empty, like in Messages. Otherwise it could be seen twice.
@MainActor @Observable final class ChatLifted { static let shared = ChatLifted(); var id: String?; @ObservationIgnored var leaving: [String: CGFloat] = [:] }
/// Takes over the place of a deleted message and closes the gap calmly, so nothing around it jumps.
private struct ChatFarewell: View {
    let id: String
    let mine: Bool
    @State private var spare: CGFloat
    init(id: String, mine: Bool) { self.id = id; self.mine = mine; _spare = State(initialValue: max(0, (ChatLifted.shared.leaving[id] ?? 0) - 36)) }
    var body: some View {
        Label("Nachricht wurde gelöscht", systemImage: "nosign").font(.subheadline.italic()).foregroundStyle(.secondary)
            .padding(.horizontal, 13).padding(.vertical, 8).background { BubbleShape(mine: mine, tail: false).stroke(Color.secondary.opacity(0.35), lineWidth: 1) }
            .padding(.vertical, spare / 2)
            .onAppear { guard spare > 0 else { return }; ChatLifted.shared.leaving[id] = nil; withAnimation(.smooth(duration: 0.4)) { spare = 0 } }
    }
}
struct ChatLiftedAway: ViewModifier { let id: String; func body(content: Content) -> some View { content.opacity(ChatLifted.shared.id == id ? 0 : 1) } }
/// Pulling the conversation to the left shows the time of every message.
@MainActor @Observable final class ChatReveal { static let shared = ChatReveal(); var offset: CGFloat = 0 }

/// The time at the side exists only while somebody pulls.
struct ChatRevealOnly: ViewModifier { func body(content: Content) -> some View { content.opacity(ChatReveal.shared.offset < 0 ? 1 : 0) } }

// MARK: Contents

struct ChatBubbleContent: View {
    let row: ChatRow
    let message: ChatMessage
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let actions: ChatActions
    private var payload: ChatPayload { message.payload }
    private var paint: ChatTheme? { theme.painted(payload.color) }
    private var look: ChatTheme { paint ?? theme }
    private var ink: Color { mine || paint != nil ? look.ink : .primary }
    var body: some View {
        if message.deleted {
            ChatFarewell(id: row.id, mine: mine)
        } else if let guarded = payload.guarded {
            ChatGuardCard(message: message, guarded: guarded, mine: mine, theme: look, sending: row.outgoing != nil)
        } else {
            let items = payload.items, pictures = items.filter(\.visual), words = payload.words
            let parts = [!pictures.isEmpty, payload.place != nil, payload.referenceID != nil, !words.isEmpty].filter { $0 }.count + items.filter { !$0.visual }.count
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if payload.notificationPriority == "urgent" { Label("Wichtig", systemImage: "exclamationmark.bubble.fill").font(.caption2.weight(.bold)).foregroundStyle(.orange).padding(.horizontal, 6) }
                if payload.forwarded == true { Label("Weitergeleitet", systemImage: "arrowshape.turn.up.right.fill").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 6) }
                if !pictures.isEmpty { ChatPictures(message: message, items: items, mine: mine, tail: row.last && parts == 1, actions: actions).modifier(ChatInk(active: payload.effect == "ink", dust: .white)) }
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    switch item.kind {
                    case .sticker: ChatSticker(item: item, message: message)
                    case _ where item.isSong: ChatSongCard(item: item, message: message, mine: mine, ink: ink).padding(.horizontal, 11).padding(.vertical, 10).background { BubbleFill(mine: mine, theme: look, tail: row.last && words.isEmpty && index == items.count - 1, painted: paint != nil) }
                    case .audio: VStack(alignment: .leading, spacing: 0) { ChatVoiceBubble(item: item, message: message, mine: mine, ink: ink, row: row.outgoing == nil && item.assetID == items.first(where: { $0.kind == .audio })?.assetID); if row.outgoing == nil, item.assetID == items.first(where: { $0.kind == .audio })?.assetID { ChatTranscript(message: message, ink: ink) } }.padding(.horizontal, 11).padding(.vertical, 8).background { BubbleFill(mine: mine, theme: look, tail: row.last && words.isEmpty, painted: paint != nil) }
                    case .file: Button { actions.open(message, index) } label: { ChatFileLabel(item: item, ink: ink) }.buttonStyle(.plain).padding(.horizontal, 11).padding(.vertical, 9).background { BubbleFill(mine: mine, theme: look, tail: row.last && words.isEmpty && index == items.count - 1, painted: paint != nil) }
                    default: EmptyView()
                    }
                }
                if let place = payload.place { ChatPlaceCard(place: place, mine: mine, tail: row.last && words.isEmpty) }
                if payload.referenceID != nil { NavigationLink { PlannerView() } label: { Label("Gemeinsamen Plan öffnen", systemImage: "alarm.fill").font(.subheadline.weight(.semibold)).foregroundStyle(ink).padding(.horizontal, 13).padding(.vertical, 9).background { BubbleFill(mine: mine, theme: look, tail: false, painted: paint != nil) } }.buttonStyle(.plain) }
                if !words.isEmpty { text(words) }
                if let removed = payload.removed, !removed.isEmpty { ChatGoneNote(removed: removed, mine: mine, partner: partner) }
                if payload.autoplay == true { Label("Süße Nachricht · beim Öffnen", systemImage: "heart.fill").font(.caption2).foregroundStyle(LovePalette.pink).padding(.horizontal, 6) }
            }
        }
    }
    @ViewBuilder private func text(_ words: String) -> some View {
        if payload.effect != "ink", paint == nil, payload.formats == nil, let count = ChatText.onlyEmoji(words) {
            Text(words).font(.system(size: count == 1 ? 62 : count == 2 ? 52 : 44)).padding(.vertical, 1).onTapGesture(count: 2) { heart() }
        } else {
            let link = payload.effect == "ink" ? nil : ChatLinks.first(in: payload.shownWords)
            ChatLinkStack {
                if let link { ChatLinkCard(url: link, mine: mine, ink: ink, alone: words == link.absoluteString) }
                if link == nil || words != link?.absoluteString { ChatWords(words: words, formats: payload.formats, id: message.id, ink: ink, ground: mine || paint != nil ? look.tint : .chatTheirs, still: payload.effect == "ink").font(.body).foregroundStyle(ink).tint(ink).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 13).padding(.vertical, 8) }
            }
            .modifier(ChatInk(active: payload.effect == "ink", dust: ink))
            .background { BubbleFill(mine: mine, theme: look, tail: row.last, painted: paint != nil) }
            .contentShape(BubbleShape(mine: mine, tail: false))
            .simultaneousGesture(TapGesture(count: 2).onEnded { heart() })
        }
    }
    private func heart() { guard row.outgoing == nil else { return }; ChatStore.shared.react(message, message.reactions.contains { $0.userID == ChatStore.shared.me && $0.emoji == "❤️" } ? nil : "❤️") }
}

/// The words of a bubble. Most are plain; only formatted ones pay for letters that move or hide.
private struct ChatWords: View {
    let words: String
    let formats: [TextSpan]?
    let id: String
    let ink: Color
    let ground: Color
    let still: Bool
    @Environment(\.chatRowBox) private var box
    @Environment(\.resting) private var resting
    var body: some View {
        if let formats, !formats.isEmpty { RichWords(text: words, spans: formats, key: id, ink: ink, ground: ground, links: ChatText.links(in: words), moving: !still && !resting && box?.seen != false, touch: !still) }
        else { Text(ChatText.linked(words, ink: ink)) }
    }
}

enum ChatText {
    static func links(in text: String) -> [(NSRange, URL)] {
        var found: [(NSRange, URL)] = []
        detector?.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, _ in
            if let match, let url = match.url ?? match.phoneNumber.flatMap({ URL(string: "tel:" + $0.filter { $0.isNumber || $0 == "+" }) }) { found.append((match.range, url)) }
        }
        return found
    }
    private final class Prepared {
        let value: AttributedString
        init(_ value: NSAttributedString) { self.value = AttributedString(value) }
    }
    private static let cache: NSCache<NSString, Prepared> = {
        let cache = NSCache<NSString, Prepared>()
        cache.countLimit = 384
        cache.totalCostLimit = 1 << 20
        return cache
    }()
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue | NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
    static func linked(_ text: String, ink: Color) -> AttributedString {
        if let known = cache.object(forKey: text as NSString) { return known.value }
        let result = NSMutableAttributedString(string: text)
        detector?.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, _ in
            guard let match else { return }
            let url = match.url ?? match.phoneNumber.flatMap { URL(string: "tel:" + $0.filter { $0.isNumber || $0 == "+" }) }
            if let url { result.addAttributes([.link: url, .underlineStyle: 1], range: match.range) }
        }
        let prepared = Prepared(result)
        cache.setObject(prepared, forKey: text as NSString, cost: text.utf8.count)
        return prepared.value
    }
    static func onlyEmoji(_ text: String) -> Int? {
        var count = 0
        for character in text where !character.isWhitespace {
            guard count < 3, !character.isLetter,
                  character.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) else { return nil }
            count += 1
        }
        return count == 0 ? nil : count
    }
}

struct ChatThumb: View {
    let item: ChatAttachment
    let message: ChatMessage
    var fit = false
    /// A small tile or the picture beside a quote.
    var small = false
    @Environment(AppState.self) private var app
    @State private var image: UIImage?
    @State private var blurred: UIImage?
    private var known: UIImage? { ChatMedia.shared.peek(item.assetID) ?? (small ? ChatMedia.shared.peek(item.assetID + "-small") : nil) }
    var body: some View {
        Color.clear.overlay {
            if let image = image ?? known { Image(uiImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill).transition(.opacity) }
            else if let blurred { Image(uiImage: blurred).resizable().aspectRatio(contentMode: fit ? .fit : .fill).blur(radius: 10, opaque: true) }
            else if !fit { Rectangle().fill(.quaternary).overlay { Image(systemName: item.kind == .video ? "video.fill" : "photo.fill").foregroundStyle(.tertiary) } }
        }
        .clipped()
        .task(id: [message.id, item.assetID]) {
            // Already in memory, for example when scrolling back: nothing to prepare a second time.
            if let known { image = known; blurred = nil; return }
            if image == nil, let data = item.preview.flatMap({ Data(base64Encoded: $0) }) { blurred = UIImage(data: data) }
            if let loaded = await small ? ChatMedia.shared.tile(item, of: message, api: app.api) : ChatMedia.shared.thumbnail(item, of: message, api: app.api) {
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: image == nil && blurred != nil ? 0.25 : 0)) { image = loaded; blurred = nil }
            }
        }
    }
}

private struct ChatPictures: View {
    let message: ChatMessage
    let items: [ChatAttachment]
    let mine: Bool
    let tail: Bool
    let actions: ChatActions
    private var bleed: CGFloat { tail ? 7 : 0 }
    private var pictures: [(Int, ChatAttachment)] { Array(items.enumerated()).filter(\.element.visual).map { ($0.offset, $0.element) } }
    var body: some View {
        let list = pictures
        if list.count == 1 {
            let (index, item) = list[0], ratio = item.ratio, width = min(256, 320 * ratio)
            tile(index, item).frame(width: width + bleed, height: width / ratio).clipShape(BubbleShape(mine: mine, tail: tail, bleed: bleed)).padding(mine ? .trailing : .leading, -bleed)
        } else {
            let shown = Array(list.prefix(4)), rest = list.count - shown.count
            VStack(spacing: 2.5) {
                ForEach(0..<((shown.count + 1) / 2), id: \.self) { line in
                    HStack(spacing: 2.5) {
                        ForEach(shown[(line * 2)..<min(shown.count, line * 2 + 2)], id: \.0) { index, item in
                            tile(index, item).frame(maxWidth: .infinity).frame(height: shown.count == 3 && line == 1 ? 150 : 128)
                                .overlay { if rest > 0, index == shown.last?.0 { ZStack { Color.black.opacity(0.45); Text("+\(rest)").font(.title.weight(.semibold)).foregroundStyle(.white) }.allowsHitTesting(false) } }
                        }
                    }
                }
            }.frame(width: 260 + bleed).clipShape(BubbleShape(mine: mine, tail: tail, bleed: bleed)).padding(mine ? .trailing : .leading, -bleed)
        }
    }
    private func tile(_ index: Int, _ item: ChatAttachment) -> some View {
        Button { actions.open(message, index) } label: {
            ZStack {
                if item.kind == .gif { ChatGIF(item: item, message: message) } else { ChatThumb(item: item, message: message) }
                if item.kind == .video {
                    Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).frame(width: 52, height: 52).background(.black.opacity(0.38), in: Circle()).overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.7) }
                    if let seconds = item.duration, seconds > 0 { Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.42), in: Capsule()).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(9) }
                }
                if item.kind == .live { Image(systemName: "livephoto").font(.callout.weight(.semibold)).foregroundStyle(.white).shadow(radius: 3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(10) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(item.kind == .video ? "Video öffnen" : item.kind == .live ? "Live Photo öffnen" : item.kind == .gif ? "GIF öffnen" : "Foto öffnen")
    }
}

/// Plays a GIF or animated sticker without loading all of its pictures at once.
struct ChatGIF: View {
    let item: ChatAttachment
    let message: ChatMessage
    var fit = false
    @Environment(AppState.self) private var app
    @State private var file: URL?
    /// The small preview has a white ground, so a sticker shows it only when the real picture cannot be loaded.
    @State private var missing = false
    var body: some View {
        ZStack { if file == nil, item.kind != .sticker || missing { ChatThumb(item: item, message: message, fit: fit) }; if let file { AnimatedPicture(file: file, fit: fit).allowsHitTesting(false) } }.contentShape(Rectangle())
            .task(id: item.assetID) {
                if item.assetID.isEmpty { file = ChatSender.shared.items.first { $0.id == message.id }?.files.first { !$0.isVideo && message.payload.attachments?[safe: $0.index] == item }.map { ChatOutbox.home(message.id).appendingPathComponent($0.file) } }
                else {
                    let loaded = try? await ChatMedia.shared.file(item, api: app.api)
                    guard !Task.isCancelled else { return }
                    file = loaded
                }
                missing = file == nil
            }
    }
}
private struct AnimatedPicture: UIViewRepresentable {
    let file: URL
    let fit: Bool
    final class Host: UIImageView { var stop = false; var shown: URL?; override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric) } }
    func makeUIView(context: Context) -> Host { let view = Host(); view.clipsToBounds = true; return view }
    func updateUIView(_ view: Host, context: Context) {
        view.contentMode = fit ? .scaleAspectFit : .scaleAspectFill
        guard view.shown != file else { return }
        view.shown = file
        // The still picture comes first: the player below refuses files with a single picture, and an ordinary sticker stayed invisible.
        view.image = UIImage(contentsOfFile: file.path)
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)
        guard !UIAccessibility.isReduceMotionEnabled, let source, CGImageSourceGetCount(source) > 1 else { return }
        let current = file
        CGAnimateImageAtURLWithBlock(file as CFURL, nil) { [weak view] _, image, stop in
            guard let view, !view.stop, view.shown == current else { stop.pointee = true; return }
            view.image = UIImage(cgImage: image)
        }
    }
    static func dismantleUIView(_ view: Host, coordinator: ()) { view.stop = true }
}
private struct ChatSticker: View {
    let item: ChatAttachment
    let message: ChatMessage
    var body: some View { ChatGIF(item: item, message: message, fit: true).frame(width: 138 * min(1.25, max(0.8, item.ratio)), height: 138).shadow(color: .black.opacity(0.12), radius: 3, y: 1).accessibilityLabel("Sticker") }
}

struct ChatFileLabel: View {
    let item: ChatAttachment
    var ink: Color = .primary
    var body: some View {
        HStack(spacing: 11) {
            let ending = ((item.name ?? "") as NSString).pathExtension.uppercased()
            ZStack { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ink.opacity(0.14)); if ending.isEmpty || ending.count > 4 { Image(systemName: "doc.fill") } else { Text(ending).font(.caption2.weight(.heavy)) } }.frame(width: 38, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name ?? "Datei").font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                if let size = item.size { Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption).opacity(0.75) }
            }
        }.foregroundStyle(ink).frame(maxWidth: 232, alignment: .leading).contentShape(Rectangle())
    }
}

private struct ChatPlaceCard: View {
    let place: ChatPlace
    let mine: Bool
    let tail: Bool
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var scheme
    private static let maps: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 12
        return cache
    }()
    private var mapKey: String { "\(place.latitude),\(place.longitude),\(scheme)" }
    var body: some View {
        Button {
            let item = MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil); item.name = place.name ?? "Standort"; item.openInMaps()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack { Rectangle().fill(.quaternary); if let image { Image(uiImage: image).resizable().scaledToFill() }; Image(systemName: "mappin.circle.fill").font(.system(size: 34)).foregroundStyle(.white, LovePalette.pink).shadow(radius: 4).offset(y: -8) }.frame(width: 252, height: 142).clipped()
                VStack(alignment: .leading, spacing: 2) { Text(place.name?.isEmpty == false ? place.name! : "Standort").font(.subheadline.weight(.semibold)).lineLimit(1); if let address = place.address, !address.isEmpty { Text(address).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) } }.padding(.horizontal, 13).padding(.vertical, 9)
            }.frame(width: 252, alignment: .leading).background { BubbleShape(mine: mine, tail: tail).fill(Color.chatTheirs) }.clipShape(BubbleShape(mine: mine, tail: tail))
        }.buttonStyle(.plain).accessibilityLabel("Standort: \(place.name ?? ""). In Karten öffnen")
            .task(id: mapKey) {
                let key = mapKey as NSString
                if let saved = Self.maps.object(forKey: key) { image = saved; return }
                // A card passed during a fast swipe may already be gone by the next frame.
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
                let options = MKMapSnapshotter.Options(); options.size = CGSize(width: 252, height: 142)
                options.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude), latitudinalMeters: 700, longitudinalMeters: 700)
                options.traitCollection = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
                guard let map = try? await MKMapSnapshotter(options: options).start().image else { return }
                Self.maps.setObject(map, forKey: key)
                if !Task.isCancelled { image = map }
            }
    }
}

/// Card and words share one width: the card grows with a long text instead of ending somewhere in the middle of the bubble.
private struct ChatLinkStack: Layout {
    private func widths(_ proposal: ProposedViewSize, _ views: Subviews) -> CGFloat? {
        guard views.count > 1 else { return proposal.width }
        let room = proposal.width ?? .infinity
        return min(room, max(ChatLinkCard.width, views[1].sizeThatFits(.init(width: room, height: nil)).width))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = widths(proposal, subviews), sizes = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)) }
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).reduce(0, +))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for view in subviews { let size = ProposedViewSize(width: bounds.width, height: nil); view.place(at: CGPoint(x: bounds.minX, y: y), proposal: size); y += view.sizeThatFits(size).height }
    }
}

private struct ChatLinkCard: View {
    static let width: CGFloat = 252
    let url: URL
    let mine: Bool
    let ink: Color
    /// Nothing but the link: the card is the whole bubble and has its round corners below as well.
    let alone: Bool
    private let video: LinkVideo?
    @State private var card: ChatLinks.Card?
    @Environment(\.openURL) private var openURL
    init(url: URL, mine: Bool, ink: Color, alone: Bool) {
        self.url = url; self.mine = mine; self.ink = ink; self.alone = alone; video = LinkVideo.find(url)
        // Known already: right from the start in its final size, also in the lifted copy.
        _card = State(initialValue: ChatLinks.shared.peek(url))
    }
    /// Always the whole picture. Where its shape does not fit, it lies on a soft, blurred copy of itself and nothing is cut off.
    private func whole(_ image: UIImage, _ ratio: CGFloat, fill: Bool = false) -> some View {
        let own = image.size.width / max(1, image.size.height), same = fill || abs(own / ratio - 1) < 0.02
        return Color.clear.aspectRatio(ratio, contentMode: .fit)
            .overlay { Image(uiImage: image).resizable().scaledToFill().blur(radius: same ? 0 : 18, opaque: true).overlay { if !same { Color.black.opacity(0.18) } } }.clipped()
            .overlay { if !same { Image(uiImage: image).resizable().scaledToFit() } }
    }
    private var under: String { [video?.service, card?.author == video?.service ? nil : card?.author].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? card?.host ?? url.host() ?? "" }
    /// Its size is known from the address alone, so nothing moves when the picture arrives.
    private func stage(_ video: LinkVideo) -> some View {
        let ratio = video.shape == .tall ? 3.0 / 4 : video.shape == .sound ? 9.0 / 7 : 16.0 / 9
        return ZStack {
            LinearGradient(colors: [LovePalette.violet.opacity(0.85), LovePalette.pink.opacity(0.85)], startPoint: .topLeading, endPoint: .bottomTrailing)
            // Wide films come with black bars above and below, exactly these fall away.
            if let image = card?.image { whole(image, ratio, fill: video.shape != .tall && video.shape != .sound).transition(.opacity) }
            Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).offset(x: 2).frame(width: 60, height: 60).background(.ultraThinMaterial, in: Circle()).environment(\.colorScheme, .dark).shadow(color: .black.opacity(0.2), radius: 8)
        }.aspectRatio(ratio, contentMode: .fit).clipped()
            .overlay(alignment: .topLeading) { Label(video.service, systemImage: video.symbol).font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule()).padding(10) }
    }
    /// Small signs of a page stay small. Stretched over the whole width they were blurred and cut off.
    private var wide: UIImage? { card?.image.flatMap { $0.size.width * $0.scale >= 300 && $0.size.width > $0.size.height * 0.6 ? $0 : nil } }
    @ViewBuilder private var sign: some View {
        if wide == nil {
            if let icon = card?.image { Image(uiImage: icon).resizable().scaledToFit().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)) }
            else { Image(systemName: "safari.fill").font(.title2).opacity(0.7) }
        }
    }
    // A button, not a Link: iOS lifts a Link by itself when it is held, and the message then showed twice.
    var body: some View {
        Button { openURL(url) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let video, video.shape != .page { stage(video) }
                else if let image = wide { whole(image, max(0.8, image.size.width / max(1, image.size.height))) }
                HStack(spacing: 10) {
                    if video == nil || video?.shape == .page { sign }
                    VStack(alignment: .leading, spacing: 2) { Text(card?.title ?? url.host() ?? url.absoluteString).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true); Text(under).font(.caption).opacity(0.7).lineLimit(1) }
                    Spacer(minLength: 0)
                }.foregroundStyle(ink).padding(.horizontal, 13).padding(.vertical, 10).background(ink.opacity(0.10))
            }.frame(minWidth: Self.width, maxWidth: alone ? 285 : .infinity).clipShape(UnevenRoundedRectangle(topLeadingRadius: 18.5, bottomLeadingRadius: alone ? 18.5 : 0, bottomTrailingRadius: alone ? 18.5 : 0, topTrailingRadius: 18.5, style: .continuous))
                // A white picture on a white page would have no edge otherwise.
                .overlay { UnevenRoundedRectangle(topLeadingRadius: 18.5, bottomLeadingRadius: alone ? 18.5 : 0, bottomTrailingRadius: alone ? 18.5 : 0, topTrailingRadius: 18.5, style: .continuous).strokeBorder(Color.primary.opacity(0.09), lineWidth: 1) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(.isLink).task(id: url) { card = ChatLinks.shared.peek(url); if card == nil { let loaded = await ChatLinks.shared.card(url); guard !Task.isCancelled else { return }; withAnimation(.easeOut(duration: 0.2)) { card = loaded } } }
    }
}

// MARK: Voice

struct ChatVoiceBubble: View {
    let item: ChatAttachment
    let message: ChatMessage
    let mine: Bool
    let ink: Color
    /// The first recording of a message carries the sign for its words.
    var row = false
    @Environment(AppState.self) private var app
    /// Only under the own ones: a full ear for everything, half a circle for a part.
    @ViewBuilder private var heard: some View {
        if mine, let state = message.heard?[item.assetID] {
            HStack(spacing: 3) {
                if state.whole { Image(systemName: "ear.fill").font(.system(size: 9)) }
                else { Circle().trim(from: 0, to: state.share).stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90)).background { Circle().stroke(lineWidth: 2).opacity(0.3) }.frame(width: 9, height: 9) }
                Text(state.whole ? "Angehört" : "\(Int((state.share * 100).rounded())) % gehört")
            }.transition(.opacity).accessibilityElement(children: .ignore).accessibilityLabel(state.words).accessibilityIdentifier("voice-heard")
        }
    }
    var body: some View {
        let audio = ChatAudio.shared, active = audio.loaded == item.assetID && !item.assetID.isEmpty, share = active ? audio.position : 0, wave = item.waveform?.isEmpty == false ? item.waveform! : (0..<34).map { 0.25 + 0.3 * abs(sin(Double($0) * 0.9)) }
        HStack(spacing: 10) {
            Button { Task { await audio.toggle(item, of: message, api: app.api) } } label: {
                ZStack { Circle().fill(ink.opacity(0.17)); if audio.loading == item.assetID, !item.assetID.isEmpty { ProgressView().tint(ink) } else { Image(systemName: audio.playing == item.assetID && active ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) } }.frame(width: 36, height: 36)
            }.disabled(item.assetID.isEmpty).accessibilityLabel(audio.playing == item.assetID && active ? "Pause" : "Sprachnachricht abspielen")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 2) { ForEach(0..<34, id: \.self) { index in Capsule().fill(ink.opacity(Double(index) / 34 < share ? 1 : 0.38)).frame(width: 2.6, height: 4 + 22 * min(1, wave[index * wave.count / 34])) } }.frame(height: 27)
                    .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onEnded { if active { audio.seek(min(1, max(0, $0.location.x / 156))) } })
                HStack { if let seconds = item.duration { Text(Duration.seconds(active ? max(0, seconds * (1 - share)) : seconds).formatted(.time(pattern: .minuteSecond))) }; Spacer(minLength: 0); heard }.font(.caption2.monospacedDigit()).opacity(0.8)
            }.frame(width: 156)
            if row { ChatTranscriptButton(message: message, ink: ink) }
            if active { Button { audio.speed = audio.speed == 1 ? 1.5 : audio.speed == 1.5 ? 2 : 1; Haptics.selection() } label: { Text(audio.speed == 1 ? "1×" : audio.speed == 1.5 ? "1,5×" : "2×").font(.caption.weight(.bold)).frame(width: 34, height: 26).background(ink.opacity(0.17), in: Capsule()) }.accessibilityLabel("Tempo") }
        }.foregroundStyle(ink).buttonStyle(.plain)
    }
}


/// Three dots that breathe, or a small wave while a voice is being recorded.
struct TypingBubble: View {
    let kind: String
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.resting) private var resting
    private var symbol: String? { switch kind { case "audio": "mic.fill"; case "dictate": "text.bubble.fill"; case "send_photo": "photo.fill"; case "send_video": "video.fill"; case "send_pdf", "send_file": "doc.fill"; case "send_audio": "waveform"; default: nil } }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm || resting)) { line in
            let t = line.date.timeIntervalSinceReferenceDate
            HStack(spacing: kind == "audio" ? 3 : 5) {
                if kind == "audio" { Image(systemName: "mic.fill").font(.footnote).foregroundStyle(LovePalette.pink); ForEach(0..<7, id: \.self) { i in Capsule().fill(.secondary).frame(width: 3, height: 6 + 13 * abs(sin(t * 4 + Double(i) * 0.8))) } }
                else { if let symbol { Image(systemName: symbol).font(.footnote).foregroundStyle(LovePalette.pink) }; ForEach(0..<3, id: \.self) { i in let wave = calm ? 0.5 : max(0, sin(t * 5.2 - Double(i) * 0.75)); Circle().fill(.secondary).frame(width: 8.5, height: 8.5).opacity(0.38 + 0.62 * wave).scaleEffect(0.86 + 0.2 * wave) } }
            }.frame(height: 21).padding(.horizontal, 14).padding(.vertical, 8).background { BubbleShape(mine: false).fill(Color.chatTheirs) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .ignore).accessibilityLabel(PartnerSeenLine.words(typing: kind, activity: nil, now: .now))
    }
}

/// Below a message that came from the wrist. Nothing stands below the ones from an iPhone.
/// "Zugestellt", and very small beside it where: iPhone, watch or both.
private struct ChatDelivery: View {
    let status: String
    let symbols: [String]
    var body: some View {
        HStack(spacing: 4) {
            Text(status).contentTransition(.opacity)
            if !symbols.isEmpty { HStack(spacing: 2) { ForEach(symbols, id: \.self) { Image(systemName: $0).transition(.scale(scale: 0.4).combined(with: .opacity)) } }.font(.system(size: 9.5, weight: .semibold)).opacity(0.8) }
        }
        .font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 6).animation(.smooth(duration: 0.3), value: symbols)
        .accessibilityElement(children: .ignore).accessibilityLabel(status + (symbols.isEmpty ? "" : ", auf " + symbols.map { $0 == "iphone" ? "iPhone" : "Apple Watch" }.joined(separator: " und "))).accessibilityIdentifier("chat-status")
    }
}
private struct ChatFromWatch: View {
    let watch: Bool
    let quick: Bool
    var siri = false
    private var symbol: String { siri ? "waveform" : watch ? "applewatch" : "arrowshape.turn.up.left.fill" }
    private var words: String { siri ? (watch ? "Per Siri auf der Apple Watch gesendet" : "Per Siri gesendet") : !watch ? "Schnellantwort" : quick ? "Schnellantwort per Apple Watch" : "Per Apple Watch gesendet" }
    var body: some View {
        HStack(spacing: 3) { Image(systemName: symbol).font(.system(size: watch ? 10 : 9, weight: .semibold)); Text(words) }
            .font(.caption2.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 6).accessibilityElement(children: .combine).accessibilityIdentifier("chat-from-watch")
    }
}
