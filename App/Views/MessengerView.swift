import SwiftUI

/// The conversation of the two.
struct MessengerView: View {
    var initialMessageID: String? = nil
    /// Shown inside another screen with its own title and tabs.
    @Environment(AppState.self) private var app
    @Environment(\.isPresented) private var presented
    @Environment(\.scenePhase) private var phase
    /// Only the input field: how far another keyboard is taller or lower.
    @State private var hop: CGFloat = 0
    @State private var store = ChatStore.shared
    @State private var model = ChatDraftModel()
    // Only the composer observes each keystroke. Send, edit and drop read the current draft on demand.
    private var text: String {
        get { UserDefaults.standard.string(forKey: ChatComposer.draftKey) ?? "" }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: ChatComposer.draftKey) }
    }
    @AppStorage("rjlove.keyboard-dismiss-after-send") private var closeKeyboardAfterSend = false
    @State private var focused = false
    @State private var position = ScrollPosition(idType: String.self)
    @State private var atBottom = true
    @State private var anchorEnd = true
    private struct Viewport: Equatable {
        let content: CGFloat
        let room: CGFloat
        let top: CGFloat
        let gap: Double
        let edge: Edge
        init(_ value: ScrollGeometry) {
            content = value.contentSize.height
            top = value.contentInsets.top
            room = value.containerSize.height - value.contentInsets.bottom
            let bottom = value.visibleRect.maxY
            gap = content > room - top ? bottom - value.contentInsets.bottom - content : 0
            edge = value.visibleRect.minY < 4000 ? .top : bottom > content - 1200 ? .bottom : .none
        }
    }
    @State private var settled = false
    @State private var edge = Edge.none
    private enum Edge { case none, top, bottom }
    @State private var highlighted: String?
    /// The rows on the screen right now, and the last place where there were any.
    @State private var seen = SeenRows()
    @State private var listVersion = 0
    private var tail: String { (store.rows.last?.id ?? "") + (store.typing ?? "") }
    @MainActor private final class SeenRows {
        #if DEBUG
        var metered = false
        #endif
        var ids: [String] = [], last: String?, tail = ""
        var keyboard: CGFloat = 0, still = true, heights: [String: CGFloat] = [:]
        var filling = false, fetching = false, mending = false, fresh = 0.0
        var motion = ChatScroll()
        let glide = ChatGlide()
        var settling: Task<Void, Never>?, rescue: Task<Void, Never>?, jump: Task<Void, Never>?
        var correction = ChatScroll.Correction.none
        weak var scroll: UIScrollView?
        var watching: NSKeyValueObservation?
        func cancelCorrection() {
            settling?.cancel(); settling = nil; correction = .none
        }
        func interrupt() {
            cancelCorrection()
            jump?.cancel(); jump = nil; glide.stop()
            rescue?.cancel(); rescue = nil
            fresh = 0
        }
    }
    @State private var held: Held?
    private struct Held: Identifiable { let row: ChatRow; let frame: CGRect; var id: String { row.id } }
    @State private var actions = ChatActions()
    @State private var viewing: ChatViewerItem?
    @State private var document: ChatDocument?
    @State private var chosen: ChatEvent?
    @State private var info: ChatMessage?
    @State private var selecting: ChatMessage?
    @State private var forwarding: ChatMessage?
    @State private var sorting: ChatMessage?
    @State private var failed: ChatRow?
    @State private var toast: String?
    /// Only the pinned messages instead of the whole conversation.
    @State private var onlyPinned = false
    private var partner: String { app.partner?.displayName ?? "Schatzi" }

    var body: some View { living.modifier(ChatSheets(model: model, viewing: $viewing, document: $document, info: $info, selecting: $selecting, forwarding: $forwarding, partner: partner, pictures: { pictures }, done: say)).sheet(item: $sorting) { ChatTopicSheet(message: $0, done: say) }.modifier(RestWhenCovered()).modifier(SongStageHost()).modifier(GuardHost()) }
    private var layers: some View {
        conversation.opacity(onlyPinned ? 0 : 1).allowsHitTesting(!onlyPinned).accessibilityHidden(onlyPinned)
            .overlay { if onlyPinned { ChatPinnedList(store: store, partner: partner, actions: actions) { id in showPinned(false); go(id) }.transition(.opacity.combined(with: .offset(y: 26))) } }
            .background { ChatBackdrop(theme: store.theme).ignoresSafeArea() }
            .overlay { if model.menu { Color.black.opacity(0.08).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { withAnimation(.spring(duration: 0.28)) { model.menu = false } }.transition(.opacity).accessibilityHidden(true) } }
            .overlay { if model.hovering { ChatDropHint(tint: store.theme.tint).transition(.opacity.combined(with: .scale(scale: 0.97))) } }
            .overlay(alignment: .bottomLeading) { if model.menu { ChatPlusMenu(model: model, theme: store.theme).padding(.horizontal, 12).padding(.bottom, 4).transition(.scale(scale: 0.4, anchor: .bottomLeading).combined(with: .opacity)) } }
            .safeAreaBar(edge: .bottom, spacing: 0) { VStack(alignment: .trailing, spacing: 0) { PlanChip(theme: store.theme) { focused = false; app.open(.plans) }.padding(.trailing, 14); ChatComposer(model: model, focused: $focused, theme: store.theme, partner: partner, send: send) }.offset(y: min(0, hop)) }  // never behind a taller keyboard, not even for a moment
            .safeAreaBar(edge: .top, spacing: 0) { VStack(spacing: 6) { ChatHeader(theme: store.theme, typing: store.typing, online: store.online || store.legacy) { focused = false; app.open(.partner) }.frame(maxWidth: .infinity).overlay(alignment: .topLeading) { ChatStatusButton { focused = false; app.open(.status) }.padding(.leading, 20).offset(y: 56) }.overlay(alignment: .topTrailing) { ChatStatsButton { focused = false }.padding(.trailing, 20).offset(y: 56) }; ChatMusicBar { go($0) }; CompanionBar(); ChatOfflineLine(online: store.online || store.legacy); ChatCalmLine { model.urgent = true; Task { try? await Task.sleep(for: .milliseconds(450)); focused = true } }; AvatarSuggestionCard(compact: true); pinnedBar; legacyNote }.padding(.top, -50).padding(.bottom, 4).frame(maxWidth: .infinity).background { Rectangle().fill(.thinMaterial).overlay(Color.chatPage.opacity(store.theme.backdrop == "none" ? 0.6 : 0.15)).mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.96), location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }.padding(.bottom, -14).ignoresSafeArea(edges: .top).allowsHitTesting(false) } }
            .overlay { if let show = store.effect { ChatScreenEffect(effect: show.effect, custom: show.custom, text: show.text, quiet: show.quiet, tint: store.theme.tint, message: show.message) { if store.effect?.key == show.key { store.effect = nil } }.id(show.key) } }
            .overlay { if let burst = store.burst { ChatSuperEffect(emoji: burst.emoji, caption: burst.caption) { store.burstEnded() }.id(burst.key) } }
            .overlay(alignment: .center) { if let toast { Label(toast, systemImage: "checkmark").font(.subheadline.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: Capsule()).transition(.scale(scale: 0.8).combined(with: .opacity)) } }
    }
    private var asking: some View {
        layers
            #if DEBUG
            .overlay { if ProcessInfo.processInfo.arguments.contains("--drag-source") { ChatDropSource() } }
            #endif
            .animation(.spring(duration: 0.3), value: model.hovering)
            .onDrop(of: ChatDrop.types, isTargeted: Binding(get: { model.hovering }, set: { model.hovering = $0 })) { providers in
                model.take(providers) { words in text += (text.isEmpty || text.hasSuffix(" ") || text.hasSuffix("\n") ? "" : " ") + words }; return true
            }
            .navigationBarTitleDisplayMode(.inline).toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button { focused = false; app.open(.profile) } label: { Image(systemName: "person.crop.circle") }.accessibilityLabel("Mein Profil und Einstellungen").accessibilityIdentifier("chat-profile")
                    Button("Suchen", systemImage: "magnifyingglass") { focused = false; app.showingSearch = true }.accessibilityIdentifier("chat-search")
                }
                // The picture of the other one lies beneath the navigation bar, which takes every touch there. So the touch belongs to the bar itself.
                ToolbarItem(placement: .principal) { Button { focused = false; app.open(.partner) } label: { Color.clear.frame(width: 96, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Profil öffnen") }
                ToolbarItem(placement: .topBarTrailing) { Button("Anrufen", systemImage: "phone") { focused = false; CallCenter.shared.call() }.accessibilityLabel("\(partner) anrufen").accessibilityIdentifier("chat-call") }
            }
            .confirmationDialog(chosen?.title(mine: chosen?.ownerID == store.me, partner: partner) ?? "", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }), titleVisibility: .visible, presenting: chosen) { event in
                Button("Antworten") { actions.answer(event) }
                Button("Öffnen") { actions.original(event) }
                Button("„\(event.group.title)“ im Chat ausblenden") { withAnimation { store.show(event.group, false) }; say("Ausgeblendet") }
            }
            // Something was asked for from outside: whatever lies above the conversation makes room.
            .onChange(of: store.pinned.isEmpty) { _, none in if none, onlyPinned { showPinned(false) } }
            .onChange(of: app.stackVersion) { _, _ in viewing = nil; document = nil; info = nil; selecting = nil; forwarding = nil; sorting = nil; model.sheet = nil; model.menu = false; chosen = nil }
            .fullScreenCover(item: $held) { held in ChatFocusView(row: held.row, frame: held.frame, mine: held.row.message?.ownerID == store.me, theme: store.theme, partner: partner, act: { perform($0, held.row.message!) }, react: { store.react(held.row.message!, $0, big: $1) }, close: { quietly { self.held = nil } }).presentationBackground(.clear) }
            .confirmationDialog("Nachricht nicht gesendet", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } }), titleVisibility: .visible, presenting: failed) { row in Button("Erneut senden") { ChatSender.shared.retry(row.id) }; Button("Nicht senden und löschen", role: .destructive) { ChatSender.shared.discard(row.id) } } message: { Text($0.outgoing?.failure ?? "Die Nachricht wartet auf eine Verbindung und wird dann von selbst gesendet.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { store.error != nil || model.note != nil }, set: { if !$0 { store.error = nil; model.note = nil } })) { Button("OK", role: .cancel) {} } message: { Text(store.error ?? model.note ?? "") }
    }
    private var living: some View {
        asking
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { glide($0) }
            .onAppear { wire(); store.appear(app); store.greet() }
            .task(id: app.path.isEmpty) { if app.path.isEmpty { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { guardRows() } } }
            .onDisappear { seen.interrupt(); seen.motion.interaction(false); store.disappear() }  // what plays goes on, also on other pages and with a locked iPhone
            .task(id: highlighted) {
                guard let id = highlighted else { return }
                try? await Task.sleep(for: .seconds(1.4))
                if !Task.isCancelled, highlighted == id { withAnimation(.easeOut(duration: 0.6)) { highlighted = nil } }
            }
            .task(id: app.chatJump) { if initialMessageID == nil, let id = app.chatJump { app.chatJump = nil; Task { await store.refresh(); try? await Task.sleep(for: .milliseconds(250)); go(id) } } }
            .task { if let id = initialMessageID { try? await Task.sleep(for: .milliseconds(250)); go(id) } }
            #if DEBUG
            .task { await preview() }
            #endif
            // Nobody looks right now: what was scrolled up is put away, so coming back is light again.
            .onChange(of: phase == .background || !app.path.isEmpty) { _, away in if away, atBottom, seen.motion.follows { store.trim(); seen.heights.removeAll(keepingCapacity: false) } }
            // Opened from the Home Screen: what is on the screen now needs no notification any more.
            .task(id: phase == .active && app.path.isEmpty) {
                guard phase == .active, app.path.isEmpty else { return }
                NoticeCenter.shared.opened(app)
                await store.readThrough()
                try? await Task.sleep(for: .seconds(1.5)); guard !Task.isCancelled else { return }; await store.refresh(); await store.readThrough()
                if !Task.isCancelled, store.isVisible, !store.hasNewer { await AppDelegate.clearRead(before: .now) }
            }
    }

    // MARK: List

    private var conversation: some View {
        ScrollView {
            LazyVStack(spacing: 2.5) {
                if !store.hasOlder, !store.rows.isEmpty { VStack(spacing: 7) { Image(systemName: "heart.fill").font(.title3).foregroundStyle(store.theme.tint); Text("Hier hat euer Gespräch angefangen.").font(.footnote).foregroundStyle(.secondary) }.padding(.vertical, 26) }
                ForEach(store.rows) { row in
                    let mine = (row.message?.ownerID ?? row.event?.ownerID) == store.me, quoted = row.message.flatMap(store.answered)
                    ChatRowView(row: row, mine: mine, theme: store.theme, quoted: quoted, quotedMine: quoted?.ownerID == store.me, partner: partner, highlighted: highlighted == row.id, actions: actions).equatable().padding(.horizontal, 16)
                        // A row moves as one piece. Without this, words and bubble each find their own way to the new place.
                        .geometryGroup()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seen.heights[row.id] = $0 }
                        .transition(.asymmetric(insertion: mine && row.message != nil ? AnyTransition(SendFlight()) : .scale(scale: 0.86, anchor: mine ? .bottomTrailing : .bottomLeading).combined(with: .opacity), removal: .identity))
                }
                if store.hasNewer { ProgressView().frame(height: 44) }
                if let typing = store.typing { TypingBubble(kind: typing).padding(.top, 7).padding(.horizontal, 16).transition(.asymmetric(insertion: .scale(scale: 0.7, anchor: .bottomLeading).combined(with: .opacity), removal: .opacity.animation(.easeOut(duration: 0.1)))).id("typing") }
            }
            .scrollTargetLayout().padding(.top, store.hasOlder ? Self.wheel : 8).padding(.bottom, 6)
            // Not a row of its own, so the first thing in the list is always something that stays.
            .overlay(alignment: .top) { if store.hasOlder { ProgressView().frame(height: 44).padding(.top, 8) } }
            .background { NoJumpToTop { watch($0) } }
            .modifier(ChatRevealShift())
            .animation(settled && seen.motion.follows && !seen.motion.touching ? .smooth(duration: 0.3) : nil, value: tail)
        }
        .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in seen.ids = ids; if let last = ids.last { seen.last = last }; guardRows() }
        .onScrollGeometryChange(for: Viewport.self) { Viewport($0) } action: { old, new in
            viewportChanged(old, new)
        }
        .onScrollPhaseChange { _, phase in
            seen.still = phase == .idle
            let active = phase == .interacting || phase == .tracking || phase == .decelerating
            if active && !seen.motion.touching { seen.interrupt() }
            seen.motion.interaction(active)
            if seen.still {
                if seen.jump == nil, anchorEnd != seen.motion.follows { anchorEnd = seen.motion.follows }
                settleEnd(); guardRows()
            }
        }
        .id(listVersion)
        .scrollPosition($position).defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .alignment).defaultScrollAnchor(anchorEnd && !store.hasNewer ? .bottom : nil, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively).scrollEdgeEffectStyle(.soft, for: .all)
        .task(id: "\(edge)\(settled)\(store.rows.first?.id ?? "")\(store.rows.last?.id ?? "")") { if settled { fillUp(); if store.hasNewer, edge == .bottom || store.rows.count < 60 { await store.loadNewer() } } }
        // Both: an unsent message of your own stays last while new ones arrive above it.
        .onChange(of: [store.rows.last?.id, store.messages.last?.id]) { _, _ in
            Task { await store.readThrough() }
            if atBottom && seen.motion.follows { store.seenNewest() }
        }
        .onChange(of: store.localSend) { _, _ in
            // Whoever sends wants to see it, wherever the list is and whatever it is doing. Already at the end it simply grows.
            if settled, store.hasNewer || seen.jump != nil || seen.motion.touching || !seen.motion.follows || !atBottom { toEnd() }
        }
        .overlay { if store.rows.isEmpty { if store.loading { ProgressView() } else { ContentUnavailableView { Label("Schreib den ersten Satz", systemImage: "heart.text.square.fill") } description: { Text("Alles hier bleibt zwischen euch beiden und auf eurem Server.") } } } }
        .overlay(alignment: .bottomTrailing) {
            ZStack { if !atBottom, !store.rows.isEmpty { newest.transition(.scale(scale: 0.5).combined(with: .opacity)) } }
                .animation(.spring(duration: 0.3), value: atBottom)
        }

        .task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            settled = true
            settleEnd()
            guardRows()
        }
    }
    /// One consistent measurement per frame, even when the keyboard and rows change together.
    private func viewportChanged(_ old: Viewport, _ new: Viewport) {
        #if DEBUG
        if PerfMeter.touching != seen.metered { seen.metered = PerfMeter.touching; if PerfMeter.touching { seen.interrupt() }; seen.motion.interaction(PerfMeter.touching) }
        #endif
        if old.content != new.content {
            let fresh = seen.tail != tail
            seen.tail = tail
            if settled, seen.motion.follows, !seen.motion.touching, fresh { seen.fresh = CACurrentMediaTime() }
        }
        if old.gap != new.gap {
            // Accessibility scrolling can move the viewport without a touch phase.
            if new.content == old.content, new.room == old.room, new.top == old.top,
               seen.jump == nil, !seen.motion.touching, new.gap < -3, new.gap < old.gap,
               seen.motion.follows, CACurrentMediaTime() - seen.fresh > 0.15 {
                seen.motion.select(end: false)
                anchorEnd = false
            }
            seen.motion.measure(new.gap)
            if new.gap >= -3, !anchorEnd, !seen.motion.touching, seen.jump == nil { anchorEnd = true }
            if !seen.motion.touching, seen.still { settleEnd() }
        }
        if old.room != new.room { guardRows() }
        if old.top != new.top { keepEnd(new.top - old.top) }
        let near = new.gap > -170
        if near != atBottom { atBottom = near; if near { store.seenNewest() } }
        if edge != new.edge { edge = new.edge; if new.edge == .top { fillUp() } }
    }

    /// Older messages, for as long as somebody is near the top. Not tied to the view's state: a fast swipe flips `edge` back and forth within one frame, and a task that starts right then would see the wrong side and never be asked again.
    /// They are fetched at once, but only put in while the list rests. SwiftUI keeps the place only then; during a swipe the list would stay where it is counted from the top, slide up page by page, and end at the very beginning.
    private func fillUp() {
        guard settled, edge == .top, store.hasOlder, !seen.filling else { return }
        seen.filling = true
        Task {
            defer { seen.filling = false }
            var before: CGFloat?
            while edge == .top, store.hasOlder, store.isVisible {
                if store.olderHere > 0, seen.still {
                    showOlder()
                    // The list needs a moment to take in what is new.
                    try? await Task.sleep(for: .milliseconds(120)); before = nil
                } else {
                    if store.olderHere < ChatStore.ahead, store.olderOnServer, !seen.fetching {
                        // Next to this, so that what is here already does not wait for the next page. Without an answer: again, but not at once.
                        seen.fetching = true
                        Task { if await !store.fetchOlder() { try? await Task.sleep(for: .milliseconds(1500)) }; seen.fetching = false }
                    }
                    try? await Task.sleep(for: .milliseconds(50))
                    // At the end of a swipe the list creeps for up to two seconds. Nobody should wait for that.
                    guard let scroll = seen.scroll, scroll.isDecelerating, !scroll.isTracking else { before = nil; continue }
                    let now = scroll.contentOffset.y
                    if let before, abs(now - before) < 5 { scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: max(now, -scroll.adjustedContentInset.top)), animated: false) }
                    before = now
                }
            }
        }
    }
    /// At the upper edge SwiftUI holds the edge itself, not what lies there: every page would carry the reader up to its own beginning. So the first message is tied to the place where it is now. Not the date above it, that line may vanish as soon as something older stands before it.
    private func showOlder() {
        guard let scroll = seen.scroll, let index = store.rows.firstIndex(where: { $0.message != nil || $0.event != nil }) else { store.showOlder(); return }
        let inset = scroll.adjustedContentInset, room = scroll.bounds.height - inset.top - inset.bottom
        var down = Self.wheel - scroll.contentOffset.y - inset.top
        for row in store.rows[..<index] { down += (seen.heights[row.id] ?? 30) + 2.5 }
        let id = store.rows[index].id, free = room - (seen.heights[id] ?? 40), edge = room > 200 && down > -20
        quietly { store.showOlder() }
        guard edge else { return }
        // Only what is laid out can be scrolled to. Both happen before the next picture is drawn.
        scroll.window?.layoutIfNeeded()
        // The same fraction of the message and of the room lie on each other.
        quietly { position.scrollTo(id: id, anchor: UnitPoint(x: 0.5, y: abs(free) < 40 ? 0 : max(0, min(room / 2, down)) / free)) }
        scroll.window?.layoutIfNeeded()
    }
    private static let wheel: CGFloat = 54
    private var newest: some View {
        Button { toEnd() } label: { Image(systemName: "chevron.down").font(.headline).frame(width: 42, height: 42).contentShape(Circle()) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
            .overlay(alignment: .top) { if store.arrivals > 0 { Text("\(store.arrivals)").font(.caption2.weight(.bold)).foregroundStyle(store.theme.ink).padding(.horizontal, 7).padding(.vertical, 2).background(store.theme.tint, in: Capsule()).offset(y: -9).accessibilityHidden(true) } }
            .padding(14).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel("Zu den neuesten Nachrichten").accessibilityIdentifier("chat-newest")
    }
    @ViewBuilder private var pinnedBar: some View {
        if onlyPinned {
            Button { showPinned(false) } label: {
                HStack(spacing: 9) { Image(systemName: "chevron.left").font(.footnote.weight(.bold)); Text("Zurück zum Chat").font(.footnote.weight(.semibold)); Spacer(minLength: 8); Image(systemName: "pin.fill").font(.caption).rotationEffect(.degrees(40)); Text(store.pinned.count == 1 ? "1 angeheftet" : "\(store.pinned.count) angeheftet").font(.footnote.weight(.medium)).monospacedDigit() }
                    .foregroundStyle(store.theme.ink).padding(.horizontal, 14).padding(.vertical, 10).contentShape(Capsule())
            }.buttonStyle(.plain).glassEffect(.regular.tint(store.theme.tint).interactive(), in: Capsule()).padding(.horizontal, 20).accessibilityIdentifier("chat-pinned-back")
        } else if let id = store.pinned.first, let message = store.message(id) {
            HStack(spacing: 10) {
                Button { showPinned(true) } label: { HStack(spacing: 9) { Image(systemName: "pin.fill").font(.caption).foregroundStyle(store.theme.tint).rotationEffect(.degrees(40)); Text(message.payload.effect == "ink" ? "Geheimtinte" : message.payload.summary).font(.footnote.weight(.medium)).lineLimit(1); Spacer(minLength: 0) }.contentShape(Rectangle()) }
                if store.pinned.count > 1 { Button { showPinned(true) } label: { Text("\(store.pinned.count)").font(.caption.weight(.bold)).monospacedDigit().frame(width: 26, height: 22).background(.quaternary, in: Capsule()) }.accessibilityLabel("Alle angehefteten Nachrichten") }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }.accessibilityElement(children: .combine).accessibilityHint("Zeigt nur angeheftete Nachrichten").accessibilityIdentifier("chat-pinned").buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 8).glassEffect(.regular, in: Capsule()).padding(.horizontal, 20)
        }
    }
    @ViewBuilder private var legacyNote: some View { if store.legacy { Label("Für Fotos, Reaktionen und Effekte braucht euer Server noch das Update auf 13.0.0.", systemImage: "server.rack").font(.caption.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 9).glassEffect(.regular.tint(.orange.opacity(0.25)), in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal, 20) } }

    // MARK: Behaviour

    #if DEBUG
    /// Opens a screen for pictures, without a finger.
    private func preview() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let show = arguments.first(where: { $0.hasPrefix("--chat-show=") })?.dropFirst(12) else { return }
        try? await Task.sleep(for: .seconds(1.6))
        switch show {
        case "hold": if let row = store.rows.last(where: { $0.id == "c17" }) { actions.hold(row, CGRect(x: 148, y: 700, width: 238, height: 38)) }
        case "send", "send-time": text = "Ich freu mich auf dich"; NotificationCenter.default.post(name: .init("rj-preview-paint"), object: nil)
        case "hush": text = "Schläfst du schon?"; model.gate(app.partner?.presence) {}
        case "hush-field": text = ""; focused = true
        case "surprise": model.surprise = .init(words: "Ich denk an dich, mein Schatz, ich liebe dich")
        case "keyboard": for _ in 0..<2 { focused = true; try? await Task.sleep(for: .seconds(1.5)); focused = false; try? await Task.sleep(for: .seconds(1.3)) }
        case "gap", "switch":
            text = ""; var lines: [String] = []
            func note(_ name: String) { lines.append(name + String(format: ": luecke %.1f, unten %@", seen.motion.gap, atBottom ? "ja" : "nein")) }
            func field(_ view: UIView) -> ChatInput.Field? { (view as? ChatInput.Field) ?? view.subviews.lazy.compactMap(field).first }
            if show == "switch" {
                focused = true; try? await Task.sleep(for: .seconds(1.5)); note("Tastatur offen")
                let input = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first.flatMap(field)
                for step in 0..<4 { input?.emoji = step % 2 == 0; input?.reloadInputViews(); try? await Task.sleep(for: .seconds(1.2)); note(step % 2 == 0 ? "Emoji" : "Buchstaben") }
            } else {
                for step in 0..<9 {
                    focused = true; try? await Task.sleep(for: .seconds(0.9))
                    withAnimation(.spring(duration: 0.38, bounce: 0.22)) { model.menu = true }; focused = false; try? await Task.sleep(for: .milliseconds([80, 200, 500][step % 3]))
                    withAnimation(.spring(duration: 0.28)) { model.menu = false }
                    if step > 5 {
                        // A window from the menu, and a picture above the field that disappears when sending.
                        if step == 6 { model.sheet = .stickers } else if step == 7 { model.sheet = .look }
                        if step < 8 { try? await Task.sleep(for: .seconds(0.9)); model.sheet = nil }
                        else if let data = UIImage(systemName: "heart.fill")?.pngData(), let draft = ChatDrafts.picture(data, type: .png) { withAnimation { model.drafts = [draft] }; focused = true; try? await Task.sleep(for: .seconds(0.6)); withAnimation(.spring(duration: 0.3)) { model.clear() }; focused = false }
                    }
                    var payload = ChatPayload(); payload.text = "Vom Plus \(step)"; store.send(payload)
                    if step > 2 { focused = true; try? await Task.sleep(for: .milliseconds(150)); text = "Hallo"; send(nil); focused = false }
                    try? await Task.sleep(for: .seconds(1.3)); note("Senden \(step)")
                }
            }
            try? lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "gap.txt"), atomically: true, encoding: .utf8)
        case "flow":
            guard arguments.contains("--preview"), !arguments.contains("--ui-test-server") else { return }
            text = ""; focused = true
            try? await Task.sleep(for: .seconds(1))
            var gaps: [Int] = [], empty = 0, drafts = 0
            func field(_ view: UIView) -> ChatInput.Field? { (view as? ChatInput.Field) ?? view.subviews.lazy.compactMap(field).first }
            let input = seen.scroll?.window.flatMap(field)
            let sample = "Eine längere Antwort mit Emoji 💗 "
            for n in 1...8 {
                let draft = String(repeating: sample, count: n)
                text = draft; store.disturb(0)
                try? await Task.sleep(for: .milliseconds(90))
                store.disturb(n * 10 + 1)
                try? await Task.sleep(for: .milliseconds(100))
                store.disturb(3)
                if text != draft || input?.text != draft { drafts += 1 }
                if n.isMultiple(of: 2) { send(nil) }
                try? await Task.sleep(for: .milliseconds(800))
                if seen.ids.isEmpty { empty += 1 }
                gaps.append(Int(seen.motion.gap.rounded()))
            }
            focused = false; text = ""
            try? await Task.sleep(for: .seconds(1))
            go("c8")
            try? await Task.sleep(for: .seconds(2.5))
            let before = seen.ids.contains("c8"), y = seen.scroll?.contentOffset.y ?? 0
            store.disturb(11)
            try? await Task.sleep(for: .seconds(1))
            let after = seen.ids.contains("c8"), drift = (seen.scroll?.contentOffset.y ?? 0) - y
            toEnd()
            try? await Task.sleep(for: .seconds(1.5))
            let report = "gaps=\(gaps) empty=\(empty) draftErrors=\(drafts) anchor=\(before)/\(after) offsetDelta=\(drift) end=\(Int(seen.motion.gap.rounded())) rebuilt=\(listVersion)"
            try? report.write(to: URL.documentsDirectory.appending(path: "flow.txt"), atomically: true, encoding: .utf8)
        case "sendfar":
            // Sends from every place somebody can be in, and measures in each picture how far the end is away.
            guard arguments.contains("--preview"), !arguments.contains("--ui-test-server") else { return }
            var lines: [String] = []
            for _ in 0..<4 { store.disturb(2) }
            toEnd(); try? await Task.sleep(for: .seconds(1.5))
            let long = "Eine längere Nachricht, die über mehrere Zeilen geht, damit das Feld beim Senden kleiner wird. Noch ein Satz dazu, und noch einer."
            for (name, keyboard, words, prepare) in [
                ("unten", false, "Kurz", {}), ("Tastatur", true, "Kurz", {}), ("mehrzeilig", true, long, {}),
                ("schnell", true, "Eins", {}),
                ("weiter oben", false, "Von oben", { self.scrollBack(18) }), ("weiter oben, Tastatur", true, "Von oben", { self.scrollBack(14) }),
                ("ganz weit oben", false, "Von weit", { self.scrollBack(150) }), ("beim Ausrollen", false, "Im Rollen", { self.scrollBack(16); self.seen.motion.interaction(true); self.seen.motion.measure(-700) }),
                ("in der Suche", false, "Nach der Suche", { self.scrollBack(60); store.pretendFar() })
            ] as [(String, Bool, String, () -> Void)] {
                if let only = arguments.first(where: { $0.hasPrefix("--only=") })?.dropFirst(7), !only.split(separator: ",").contains(where: { name == $0 }) { continue }
                focused = keyboard; try? await Task.sleep(for: .seconds(1)); prepare(); try? await Task.sleep(for: .seconds(0.8)); text = words; try? await Task.sleep(for: .milliseconds(300))
                let film = ScrollFilm(seen.scroll); send(nil)
                if name == "schnell" { for word in ["Zwei", "Drei", "Vier"] { try? await Task.sleep(for: .milliseconds(140)); text = word; send(nil) } }
                let sent = name == "schnell" ? "Vier" : words
                try? await Task.sleep(for: .seconds(1.6))
                let row = store.rows.last, there = row?.message?.payload.text == sent && row.map { seen.ids.contains($0.id) } == true
                lines.append("\(name): \(there ? "unten" : "FEHLT"), Abstand \(Int(seen.motion.gap.rounded())), \(film.stop())"); seen.motion.interaction(false)
                if store.hasNewer { store.pretendFar(false) }
                toEnd(); try? await Task.sleep(for: .seconds(0.8))
            }
            focused = false
            try? lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "sendfar.txt"), atomically: true, encoding: .utf8)
        case "notice": NoticeCenter.shared.preview(theirs: true, app)
        case "notice-chip": NoticeCenter.shared.preview(theirs: false, app)
        case "stress":
            var empty = 0, longest = 0, run = 0, checks = 0
            let watch = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(25)); checks += 1; if seen.ids.isEmpty { empty += 1; run += 1; longest = max(longest, run) } else { run = 0 } } }
            var random = SystemRandomNumberGenerator()
            for step in 0..<220 {
                switch Int.random(in: 0..<7, using: &random) {
                case 0, 1: focused.toggle()
                case 2: text = String(repeating: "Mein Handy ist gleich leer und bis dahin ", count: Int.random(in: 0..<7, using: &random))
                case 3: if let row = store.rows.randomElement() { position.scrollTo(id: row.id, anchor: .center) }
                case 4: withAnimation(.spring(duration: 0.4)) { position.scrollTo(edge: .bottom) }
                default: store.disturb(step)
                }
                try? await Task.sleep(for: .milliseconds(Int.random(in: 20..<330, using: &random)))
            }
            watch.cancel(); let report = "STRESS checks=\(checks) empty=\(empty) longest=\(longest * 25)ms rebuilt=\(listVersion) rows=\(store.rows.count)"
            print(report); fflush(stdout)
            try? report.write(to: URL.documentsDirectory.appending(path: "stress.txt"), atomically: true, encoding: .utf8)
        case "incoming":
            text = ""; focused = true; try? await Task.sleep(for: .seconds(1.2))
            store.disturb(0); try? await Task.sleep(for: .seconds(1)); store.disturb(1); try? await Task.sleep(for: .seconds(0.8)); store.disturb(3); try? await Task.sleep(for: .seconds(0.8))
            store.disturb(0); try? await Task.sleep(for: .seconds(0.8)); store.disturb(11)
        case "write":
            focused = true; try? await Task.sleep(for: .seconds(1.2))
            for word in "Das hier ist eine etwas längere Nachricht, die über mehrere Zeilen geht, damit man sieht, wie alles mitwächst.".split(separator: " ") { text += word + " "; try? await Task.sleep(for: .milliseconds(90)) }
            try? await Task.sleep(for: .milliseconds(500)); send(nil); try? await Task.sleep(for: .seconds(1.2)); text = "Und noch eine"; try? await Task.sleep(for: .milliseconds(400)); send(nil)
        case "top": position.scrollTo(id: "c2", anchor: .top)
        case "middle": position.scrollTo(id: "c8", anchor: .center)
        case "plus": model.menu = true
        case "topic": sorting = store.messages.last
        case "drafts": if let one = ChatMedia.shared.peek("p1")?.jpegData(compressionQuality: 0.9), let two = ChatMedia.shared.peek("g1")?.jpegData(compressionQuality: 0.9) { model.drafts = [ChatDrafts.picture(one, type: .jpeg), ChatDrafts.picture(two, type: .jpeg)].compactMap { $0 } }
        case "guard-drafts": if let one = ChatMedia.shared.peek("p1")?.jpegData(compressionQuality: 0.9) { model.drafts = [ChatDrafts.picture(one, type: .jpeg)].compactMap { $0 }; model.guarding = "once" }
        case "guard": var payload = ChatPayload(); payload.guarded = ChatGuarded(mode: "once", kind: "image"); GuardCenter.shared.open = ChatMessage(id: "guard", ownerID: "partner", date: .now, payload: payload)
        case "dictate": store.pretendTyping("dictate")
        case "words": for _ in 0..<4 { try? await Task.sleep(for: .seconds(1)); position.scrollTo(id: "c9", anchor: .center) }
        case "writing": model.dictating = true
        case "record": focused = true; try? await Task.sleep(for: .seconds(1.2)); NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "press")
        case "details": app.open(.partner)
        case "pinned": showPinned(true)
        case "paint": text = "Ich hab dich lieb"; NotificationCenter.default.post(name: .init("rj-preview-paint"), object: nil)
        case let value where value.hasPrefix("super"): store.previewBurst(String(value.dropFirst(5)))
        case "look": model.sheet = .look
        case "stickers": model.sheet = .stickers
        case "place": model.sheet = .place
        case "viewer": viewing = pictures.first
        case "info": info = store.message("c17")
        case "forward": forwarding = store.message("c17")
        case "search": app.showingSearch = true
        case "reply": actions.reply(store.message("c7")!); model.urgent = true; text = "Ja, unbedingt! Ich freu mich so"
        default: if let kind = ChatEffect(rawValue: String(show)) {
            // The newest message carries it, so its light can be seen as well.
            var payload = ChatPayload(); payload.text = store.rows.last { $0.message != nil }?.message?.payload.words.isEmpty == false ? "Hab dich lieb 💗" : "Hab dich lieb"; payload.effect = kind.rawValue; if kind == .custom { payload.customEffect = CustomEffect.sample }
            store.send(payload)
        }
        }
    }
    private func scrollBack(_ count: Int) { seen.interrupt(); seen.motion.select(end: false); anchorEnd = false; let id = store.rows[max(0, store.rows.count - count)].id; quietly { position.scrollTo(id: id, anchor: .center) } }
    /// What the eye sees of the list, picture by picture: the way to the end, and every movement in the wrong direction.
    private final class ScrollFilm: NSObject {
        private var link: CADisplayLink?, ways: [Double] = [], last = 0.0, slow = 0.0
        private weak var scroll: UIScrollView?
        init(_ scroll: UIScrollView?) { self.scroll = scroll; super.init()
            link = CADisplayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common) }
        @objc private func step(_ link: CADisplayLink) {
            if last > 0 { slow = max(slow, link.timestamp - last) }; last = link.timestamp
            guard let scroll else { return }
            ways.append(scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height - (scroll.layer.presentation()?.bounds.origin.y ?? scroll.contentOffset.y))
        }
        func stop() -> String {
            link?.invalidate()
            var back = 0.0; for (a, b) in zip(ways, ways.dropFirst()) where a - b < 0 && abs(b - a) < 2000 { back += b - a }
            let quiet = ways.lastIndex { abs($0 - (ways.last ?? 0)) > 1 } ?? 0
            return "Ende \(Int((ways.last ?? 0).rounded())), zurueck \(Int(back.rounded())), darueber \(Int(min(0, ways.min() ?? 0).rounded())), ruhig nach \(quiet) Bildern, laengstes Bild \(Int(slow * 1000)) ms"
        }
    }
    #endif

    private var pictures: [ChatViewerItem] { store.rows.compactMap { $0.outgoing == nil ? $0.message : nil }.flatMap { message in message.deleted ? [] : message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
    /// The lazy list can lose its place when keyboard, input field and new rows change at the same moment; then the page would stay empty.
    /// As soon as no row is visible it returns to where it was, and if that is not enough the list is built anew.
    private func guardRows() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--no-guard") { return }
        #endif
        // Under another page no row is visible either, and there is nothing to rescue.
        guard settled, !seen.motion.touching, seen.jump == nil, !onlyPinned, app.path.isEmpty, store.isVisible, phase == .active, seen.ids.isEmpty, !store.rows.isEmpty else { seen.rescue?.cancel(); seen.rescue = nil; return }
        guard seen.rescue == nil else { return }
        seen.rescue = Task {
            defer { if !Task.isCancelled { seen.rescue = nil } }
            for step in 0..<3 {
                try? await Task.sleep(for: .milliseconds(step == 0 ? 25 : 120))
                guard !Task.isCancelled, !seen.motion.touching, phase == .active, !onlyPinned, app.path.isEmpty, store.isVisible, seen.ids.isEmpty, !store.rows.isEmpty else { return }
                if step == 2 { position = ScrollPosition(idType: String.self); listVersion += 1; return }
                quietly { if seen.motion.follows || seen.last == nil || !store.rows.contains(where: { $0.id == seen.last }) { position.scrollTo(edge: .bottom) } else { position.scrollTo(id: seen.last!, anchor: .bottom) } }
            }
        }
    }
    /// Move close first when the lazy stack only has estimates for distant rows.
    private func toEnd() {
        seen.interrupt(); halt()
        // A message that was jumped to stays a wish of its own, and would pull the list back in the middle of the way.
        quietly { if store.hasNewer { _ = store.returnToEnd() }; position = ScrollPosition(idType: String.self) }
        seen.motion.select(end: true); anchorEnd = true
        seen.jump = Task {
            defer { if !Task.isCancelled { seen.jump = nil; anchorEnd = true; settleEnd(); guardRows() } }
            if store.hasNewer { await store.showNewest() }
            guard !Task.isCancelled, !store.hasNewer else { return }
            // What was just sent has to be in the list before its end is looked up.
            await Task.yield()
            guard let scroll = seen.scroll, scroll.window != nil else { rest(); return }
            scroll.window?.layoutIfNeeded()
            await withCheckedContinuation { next in seen.glide.start(scroll) { next.resume() } }
        }
    }
    /// Right at the end, without any movement. Not through `position`: SwiftUI would keep that as a standing wish and then count the space
    /// below the list twice whenever something is added, which leaves a hole under the last message.
    private func rest() {
        if let scroll = seen.scroll, scroll.window != nil { scroll.contentOffset.y = ChatGlide.end(scroll) } else { quietly { position.scrollTo(edge: .bottom) } }
    }

    /// Stops a list that still rolls, and lets go of a finger that rests on it.
    private func halt() {
        if let scroll = seen.scroll, scroll.isTracking || scroll.isDecelerating {
            scroll.panGestureRecognizer.isEnabled = false; scroll.panGestureRecognizer.isEnabled = true
            scroll.setContentOffset(scroll.contentOffset, animated: false)
        }
        seen.motion.interaction(false)
    }
    private var correction: ChatScroll.Correction {
        let idle = seen.still && seen.jump == nil, visible = settled && store.isVisible && app.path.isEmpty && phase == .active && !onlyPinned
        if idle, visible, !seen.motion.touching, let scroll = seen.scroll, Self.overshoot(scroll) > 2 { return .closeHole }
        return seen.motion.correction(idle: idle,
            visible: visible,
            newer: store.hasNewer)
    }
    /// One pending adjustment, only after the actual measured end has stopped moving.
    private func settleEnd() {
        let target = correction
        guard target != seen.correction else { return }
        seen.cancelCorrection()
        guard target != .none else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--no-guard") { return }
        #endif
        seen.correction = target
        let generation = seen.motion.generation
        seen.settling = Task {
            defer { if !Task.isCancelled { seen.settling = nil; seen.correction = .none } }
            while !Task.isCancelled {
                let before = seen.motion.gap
                try? await Task.sleep(for: .milliseconds(target == .follow ? 120 : 180))
                guard !Task.isCancelled, generation == seen.motion.generation, correction == target else { return }
                if abs(before - seen.motion.gap) < 0.5 {
                    // A short way, so it needs no thread of its own: the list stands there at once and glides.
                    if let scroll = seen.scroll, scroll.window != nil { let step = ChatGlide.end(scroll) - scroll.contentOffset.y; rest(); Self.animateShift(step, in: seen) } else { rest() }
                    return
                }
            }
        }
    }
    private func keepEnd(_ step: CGFloat) {
        guard settled, atBottom, seen.motion.follows, !seen.motion.touching, seen.jump == nil,
              seen.still, !store.hasNewer, step > 0.5, step < 200,
              abs(seen.motion.gap) < 3 || abs(seen.motion.gap + step) < 3 else { return }
        rest()
    }
    /// Another keyboard is often a little taller or lower, and iOS changes over without any movement. The chat glides along instead of jumping.
    private func glide(_ note: Notification) {
        guard let from = note.userInfo?[UIResponder.keyboardFrameBeginUserInfoKey] as? CGRect, let to = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let screen = (note.object as? UIScreen)?.bounds.height ?? UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.screen.bounds.height }).first else { return }
        let old = seen.keyboard; seen.keyboard = max(0, screen - to.minY)
        // Only between two open keyboards. Opening and closing already move by themselves.
        guard old > 120, seen.keyboard > 120, from.minY < screen, app.path.isEmpty, abs(old - seen.keyboard) > 1, abs(old - seen.keyboard) < 200 else { return }
        let step = seen.keyboard - old; Self.animateShift(step, in: seen); quietly { hop = step }; withAnimation(.smooth(duration: 0.3)) { hop = 0 }
    }
    /// Something new at the end carries the list up at once. The jump is seen in the moment it happens, before it is drawn, and becomes a glide.
    private func watch(_ scroll: UIScrollView) {
        seen.scroll = scroll
        seen.watching = scroll.observe(\.contentOffset, options: [.old, .new]) { [weak seen] scroll, change in
            guard let old = change.oldValue?.y, let new = change.newValue?.y, abs(new - old) > 12, abs(new - old) < 900 else { return }
            MainActor.assumeIsolated {
                guard let seen, !seen.mending, !seen.motion.touching, seen.motion.follows, seen.jump == nil, CACurrentMediaTime() - seen.fresh < 0.15 else { return }
                // The lazy list sometimes counts with a height it only guessed and goes too far, and a hole would stay below the last message.
                // UIKit knows the real end already. Put right here, before anything is drawn, nobody ever sees it.
                let over = Self.overshoot(scroll)
                let end = over > 1 && new - over > old - 1 ? new - over : new
                if end != new { seen.mending = true; scroll.contentOffset.y = end; seen.mending = false }
                Self.animateShift(end - old, in: seen)
            }
        }
    }
    /// How far the list stands beyond its real end.
    private static func overshoot(_ scroll: UIScrollView) -> CGFloat {
        let end = max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        return scroll.contentOffset.y - end
    }
    /// The list stands at its new place at once, only the picture of it glides there. Moved by SwiftUI itself, the lazy list would
    /// measure other rows on the way, correct its place, move again, and tremble.
    private static func animateShift(_ step: CGFloat, in seen: SeenRows) {
        guard !UIAccessibility.isReduceMotionEnabled, !seen.motion.touching, seen.motion.follows, let layer = seen.scroll?.layer else { return }
        // A spring without any bounce: quick at first, very soft at the end.
        let glide = CASpringAnimation(perceptualDuration: 0.36, bounce: 0)
        glide.keyPath = "bounds.origin"; glide.isAdditive = true; glide.fromValue = CGPoint(x: 0, y: -step); glide.toValue = CGPoint.zero
        glide.duration = glide.settlingDuration
        layer.add(glide, forKey: nil)
    }
    private func showPinned(_ on: Bool) { focused = false; Haptics.impact(.soft); withAnimation(.spring(duration: 0.38, bounce: 0.12)) { onlyPinned = on } }
    private func go(_ id: String) {
        if onlyPinned { showPinned(false) }  // whatever is looked for lies in the conversation
        seen.interrupt()
        highlighted = nil
        seen.jump = Task {
            defer {
                if !Task.isCancelled {
                    seen.jump = nil
                    if seen.motion.gap >= -3 { seen.motion.measure(seen.motion.gap); anchorEnd = true }
                    guardRows()
                }
            }
            guard await store.bring(id) else { if !Task.isCancelled { say("Nachricht ist nicht mehr da") }; return }
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            seen.motion.select(end: false); anchorEnd = false
            // Avoid animating through hundreds of unmeasured rows on a search result.
            let origin = seen.last.flatMap { last in store.rows.firstIndex { $0.id == last } }
            let target = store.rows.firstIndex { $0.id == id }
            if let origin, let target, abs(target - origin) < 24, !UIAccessibility.isReduceMotionEnabled {
                withAnimation(.smooth(duration: 0.38)) { position.scrollTo(id: id, anchor: .center) }
            } else {
                quietly { position.scrollTo(id: id, anchor: .center) }
            }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if seen.ids.isEmpty { quietly { position.scrollTo(id: id, anchor: .center) } }
            withAnimation { highlighted = id }
        }
    }
    private func say(_ words: String) { withAnimation(.spring(duration: 0.3)) { toast = words }; Task { try? await Task.sleep(for: .seconds(1.5)); withAnimation { if toast == words { toast = nil } } } }
    private func quietly(_ change: () -> Void) { var transaction = Transaction(); transaction.disablesAnimations = true; withTransaction(transaction, change) }
    private func wire() {
        actions.open = { message, index in
            guard let item = message.payload.items[safe: index], !item.assetID.isEmpty else { return }
            if item.visual { viewing = ChatViewerItem(message: message, index: index) }
            else { Task { do { say("Wird geöffnet …"); document = ChatDocument(url: try await ChatMedia.shared.named(item, api: app.api)) } catch { store.error = error.localizedDescription } } }
        }
        actions.hold = { row, frame in focused = false; quietly { held = Held(row: row, frame: frame) } }
        actions.reply = { message in model.editing = nil; model.withEffect = false; model.reply = message; focused = true }
        actions.jump = { go($0) }
        actions.replay = { message in if let show = ChatEffectShow(message.id, message.payload) { store.effect = show } }
        actions.failed = { failed = $0 }
        actions.original = { event in focused = false; app.openOriginal(event.kind, event.refs.last) }
        actions.answer = { event in actions.reply(event.quote(partner: partner, me: store.me)) }
        actions.more = { event in focused = false; chosen = event }
    }
    private func perform(_ action: ChatFocusView.Action, _ message: ChatMessage) {
        switch action {
        case .reply: actions.reply(message)
        case .effect: actions.reply(message); model.withEffect = true
        case .copy: UIPasteboard.general.string = message.payload.words.isEmpty ? message.payload.transcript ?? "" : message.payload.words; say("Kopiert")
        case .select: selecting = message
        case .edit: model.reply = nil; model.editing = message; text = message.payload.words; focused = true
        case .delete:
            // Asked already, right below the lifted message. Its place stays empty until the server has answered.
            Task { _ = await store.delete(message); withAnimation(.easeInOut(duration: 0.25)) { ChatLifted.shared.id = nil }; ChatLifted.shared.leaving[message.id] = nil }
        case .forward: forwarding = message
        case .pin: Task { await store.pin(message, message.pinnedAt == nil) }
        case .topic: sorting = message
        case .stickers: model.sheet = .stickers
        case .info: info = message
        case .share: forwarding = message
        case .save: Task { do { for item in message.payload.items where item.visual { try await ChatSaver.photos(item, api: app.api) }; Haptics.success(); say("In Fotos gesichert") } catch { store.error = error.localizedDescription } }
        }
    }
    /// Every protected picture is a message of its own; words and other files follow as an ordinary one.
    private func sendGuarded(_ mode: String, _ drafts: [ChatDraft], _ words: ChatPayload, _ compact: Bool) {
        if model.time != nil { model.note = "Geschützte Bilder lassen sich nicht planen. Sie gehen immer sofort raus."; return }
        if drafts.contains(where: { $0.kind == .video && ($0.duration ?? 0) > 60.5 }) { model.note = "Geschützte Videos dürfen höchstens eine Minute lang sein."; return }
        if drafts.contains(where: { $0.kind == .video && $0.size > 150 << 20 }) { model.note = "Dieses Video ist zu groß. Geschützt gehen höchstens 150 MB."; return }
        let secret = drafts.filter { ChatDraftModel.guardable($0) }, open = drafts.filter { !ChatDraftModel.guardable($0) }
        ChatInput.sent(); text = ""; withAnimation(.spring(duration: 0.3)) { model.clear() }
        if onlyPinned { showPinned(false) }; if closeKeyboardAfterSend { focused = false }; Haptics.impact(.light)
        for draft in secret { var note = ChatPayload(); note.replyTo = words.replyTo; note.silent = words.silent; note.guarded = ChatGuarded(mode: mode, kind: draft.kind == .video ? "video" : "image", duration: draft.kind == .video ? max(0.1, min(61, draft.duration ?? 1)) : nil); store.send(note, drafts: [draft], shrink: compact) }
        if !words.words.isEmpty || !open.isEmpty { store.send(words, drafts: open, shrink: compact) }
    }
    private func send(_ effect: ChatEffect?) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let message = model.editing {
            let original = text
            Task {
                if words != message.payload.words {
                    guard await store.edit(message, text: words) else { return }
                }
                guard model.editing?.id == message.id, text == original else { return }
                model.editing = nil; text = ""
            }
            return
        }
        // Planned ones come later, silent ones were chosen that way: there is nothing to ask.
        if model.time != nil || model.silent { deliver(effect) } else { model.gate(app.partner?.presence, after: effect == nil ? 0 : 0.5) { deliver(effect) } }
    }
    private func deliver(_ effect: ChatEffect?) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var payload = ChatPayload(); payload.text = words.isEmpty ? nil : words; payload.answer(model.reply); payload.effect = effect?.rawValue; payload.customEffect = effect == .custom ? model.custom : nil; payload.color = store.colors ? model.color : nil; payload.silent = model.silent ? true : nil; payload.notificationPriority = model.urgent && !model.silent ? "urgent" : nil
        let time = model.time
        let drafts = model.drafts, compact = model.compact
        if let mode = model.guarding, !drafts.isEmpty { sendGuarded(mode, drafts, payload, compact); return }
        if store.legacy, !drafts.isEmpty { model.note = "Anhänge brauchen das neue Server-Update 13.0.0."; return }
        ChatInput.sent(); text = ""; withAnimation(.spring(duration: 0.3)) { model.clear() }
        if onlyPinned { showPinned(false) }
        if closeKeyboardAfterSend { focused = false }
        Haptics.impact(.light)
        guard let time else { store.send(payload, drafts: drafts, shrink: compact); return }
        if store.plan(payload, drafts: drafts, at: time, shrink: compact) { say(time.rhythm == .none ? "Geplant für " + ChatPlanTime.when(time.date ?? .now) : "Regelmäßig geplant") }
    }
}
/// An own message rises out of the input field to its place. Only its picture moves, the list knows the final place from the start.
private struct SendFlight: Transition {
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content, phase: TransitionPhase) -> some View {
        let away = phase == .willAppear && !calm
        content.scaleEffect(x: away ? 1.05 : 1, y: away ? 0.94 : 1, anchor: .bottomTrailing).offset(y: away ? 26 : 0).opacity(phase == .willAppear ? 0 : 1)
    }
}
/// A tap near the clock normally scrolls every list to its beginning. In a chat that is years away, and the picture right below is what was meant.
private struct NoJumpToTop: UIViewRepresentable {
    let found: (UIScrollView) -> Void
    final class Probe: UIView {
        var found: ((UIScrollView) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view: UIView? = superview
            while let here = view, !(here is UIScrollView) { view = here.superview }
            if let scroll = view as? UIScrollView { scroll.scrollsToTop = false; found?(scroll) }
        }
    }
    func makeUIView(context: Context) -> Probe { let view = Probe(); view.found = found; view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: Probe, context: Context) {}
}
private struct ChatRevealShift: ViewModifier { func body(content: Content) -> some View { content.offset(x: ChatReveal.shared.offset) } }
extension ChatPayload {
    /// Cards and messages are both answered with the same gesture.
    @MainActor mutating func answer(_ message: ChatMessage?) { guard let id = message?.id else { return }; if ChatStore.shared.event(id) != nil { replyEvent = id } else { replyTo = id } }
}
/// Sheets live here, so the conversation itself stays readable.
private struct ChatSheets: ViewModifier {
    @Bindable var model: ChatDraftModel
    @Binding var viewing: ChatViewerItem?
    @Binding var document: ChatDocument?
    @Binding var info: ChatMessage?
    @Binding var selecting: ChatMessage?
    @Binding var forwarding: ChatMessage?
    let partner: String
    @Environment(AppState.self) private var app
    let pictures: () -> [ChatViewerItem]
    let done: (String) -> Void
    func body(content: Content) -> some View {
        content
            .sheet(item: $model.sheet) { sheet in
                switch sheet {
                case .photos: ChatPhotoPicker { results in model.sheet = nil; model.add(results) }.ignoresSafeArea()
                case .camera: MomentCameraView { result in model.sheet = nil; switch result { case .success(let media): model.add(media); case .failure(let error): if !(error is CancellationError) { model.note = error.localizedDescription } } }.ignoresSafeArea()
                case .place: ChatPlacePicker { place in var payload = ChatPayload(); payload.place = place; payload.answer(model.reply); let ready = payload; model.gate(app.partner?.presence, after: 0.6) { var ready = ready; ready.notificationPriority = model.urgent ? "urgent" : nil; model.reply = nil; model.urgent = false; ChatStore.shared.send(ready) } }
                case .stickers: ChatStickerSheet { payload, drafts in var payload = payload; payload.answer(model.reply); let ready = payload; model.gate(app.partner?.presence, after: 0.6) { var ready = ready; ready.notificationPriority = model.urgent ? "urgent" : nil; model.reply = nil; model.urgent = false; ChatStore.shared.send(ready, drafts: drafts) } }
                case .voice: VoiceComposerView()
                case .plan: PlannerEditor(initial: nil, initialDate: .now, onSaved: { record in var payload = ChatPayload(); payload.text = "Ein gemeinsamer Plan: " + (record.payload.title ?? "Unsere Zeit"); payload.referenceID = record.id; ChatStore.shared.send(payload) })
                case .look: NavigationStack { ChatLookView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { model.sheet = nil } } } }
                }
            }
            .sheet(item: $model.asking) { ChatHushSheet(ask: $0, partner: partner, urgent: $model.urgent) }
            .sheet(item: $model.surprise) { wish in SurpriseEditor(words: wish.words, tint: wish.color, moment: wish.moment) { words in if !wish.words.isEmpty { UserDefaults.standard.set("", forKey: ChatComposer.draftKey) }; done(words) } }
            .fullScreenCover(item: $viewing) { item in let items = pictures(); ChatViewer(items: items.contains(item) ? items : [item], selection: item.id) }
            .sheet(item: $document) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
            .sheet(item: $info) { ChatInfoSheet(message: $0, partner: partner) }
            .sheet(item: $selecting) { ChatSelectSheet(text: $0.payload.words) }
            .sheet(item: $forwarding) { ChatForwardSheet(message: $0, done: done) }
    }
}
