import SwiftUI

/// The conversation of the two.
struct MessengerView: View {
    var initialMessageID: String? = nil
    /// Shown inside another screen with its own title and tabs.
    @Environment(AppState.self) private var app
    @Environment(\.isPresented) private var presented
    @Environment(\.scenePhase) private var phase
    @State private var store = ChatStore.shared
    @State private var model = ChatDraftModel()
    // Only the composer observes each keystroke. Send, edit and drop read the current draft on demand.
    private var text: String {
        get { DraftText.shared.text }
        nonmutating set { DraftText.shared.set(newValue) }
    }
    @AppStorage("rjlove.keyboard-dismiss-after-send") private var closeKeyboardAfterSend = false
    @State private var focused = false
    @State private var atBottom = true
    @State private var settled = false
    @State private var highlighted: String?
    @State private var list = ChatListLink()
    /// A page of older or newer messages is on its way.
    @State private var pages = Pages()
    @MainActor private final class Pages { var older = false, newer = false, jump: Task<Void, Never>? }
    @State private var held: Held?
    private struct Held: Identifiable { let row: ChatRow; let frame: CGRect; var id: String { row.id } }
    @State private var actions = ChatActions()
    @State private var viewing: ChatViewerItem?
    @State private var document: ChatDocument?
    private struct Chosen: Identifiable { let event: ChatEvent; let frame: CGRect; var id: String { event.id } }
    @State private var chosen: Chosen?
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
            .safeAreaBar(edge: .bottom, spacing: 0) { VStack(alignment: .trailing, spacing: 0) { PlanChip(theme: store.theme) { focused = false; app.open(.plans) }.padding(.trailing, 14); ChatComposer(model: model, focused: $focused, theme: store.theme, partner: partner, send: send) } }  // never behind a taller keyboard, not even for a moment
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
                model.take(providers) { DraftText.shared.append($0) }; return true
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
            .fullScreenCover(item: $chosen) { chosen in ChatEventFocus(event: chosen.event, frame: chosen.frame, mine: chosen.event.ownerID == store.me, theme: store.theme, partner: partner, act: { perform($0, chosen.event) }, close: { ChatLifted.shared.id = nil; quietly { self.chosen = nil } }).onAppear { ChatLifted.shared.id = chosen.id }.presentationBackground(.clear) }
            .environment(\.openURL, LinkDoor.action)
            // Something was asked for from outside: whatever lies above the conversation makes room.
            .onChange(of: store.pinned.isEmpty) { _, none in if none, onlyPinned { showPinned(false) } }
            .onChange(of: app.stackVersion) { _, _ in viewing = nil; document = nil; info = nil; selecting = nil; forwarding = nil; sorting = nil; model.sheet = nil; model.menu = false; chosen = nil; LinkDoor.close() }
            .fullScreenCover(item: $held) { held in ChatFocusView(row: held.row, frame: held.frame, mine: held.row.message?.ownerID == store.me, theme: store.theme, partner: partner, act: { perform($0, held.row.message!) }, react: { store.react(held.row.message!, $0, big: $1) }, close: { quietly { self.held = nil } }).presentationBackground(.clear) }
            .confirmationDialog("Nachricht nicht gesendet", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } }), titleVisibility: .visible, presenting: failed) { row in Button("Erneut senden") { ChatSender.shared.retry(row.id) }; Button("Nicht senden und löschen", role: .destructive) { ChatSender.shared.discard(row.id) } } message: { Text($0.outgoing?.failure ?? "Die Nachricht wartet auf eine Verbindung und wird dann von selbst gesendet.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { store.error != nil || model.note != nil }, set: { if !$0 { store.error = nil; model.note = nil } })) { Button("OK", role: .cancel) {} } message: { Text(store.error ?? model.note ?? "") }
    }
    private var living: some View {
        asking
            .onAppear { wire(); store.appear(app); store.greet() }
            .onDisappear { pages.jump?.cancel(); store.disappear() }  // what plays goes on, also on other pages and with a locked iPhone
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
            .onChange(of: phase == .background || !app.path.isEmpty) { _, away in if away, atBottom { store.trim(); list.view?.forgetHeights() } }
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

    private var lines: [ChatLine] {
        var lines: [ChatLine] = []; lines.reserveCapacity(store.rows.count + 3)
        if !store.rows.isEmpty { lines.append(store.hasOlder ? .older : .begin) }
        for row in store.rows { lines.append(.row(row)) }
        if store.hasNewer { lines.append(.newer) }
        if let typing = store.typing { lines.append(.typing(typing)) }
        return lines
    }
    private var conversation: some View {
        GeometryReader { room in
            ChatList(link: list, app: app, lines: lines, look: .init(theme: store.theme, partner: partner, highlighted: highlighted, resting: !app.path.isEmpty), open: store.hasNewer, bars: room.safeAreaInsets, animated: settled, actions: actions) { view in
                view.changed = { near in Task { if atBottom != near { atBottom = near }; if near { store.seenNewest() } } }
                view.wantsOlder = { loadOlder() }
                view.wantsNewer = { loadNewer() }
                view.rested = { store.lighten(around: list.view?.visible.first) }
            }.ignoresSafeArea()
        }
        // Both: an unsent message of your own stays last while new ones arrive above it.
        .onChange(of: [store.rows.last?.id, store.messages.last?.id]) { _, _ in
            Task { await store.readThrough() }
            if atBottom { store.seenNewest() }
        }
        // Whoever sends wants to see it, wherever the list is and whatever it is doing.
        .onChange(of: store.localSend) { _, _ in toEnd() }
        .overlay { if store.rows.isEmpty { if store.loading { ProgressView() } else { ContentUnavailableView { Label("Schreib den ersten Satz", systemImage: "heart.text.square.fill") } description: { Text("Alles hier bleibt zwischen euch beiden und auf eurem Server.") } } } }
        .overlay(alignment: .bottomTrailing) {
            ZStack { if !atBottom, !store.rows.isEmpty { newest.transition(.scale(scale: 0.5).combined(with: .opacity)) } }
                .animation(.spring(duration: 0.3), value: atBottom)
        }
        .task { try? await Task.sleep(for: .milliseconds(300)); settled = true }
    }
    /// Older messages, for as long as somebody is near the beginning of what is loaded. They may come at any time, also during a swipe:
    /// the list gives them places above what is being read.
    private func loadOlder() {
        guard store.hasOlder, !pages.older else { return }
        pages.older = true
        Task {
            if store.olderHere > 0 { store.showOlder() }
            else if await !store.fetchOlder() { try? await Task.sleep(for: .milliseconds(1500)) }
            await Task.yield(); pages.older = false; list.view?.setNeedsMore()
        }
    }
    private func loadNewer() {
        guard store.hasNewer, !pages.newer else { return }
        pages.newer = true
        Task { let before = store.messages.last?.id; await store.loadNewer(); if before == store.messages.last?.id { try? await Task.sleep(for: .milliseconds(1500)) }; await Task.yield(); pages.newer = false; list.view?.setNeedsMore() }
    }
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
        case "card": if let event = store.rows.compactMap(\.event).last(where: { $0.kind == "photo_request" }), let place = list.view?.bubble(event.id) { actions.more(event, place) }
        case "wish": model.sheet = .wish
        case "home-strip": HomeShareCenter.shared.pretend(app)
        case "home-panel": HomeShareCenter.shared.pretend(app); HomeShareCenter.shared.panel = true
        case "home-float": HomeShareCenter.shared.pretend(app); if let camera = HomeShareCenter.shared.shown(HomeShareCenter.shared.theirs).first(where: \.camera) { HomeShareCenter.shared.float(camera) }
        case "home-held": HomeShareCenter.shared.pretend(app); HomeShareCenter.shared.hideByHolding()
        case "home-intro": HomeShareCenter.shared.pretend(app); app.showingHomeIntro = true
        case "home-real": HomeShareCenter.shared.app = app; HomeKitDashboard.shared.activate(); app.showingHomeIntro = true
        case "home-settings": HomeShareCenter.shared.pretend(app); app.open(.setting(.home))
        case "home-page": HomeShareCenter.shared.pretend(app); app.open(.homeKit)
        case "home-away": HomeShareCenter.shared.pretend(app, present: false); HomeKitDashboard.shared.selectedID = "theirs"; app.open(.homeKit)
        case "icons": app.open(.setting(.icon))
        case "sleep": app.open(.sleep)
        case "sleep-profile": app.open(.action(.partner))
        case "sleep-intro": app.showingSleepIntro = true
        case "sleep-card": if let event = store.rows.compactMap(\.event).last(where: { $0.kind == "sleep" }) { app.chatJump = event.id }
        case "link": if let word = arguments.first(where: { $0.hasPrefix("--link=") })?.dropFirst(7), let url = URL(string: String(word)) { LinkDoor.open(url) }
        case "send", "send-time": text = "Ich freu mich auf dich"; NotificationCenter.default.post(name: .init("rj-preview-paint"), object: nil)
        case "hush": text = "Schläfst du schon?"; model.gate(app.partner?.presence) {}
        case "hush-field": text = ""; focused = true
        case "surprise": model.surprise = .init(words: "Ich denk an dich, mein Schatz, ich liebe dich")
        case "keyboard": for _ in 0..<2 { focused = true; try? await Task.sleep(for: .seconds(1.5)); focused = false; try? await Task.sleep(for: .seconds(1.3)) }
        case "gap", "switch":
            text = ""; var lines: [String] = []
            func note(_ name: String) { lines.append(name + String(format: ": luecke %.1f, unten %@", gapNow, atBottom ? "ja" : "nein")) }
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
            let input = list.view?.window.flatMap(field)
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
                if ids.isEmpty { empty += 1 }
                gaps.append(Int(gapNow.rounded()))
            }
            focused = false; text = ""
            try? await Task.sleep(for: .seconds(1))
            go("c8")
            try? await Task.sleep(for: .seconds(2.5))
            let before = ids.contains("c8"), y = list.view?.contentOffset.y ?? 0
            store.disturb(11)
            try? await Task.sleep(for: .seconds(1))
            let after = ids.contains("c8"), drift = (list.view?.contentOffset.y ?? 0) - y
            toEnd()
            try? await Task.sleep(for: .seconds(1.5))
            let report = "gaps=\(gaps) empty=\(empty) draftErrors=\(drafts) anchor=\(before)/\(after) offsetDelta=\(drift) end=\(Int(gapNow.rounded())) views=\(list.view?.mounted ?? 0)"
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
                ("ganz weit oben", false, "Von weit", { self.scrollBack(150) }), ("beim Ausrollen", false, "Im Rollen", { self.scrollBack(16) }),
                ("in der Suche", false, "Nach der Suche", { self.scrollBack(60); store.pretendFar() })
            ] as [(String, Bool, String, () -> Void)] {
                if let only = arguments.first(where: { $0.hasPrefix("--only=") })?.dropFirst(7), !only.split(separator: ",").contains(where: { name == $0 }) { continue }
                focused = keyboard; try? await Task.sleep(for: .seconds(1)); prepare(); try? await Task.sleep(for: .seconds(0.8)); text = words; try? await Task.sleep(for: .milliseconds(300))
                let film = ScrollFilm(list.view); send(nil)
                if name == "schnell" { for word in ["Zwei", "Drei", "Vier"] { try? await Task.sleep(for: .milliseconds(140)); text = word; send(nil) } }
                let sent = name == "schnell" ? "Vier" : words
                try? await Task.sleep(for: .seconds(1.6))
                let row = store.rows.last, there = row?.message?.payload.text == sent && row.map { ids.contains($0.id) } == true
                lines.append("\(name): \(there ? "unten" : "FEHLT"), Abstand \(Int(gapNow.rounded())), \(film.stop())")
                if store.hasNewer { store.pretendFar(false) }
                toEnd(); try? await Task.sleep(for: .seconds(0.8))
            }
            focused = false
            try? lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "sendfar.txt"), atomically: true, encoding: .utf8)
        case "notice": NoticeCenter.shared.preview(theirs: true, app)
        case "nap": NapCenter.shared.preview(app, theirs: true)
        case "nap-rest": NapCenter.shared.preview(app, theirs: true, kind: "rest")
        case "nap-watch": NapCenter.shared.preview(app, theirs: true, kind: "sleep")
        case "nap-mine": NapCenter.shared.preview(app, theirs: false, minutes: 1)
        case "nap-ask": NapCenter.shared.preview(app, theirs: false)
        case "me": NapCenter.shared.app = app; app.open(.status)
        case "me-nap": NapCenter.shared.preview(app, theirs: false, minutes: 1); app.open(.status)
        case "notice-chip": NoticeCenter.shared.preview(theirs: false, app)
        case "stress":
            var empty = 0, longest = 0, run = 0, checks = 0
            let watch = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(25)); checks += 1; if ids.isEmpty { empty += 1; run += 1; longest = max(longest, run) } else { run = 0 } } }
            var random = SystemRandomNumberGenerator()
            for step in 0..<220 {
                switch Int.random(in: 0..<7, using: &random) {
                case 0, 1: focused.toggle()
                case 2: text = String(repeating: "Mein Handy ist gleich leer und bis dahin ", count: Int.random(in: 0..<7, using: &random))
                case 3: if let row = store.rows.randomElement() { list.view?.go(to: row.id) }
                case 4: toEnd()
                default: store.disturb(step)
                }
                try? await Task.sleep(for: .milliseconds(Int.random(in: 20..<330, using: &random)))
            }
            watch.cancel(); let report = "STRESS checks=\(checks) empty=\(empty) longest=\(longest * 25)ms views=\(list.view?.mounted ?? 0) rows=\(store.rows.count)"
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
        case "top": go("c2")
        case "middle": go("c8")
        case "plus": model.menu = true
        case "format": go("x3")
        case "format-field":
            let words = "Ich hab dich lieb und heute Abend gibt es etwas"; DraftText.shared.set(words); focused = true; try? await Task.sleep(for: .seconds(1.5))
            (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).compactMap { $0.rjFirst(ChatInput.Field.self) }.first)?.selectedRange = NSRange(location: 8, length: 9)
            try? await Task.sleep(for: .seconds(0.6)); DraftText.shared.change { $0.weight = "bold"; $0.color = "#ff2d78,#7a5cff"; $0.effect = "wave" }
        case "topic": sorting = store.messages.last
        case "drafts": if let one = ChatMedia.shared.peek("p1")?.jpegData(compressionQuality: 0.9), let two = ChatMedia.shared.peek("g1")?.jpegData(compressionQuality: 0.9) { model.drafts = [ChatDrafts.picture(one, type: .jpeg), ChatDrafts.picture(two, type: .jpeg)].compactMap { $0 } }
        case "guard-drafts": if let one = ChatMedia.shared.peek("p1")?.jpegData(compressionQuality: 0.9) { model.drafts = [ChatDrafts.picture(one, type: .jpeg)].compactMap { $0 }; model.guarding = "once" }
        case "guard": var payload = ChatPayload(); payload.guarded = ChatGuarded(mode: "once", kind: "image"); GuardCenter.shared.open = ChatMessage(id: "guard", ownerID: "partner", date: .now, payload: payload)
        case "dictate": store.pretendTyping("dictate")
        case "words": for _ in 0..<4 { try? await Task.sleep(for: .seconds(1)); go("c9") }
        case "writing": model.dictate { try? await Task.sleep(for: .seconds(20)) }
        case "record": focused = true; try? await Task.sleep(for: .seconds(1.2)); NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "press")
        case "voice":
            var lines: [String] = []
            for (name, keyboard, back) in [("unten", false, 0), ("Tastatur", true, 0), ("weiter oben", false, 14), ("weiter oben, Tastatur", true, 9)] {
                focused = keyboard; try? await Task.sleep(for: .seconds(1)); if back > 0 { scrollBack(back) }; try? await Task.sleep(for: .milliseconds(500))
                NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "press"); try? await Task.sleep(for: .seconds(1.6))
                let film = ScrollFilm(list.view), before = store.rows.last?.id; NotificationCenter.default.post(name: .init("rj-perf-mic"), object: "release"); try? await Task.sleep(for: .seconds(2.2))
                lines.append("\(name): \(store.rows.last?.id != before ? "gesendet" : "NICHT gesendet"), \(store.rows.last.map { ids.contains($0.id) } == true ? "unten" : "FEHLT"), Abstand \(Int(gapNow.rounded())), \(film.stop())")
            }
            try? lines.joined(separator: "\n").write(to: URL.documentsDirectory.appending(path: "voice.txt"), atomically: true, encoding: .utf8)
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
    private var ids: [String] { list.view?.visible ?? [] }
    private var gapNow: Double { Double(list.view?.gap ?? 0) }
    private func scrollBack(_ count: Int) { list.view?.go(to: store.rows[max(0, store.rows.count - count)].id, animated: false) }
    /// What the eye sees of the list, picture by picture: the way to the end, and every movement in the wrong direction.
    @MainActor private final class ScrollFilm: NSObject {
        private var link: CADisplayLink?, ways: [Double] = [], last = 0.0, slow = 0.0
        private weak var list: ChatListView?
        init(_ list: ChatListView?) { self.list = list; super.init()
            link = CADisplayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common) }
        @objc private func step(_ link: CADisplayLink) {
            if last > 0 { slow = max(slow, link.timestamp - last) }; last = link.timestamp
            if let way = list?.drift, way.isFinite { ways.append(way) }
        }
        func stop() -> String {
            link?.invalidate()
            var back = 0.0; for (a, b) in zip(ways, ways.dropFirst()) where b > a && b - a < 2000 { back += b - a }
            let quiet = ways.lastIndex { abs($0 - (ways.last ?? 0)) > 1 } ?? 0
            return "Ende \(Int((ways.last ?? 0).rounded())), zurueck \(Int(back.rounded())), darueber \(Int(min(0, ways.min() ?? 0).rounded())), ruhig nach \(quiet) Bildern, laengstes Bild \(Int(slow * 1000)) ms"
        }
    }
    #endif

    private var pictures: [ChatViewerItem] { store.rows.compactMap { $0.outgoing == nil ? $0.message : nil }.flatMap { message in message.deleted ? [] : message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
    private func toEnd() {
        pages.jump?.cancel(); pages.jump = nil
        guard store.hasNewer, !store.returnToEnd() else { Task { await Task.yield(); list.view?.toEnd() }; list.view?.toEnd(); return }
        pages.jump = Task { await store.showNewest(); guard !Task.isCancelled, !store.hasNewer else { return }; await Task.yield(); list.view?.toEnd() }
    }
    private func showPinned(_ on: Bool) { focused = false; Haptics.impact(.soft); withAnimation(.spring(duration: 0.38, bounce: 0.12)) { onlyPinned = on } }
    private func go(_ id: String) {
        if onlyPinned { showPinned(false) }  // whatever is looked for lies in the conversation
        pages.jump?.cancel(); highlighted = nil
        pages.jump = Task {
            guard await store.bring(id) else { if !Task.isCancelled { say("Nachricht ist nicht mehr da") }; return }
            guard !Task.isCancelled else { return }
            list.view?.go(to: id)
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { withAnimation { highlighted = id } }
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
        actions.more = { event, frame in focused = false; quietly { chosen = Chosen(event: event, frame: frame) } }
    }
    private func perform(_ action: ChatEventFocus.Action, _ event: ChatEvent) {
        switch action {
        case .reply: actions.answer(event)
        case .open: actions.original(event)
        case .hide: withAnimation { store.show(event.group, false) }; say("Ausgeblendet")
        case .nudge: if let wish = app.outgoingPhotoRequest, wish.id.caseInsensitiveCompare(event.refs.last ?? "") == .orderedSame { Task { if await app.nudgePhotoRequest(wish) { say("Erinnert") } } } else { say("Der Wunsch ist nicht mehr offen") }
        case .delete:
            let id = event.refs.last ?? ""
            let wish = app.records.first { $0.id.caseInsensitiveCompare(id) == .orderedSame } ?? SharedRecord(id: id, kind: .photo_request, ownerID: event.ownerID, payload: RecordPayload(), createdAt: event.createdAt, updatedAt: event.updatedAt)
            Task { if await app.recallPhotoRequest(wish) { await store.refresh(); say("Für beide gelöscht") } }
        }
    }
    private func perform(_ action: ChatFocusView.Action, _ message: ChatMessage) {
        switch action {
        case .reply: actions.reply(message)
        case .effect: actions.reply(message); model.withEffect = true
        case .copy: UIPasteboard.general.string = message.payload.words.isEmpty ? message.payload.transcript ?? "" : message.payload.words; say("Kopiert")
        case .select: selecting = message
        case .edit: model.reply = nil; model.editing = message; DraftText.shared.set(message.payload.words, message.payload.formats ?? []); focused = true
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
        if let message = model.editing {
            let original = text, spans = DraftText.shared.spans, (words, looks) = ChatSpans.trimmed(original, spans)
            Task {
                if words != message.payload.words || store.formats && looks != message.payload.formats ?? [] {
                    guard await store.edit(message, text: words, looks: looks) else { return }
                }
                guard model.editing?.id == message.id, text == original, DraftText.shared.spans == spans else { return }
                model.editing = nil; text = ""
            }
            return
        }
        // Planned ones come later, silent ones were chosen that way: there is nothing to ask.
        if model.time != nil || model.silent { deliver(effect) } else { model.gate(app.partner?.presence, after: effect == nil ? 0 : 0.5) { deliver(effect) } }
    }
    private func deliver(_ effect: ChatEffect?) {
        let (words, looks) = ChatSpans.trimmed(text, DraftText.shared.spans)
        // An older server would pass on hidden words openly.
        if !store.formats, looks.contains(where: { $0.look.cover != nil }) { model.note = "Versteckte Wörter brauchen das neue Server-Update 13.16.0."; return }
        var payload = ChatPayload(); payload.text = words.isEmpty ? nil : words; payload.formats = store.formats && !looks.isEmpty ? looks : nil; payload.answer(model.reply); payload.effect = effect?.rawValue; payload.customEffect = effect == .custom ? model.custom : nil; payload.color = store.colors ? model.color : nil; payload.silent = model.silent ? true : nil; payload.notificationPriority = model.urgent && !model.silent ? "urgent" : nil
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
                case .camera: MomentCameraView(video: true) { result in model.sheet = nil; switch result { case .success(let media): model.add(media); case .failure(let error): if !(error is CancellationError) { model.note = error.localizedDescription } } }.ignoresSafeArea()
                case .place: ChatPlacePicker { place in var payload = ChatPayload(); payload.place = place; payload.answer(model.reply); let ready = payload; model.gate(app.partner?.presence, after: 0.6) { var ready = ready; ready.notificationPriority = model.urgent ? "urgent" : nil; model.reply = nil; model.urgent = false; ChatStore.shared.send(ready) } }
                case .stickers: ChatStickerSheet { payload, drafts in var payload = payload; payload.answer(model.reply); let ready = payload; model.gate(app.partner?.presence, after: 0.6) { var ready = ready; ready.notificationPriority = model.urgent ? "urgent" : nil; model.reply = nil; model.urgent = false; ChatStore.shared.send(ready, drafts: drafts) } }
                case .voice: VoiceComposerView()
                case .wish: PhotoWishSheet()
                case .plan: PlannerEditor(initial: nil, initialDate: .now, onSaved: { record in var payload = ChatPayload(); payload.text = "Ein gemeinsamer Plan: " + (record.payload.title ?? "Unsere Zeit"); payload.referenceID = record.id; ChatStore.shared.send(payload) })
                case .look: NavigationStack { ChatLookView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { model.sheet = nil } } } }
                }
            }
            .sheet(item: $model.asking) { ChatHushSheet(ask: $0, partner: partner, urgent: $model.urgent) }
            .sheet(item: $model.surprise) { wish in SurpriseEditor(words: wish.words, tint: wish.color, moment: wish.moment) { words in if !wish.words.isEmpty { DraftText.shared.clear() }; done(words) } }
            .fullScreenCover(item: $viewing) { item in let items = pictures(); ChatViewer(items: items.contains(item) ? items : [item], selection: item.id) }
            .sheet(item: $document) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
            .sheet(item: $info) { ChatInfoSheet(message: $0, partner: partner) }
            .sheet(item: $selecting) { ChatSelectSheet(text: $0.payload.words) }
            .sheet(item: $forwarding) { ChatForwardSheet(message: $0, done: done) }
    }
}

#if DEBUG
extension UIView { func rjFirst<T: UIView>(_ kind: T.Type) -> T? { if let me = self as? T { return me }; for view in subviews { if let found = view.rjFirst(kind) { return found } }; return nil } }
#endif
