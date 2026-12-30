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
    @AppStorage("rjlove.chat-draft") private var text = ""
    @AppStorage("rjlove.keyboard-dismiss-after-send") private var closeKeyboardAfterSend = false
    @State private var focused = false
    @State private var position = ScrollPosition(idType: String.self)
    @State private var atBottom = true
    @State private var settled = false
    @State private var edge = Edge.none
    private enum Edge { case none, top, bottom }
    @State private var highlighted: String?
    @State private var held: Held?
    private struct Held: Identifiable { let row: ChatRow; let frame: CGRect; var id: String { row.id } }
    @State private var actions = ChatActions()
    @State private var viewing: ChatViewerItem?
    @State private var document: ChatDocument?
    @State private var details = false
    @State private var detailStart: ChatDetailsView.Tab?
    @State private var searching = false
    @State private var info: ChatMessage?
    @State private var selecting: ChatMessage?
    @State private var forwarding: ChatMessage?
    @State private var deleting: ChatMessage?
    @State private var failed: ChatRow?
    @State private var toast: String?
    private var partner: String { app.partner?.displayName ?? "Schatzi" }

    var body: some View {
        conversation
            .background { ChatBackdrop(theme: store.theme).ignoresSafeArea() }
            .overlay { if model.menu { Color.black.opacity(0.08).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { withAnimation(.spring(duration: 0.28)) { model.menu = false } }.transition(.opacity).accessibilityHidden(true) } }
            .overlay(alignment: .bottomLeading) { if model.menu { ChatPlusMenu(model: model, theme: store.theme).padding(.leading, 12).transition(.scale(scale: 0.4, anchor: .bottomLeading).combined(with: .opacity)) } }
            .safeAreaBar(edge: .bottom, spacing: 0) { ChatComposer(model: model, text: $text, focused: $focused, theme: store.theme, partner: partner, send: send) }
            .safeAreaBar(edge: .top, spacing: 0) { VStack(spacing: 6) { ChatHeader(theme: store.theme, typing: store.typing, online: store.online || store.legacy) { focused = false; detailStart = nil; details = true }; pinnedBar; legacyNote }.padding(.top, -50).padding(.bottom, 4).frame(maxWidth: .infinity).background { Rectangle().fill(.thinMaterial).overlay(Color.chatPage.opacity(store.theme.backdrop == "none" ? 0.6 : 0.15)).mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.96), location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }.padding(.bottom, -14).ignoresSafeArea(edges: .top).allowsHitTesting(false) } }
            .overlay { if let effect = store.effect, let kind = ChatEffect(rawValue: effect.name) { ChatScreenEffect(effect: kind, text: store.message(effect.id)?.payload.words ?? "") { store.effect = nil }.id(effect.id) } }
            .overlay(alignment: .center) { if let toast { Label(toast, systemImage: "checkmark").font(.subheadline.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: Capsule()).transition(.scale(scale: 0.8).combined(with: .opacity)) } }
            .navigationBarTitleDisplayMode(.inline).toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            // A pushed chat uses the whole screen; as its own tab it must not lock anyone in.
            .toolbar(presented ? .hidden : .automatic, for: .tabBar)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Suchen", systemImage: "magnifyingglass") { focused = false; searching = true } } }
            .modifier(ChatSheets(model: model, viewing: $viewing, document: $document, info: $info, selecting: $selecting, forwarding: $forwarding, partner: partner, pictures: pictures, done: say))
            .sheet(isPresented: $details) { ChatDetailsView(jump: { go($0) }, start: detailStart) }
            .sheet(isPresented: $searching) { ChatSearchView { id in searching = false; go(id) } }
            .fullScreenCover(item: $held) { held in ChatFocusView(row: held.row, frame: held.frame, mine: held.row.message?.ownerID == store.me, theme: store.theme, partner: partner, act: { perform($0, held.row.message!) }, react: { store.react(held.row.message!, $0) }, close: { quietly { self.held = nil } }).presentationBackground(.clear) }
            .alert("Für beide löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { message in Button("Löschen", role: .destructive) { Task { _ = await store.delete(message) } }; Button("Abbrechen", role: .cancel) {} } message: { _ in Text("Bei euch beiden steht danach „Nachricht wurde gelöscht“. Inhalt und Anhänge verschwinden auch vom Server.") }
            .confirmationDialog("Nachricht nicht gesendet", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } }), titleVisibility: .visible, presenting: failed) { row in Button("Erneut senden") { ChatSender.shared.retry(row.id) }; Button("Nicht senden und löschen", role: .destructive) { ChatSender.shared.discard(row.id) } } message: { Text($0.outgoing?.failure ?? "Die Nachricht wartet auf eine Verbindung und wird dann von selbst gesendet.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { store.error != nil || model.note != nil }, set: { if !$0 { store.error = nil; model.note = nil } })) { Button("OK", role: .cancel) {} } message: { Text(store.error ?? model.note ?? "") }
            .onAppear { wire(); store.appear(app); store.greet() }
            .onDisappear { store.disappear(); ChatAudio.shared.stop() }
            .task(id: app.chatJump) { if !presented, let id = app.chatJump { app.chatJump = nil; Task { await store.refresh(); try? await Task.sleep(for: .milliseconds(250)); go(id) } } }
            .task { if let id = initialMessageID { try? await Task.sleep(for: .milliseconds(250)); go(id) } }
            #if DEBUG
            .task { await preview() }
            #endif
            .task(id: phase) { if phase == .active { await store.readThrough() } }
            .onChange(of: text) { _, value in if !value.isEmpty { store.type() } else { store.stopTyping() } }
    }

    // MARK: List

    private var conversation: some View {
        ScrollView {
            LazyVStack(spacing: 2.5) {
                if store.hasOlder { ProgressView().frame(height: 44) }
                else if !store.rows.isEmpty { VStack(spacing: 7) { Image(systemName: "heart.fill").font(.title3).foregroundStyle(store.theme.tint); Text("Hier hat euer Gespräch angefangen.").font(.footnote).foregroundStyle(.secondary) }.padding(.vertical, 26) }
                ForEach(store.rows) { row in
                    let quoted = row.message?.payload.replyTo.flatMap(store.message)
                    ChatRowView(row: row, mine: row.message?.ownerID == store.me, theme: store.theme, quoted: quoted, quotedMine: quoted?.ownerID == store.me, partner: partner, highlighted: highlighted == row.id, actions: actions).equatable().padding(.horizontal, 16)
                        .transition(.asymmetric(insertion: .scale(scale: 0.86, anchor: row.message?.ownerID == store.me ? .bottomTrailing : .bottomLeading).combined(with: .opacity), removal: .identity))
                }
                if store.hasNewer { ProgressView().frame(height: 44) }
                if let typing = store.typing { TypingBubble(kind: typing).padding(.top, 7).padding(.horizontal, 16).transition(.asymmetric(insertion: .scale(scale: 0.7, anchor: .bottomLeading).combined(with: .opacity), removal: .opacity.animation(.easeOut(duration: 0.1)))).id("typing") }
            }
            .scrollTargetLayout().padding(.top, 8).padding(.bottom, 6)
            .modifier(ChatRevealShift())
            .animation(settled ? .smooth(duration: 0.3) : nil, value: (store.rows.last?.id ?? "") + (store.typing ?? ""))
        }
        .scrollPosition($position).defaultScrollAnchor(.bottom).defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively).scrollEdgeEffectStyle(.soft, for: .all)
        .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY - $0.contentInsets.bottom > $0.contentSize.height - 170 } action: { _, value in atBottom = value; if value { store.seenNewest() } }
        // The next page is fetched long before the end of the loaded part is reached, so nobody ever waits or jumps.
        .onScrollGeometryChange(for: Edge.self) { $0.visibleRect.minY < 1800 ? .top : $0.visibleRect.maxY > $0.contentSize.height - 1200 ? .bottom : .none } action: { _, value in edge = value }
        .task(id: "\(edge)\(settled)\(store.rows.first?.id ?? "")\(store.rows.last?.id ?? "")") { if settled { if edge == .top { await store.loadOlder() }; if store.hasNewer, edge == .bottom || store.rows.count < 60 { await store.loadNewer() } } }
        // Both: an unsent message of your own stays last while new ones arrive above it.
        .onChange(of: [store.rows.last?.id, store.messages.last?.id]) { _, _ in follow() }
        .overlay { if store.rows.isEmpty { if store.loading { ProgressView() } else { ContentUnavailableView { Label("Schreib den ersten Satz", systemImage: "heart.text.square.fill") } description: { Text("Alles hier bleibt zwischen euch beiden und auf eurem Server.") } } } }
        .overlay(alignment: .bottomTrailing) { if !atBottom, !store.rows.isEmpty { newest.transition(.scale(scale: 0.5).combined(with: .opacity)) } }
        .animation(.spring(duration: 0.3), value: atBottom)
        .task { try? await Task.sleep(for: .milliseconds(500)); settled = true }
    }
    private var newest: some View {
        Button { Task { await store.showNewest(); withAnimation(.spring(duration: 0.4)) { position.scrollTo(edge: .bottom) } } } label: { Image(systemName: "chevron.down").font(.headline).frame(width: 42, height: 42).contentShape(Circle()) }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle())
            .overlay(alignment: .top) { if store.arrivals > 0 { Text("\(store.arrivals)").font(.caption2.weight(.bold)).foregroundStyle(store.theme.ink).padding(.horizontal, 7).padding(.vertical, 2).background(store.theme.tint, in: Capsule()).offset(y: -9).accessibilityHidden(true) } }
            .padding(14).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel("Zu den neuesten Nachrichten").accessibilityIdentifier("chat-newest")
    }
    @ViewBuilder private var pinnedBar: some View {
        if let id = store.pinned.first, let message = store.message(id) {
            HStack(spacing: 10) {
                Button { go(id) } label: { HStack(spacing: 9) { Image(systemName: "pin.fill").font(.caption).foregroundStyle(store.theme.tint).rotationEffect(.degrees(40)); Text(message.payload.effect == "ink" ? "Geheimtinte" : message.payload.summary).font(.footnote.weight(.medium)).lineLimit(1); Spacer(minLength: 0) }.contentShape(Rectangle()) }
                if store.pinned.count > 1 { Button { detailStart = .pinned; details = true } label: { Text("\(store.pinned.count)").font(.caption.weight(.bold)).monospacedDigit().frame(width: 26, height: 22).background(.quaternary, in: Capsule()) }.accessibilityLabel("Alle angehefteten Nachrichten") }
            }.buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 8).glassEffect(.regular, in: Capsule()).padding(.horizontal, 20)
        }
    }
    @ViewBuilder private var legacyNote: some View { if store.legacy { Label("Für Fotos, Reaktionen und Effekte braucht euer Server noch das Update auf 12.1.0.", systemImage: "server.rack").font(.caption.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 9).glassEffect(.regular.tint(.orange.opacity(0.25)), in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal, 20) } }

    // MARK: Behaviour

    #if DEBUG
    /// Opens a screen for pictures, without a finger.
    private func preview() async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let show = arguments.first(where: { $0.hasPrefix("--chat-show=") })?.dropFirst(12) else { return }
        try? await Task.sleep(for: .seconds(1.6))
        switch show {
        case "hold": if let row = store.rows.last(where: { $0.id == "c17" }) { actions.hold(row, CGRect(x: 148, y: 700, width: 238, height: 38)) }
        case "top": position.scrollTo(id: "c2", anchor: .top)
        case "middle": position.scrollTo(id: "c8", anchor: .center)
        case "plus": model.menu = true
        case "details": details = true
        case "look": model.sheet = .look
        case "stickers": model.sheet = .stickers
        case "place": model.sheet = .place
        case "viewer": viewing = pictures.first
        case "info": info = store.message("c17")
        case "forward": forwarding = store.message("c17")
        case "search": searching = true
        case "reply": actions.reply(store.message("c7")!); model.urgent = true; text = "Ja, unbedingt! Ich freu mich so"
        default: if let kind = ChatEffect(rawValue: String(show)) { store.effect = ("x", kind.rawValue) }
        }
    }
    #endif

    private var pictures: [ChatViewerItem] { store.rows.compactMap { $0.outgoing == nil ? $0.message : nil }.flatMap { message in message.deleted ? [] : message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
    private func follow() {
        guard settled else { return }
        // At the bottom the list grows upwards by itself; a second scroll would only fight with it.
        if !atBottom, store.rows.last?.message?.ownerID == store.me { withAnimation(.smooth(duration: 0.3)) { position.scrollTo(edge: .bottom) } }
        if atBottom || store.rows.last?.message?.ownerID == store.me { store.seenNewest() }
        Task { await store.readThrough() }
    }
    private func go(_ id: String) {
        Task {
            guard await store.bring(id) else { say("Nachricht ist nicht mehr da"); return }
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.spring(duration: 0.5)) { position.scrollTo(id: id, anchor: .center) }
            try? await Task.sleep(for: .milliseconds(250)); withAnimation { highlighted = id }
            try? await Task.sleep(for: .seconds(1.4)); withAnimation(.easeOut(duration: 0.6)) { if highlighted == id { highlighted = nil } }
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
        actions.replay = { message in if let name = message.payload.effect { store.effect = (message.id + UUID().uuidString, name) } }
        actions.failed = { failed = $0 }
    }
    private func perform(_ action: ChatFocusView.Action, _ message: ChatMessage) {
        switch action {
        case .reply: actions.reply(message)
        case .effect: actions.reply(message); model.withEffect = true
        case .copy: UIPasteboard.general.string = message.payload.words.isEmpty ? message.payload.transcript ?? "" : message.payload.words; say("Kopiert")
        case .select: selecting = message
        case .edit: model.reply = nil; model.editing = message; text = message.payload.words; focused = true
        case .delete: deleting = message
        case .forward: forwarding = message
        case .pin: Task { await store.pin(message, message.pinnedAt == nil) }
        case .info: info = message
        case .share: forwarding = message
        case .save: Task { do { for item in message.payload.items where item.visual { try await ChatSaver.photos(item, api: app.api) }; Haptics.success(); say("In Fotos gesichert") } catch { store.error = error.localizedDescription } }
        }
    }
    private func send(_ effect: ChatEffect?) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let message = model.editing {
            Task { if words == message.payload.words { model.editing = nil; text = "" } else if await store.edit(message, text: words) { model.editing = nil; text = "" } }
            return
        }
        var payload = ChatPayload(); payload.text = words.isEmpty ? nil : words; payload.replyTo = model.reply?.id; payload.effect = effect?.rawValue; payload.notificationPriority = model.urgent ? "urgent" : nil
        let drafts = model.drafts, compact = model.compact
        if store.legacy, !drafts.isEmpty { model.note = "Anhänge brauchen das neue Server-Update 12.1.0."; return }
        text = ""; withAnimation(.spring(duration: 0.3)) { model.clear() }
        if closeKeyboardAfterSend { focused = false }
        Haptics.impact(.light)
        guard compact else { store.send(payload, drafts: drafts); return }
        model.preparing += 1
        Task { var smaller: [ChatDraft] = []; for draft in drafts { smaller.append(await draft.compacted()) }; model.preparing -= 1; store.send(payload, drafts: smaller) }
    }
}
private struct ChatRevealShift: ViewModifier { func body(content: Content) -> some View { content.offset(x: ChatReveal.shared.offset) } }
extension ChatDraft {
    /// Smaller only when it really saves space; the original stays in Photos.
    func compacted() async -> ChatDraft {
        guard kind == .image || kind == .video, let result = try? await MomentPreparation.compact(SelectedMedia(files: [file], mimeTypes: [mime], kind: kind.rawValue, capturedAt: .now, poster: thumb)), let smaller = result.files.first, smaller != file else { return self }
        var copy = self; copy.file = smaller; copy.mime = result.mimeTypes.first ?? mime; copy.name = (name as NSString).deletingPathExtension + "." + smaller.pathExtension; if kind == .image, let size = ChatDrafts.measure(smaller) { copy.width = size.width; copy.height = size.height }; return copy
    }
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
    let pictures: [ChatViewerItem]
    let done: (String) -> Void
    func body(content: Content) -> some View {
        content
            .sheet(item: $model.sheet) { sheet in
                switch sheet {
                case .photos: ChatPhotoPicker { results in model.sheet = nil; model.add(results) }.ignoresSafeArea()
                case .camera: MomentCameraView { result in model.sheet = nil; switch result { case .success(let media): model.add(media); case .failure(let error): if !(error is CancellationError) { model.note = error.localizedDescription } } }.ignoresSafeArea()
                case .place: ChatPlacePicker { place in var payload = ChatPayload(); payload.place = place; payload.replyTo = model.reply?.id; model.reply = nil; ChatStore.shared.send(payload) }
                case .stickers: ChatStickerSheet { payload, drafts in var payload = payload; payload.replyTo = model.reply?.id; model.reply = nil; ChatStore.shared.send(payload, drafts: drafts) }
                case .voice: VoiceComposerView()
                case .plan: PlannerEditor(initial: nil, initialDate: .now, onSaved: { record in var payload = ChatPayload(); payload.text = "Ein gemeinsamer Plan: " + (record.payload.title ?? "Unsere Zeit"); payload.referenceID = record.id; ChatStore.shared.send(payload) })
                case .look: NavigationStack { ChatLookView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { model.sheet = nil } } } }
                }
            }
            .fullScreenCover(item: $viewing) { item in ChatViewer(items: pictures.contains(item) ? pictures : [item], selection: item.id) }
            .sheet(item: $document) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
            .sheet(item: $info) { ChatInfoSheet(message: $0, partner: partner) }
            .sheet(item: $selecting) { ChatSelectSheet(text: $0.payload.words) }
            .sheet(item: $forwarding) { ChatForwardSheet(message: $0, done: done) }
    }
}
