import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Everything that belongs to the message being written.
@MainActor @Observable final class ChatDraftModel {
    var drafts: [ChatDraft] = []
    /// Something from another app is held over the text field or the conversation.
    var hovering = false
    var preparing = 0
    var reply: ChatMessage?
    var editing: ChatMessage?
    var urgent = false
    /// The question before something is sent into a quiet time.
    var asking: Ask?
    /// "Mit Effekt antworten": the send button first asks for the effect.
    var withEffect = false
    /// The colour of the next message only.
    var color: String?
    /// The look of an effect of one's own that goes along.
    var custom: CustomEffect?
    /// No sound, no vibration, no lit display over there.
    var silent = false
    var time: ChatPlanTime?
    var surprise: SurpriseWish?
    struct SurpriseWish: Identifiable { let id = UUID(); var words = ""; var color: String?; var moment: Date? }
    private(set) var dictating = false
    @ObservationIgnored private var dictation: Task<Void, Never>?
    /// One dictation at a time. Only the newest may still write something.
    func dictate(_ work: @escaping () async -> Void) {
        dictation?.cancel(); dictating = true
        dictation = Task { await work(); if !Task.isCancelled { dictating = false; dictation = nil } }
    }
    func stopDictating() { dictation?.cancel(); dictation = nil; dictating = false }
    /// Smaller pictures and videos are the rule. The button beside them sends the original for once.
    var compact = ChatShrink.on
    /// The pictures of this message are protected: "once" or "always".
    var guarding: String?
    static func guardable(_ draft: ChatDraft) -> Bool { [.image, .live, .video].contains(draft.kind) }
    var sheet: Sheet?
    var note: String?
    var menu = false
    var importing = false
    enum Sheet: String, Identifiable { case photos, camera, place, stickers, voice, plan, look, wish; var id: String { rawValue } }

    func add(_ results: [PHPickerResult]) {
        for result in results { preparing += 1; Task { if let draft = await ChatPhotoPicker.load(result) { withAnimation(.spring(duration: 0.3)) { drafts.append(draft) } } else { note = "Ein Bild konnte nicht geladen werden." }; preparing -= 1 } }
    }
    func add(files: [URL]) { for file in files { preparing += 1; Task { if let draft = await ChatDrafts.file(file) { withAnimation { drafts.append(draft) } } else { note = "„\(file.lastPathComponent)“ konnte nicht gelesen werden." }; preparing -= 1 } } }
    func add(_ media: SelectedMedia) {
        guard let file = media.files.first else { return }
        preparing += 1
        Task { let draft = media.kind == "video" ? await ChatDrafts.video(file) : ChatDrafts.image(file, kind: media.kind == "live" && media.files.count > 1 ? .live : .image, video: media.kind == "live" ? media.files.last : nil); withAnimation { drafts.append(draft) }; preparing -= 1 }
    }
    func clear() { drafts = []; guarding = nil; reply = nil; editing = nil; urgent = false; compact = ChatShrink.on; withEffect = false; color = nil; custom = nil; silent = false; time = nil }
}

struct ChatComposer: View {
    @Bindable var model: ChatDraftModel
    private var written: DraftText { .shared }
    private var text: String { written.text }
    @Binding var focused: Bool
    let theme: ChatTheme
    let partner: String
    let send: (ChatEffect?) -> Void
    @State private var effects = false
    @State private var cropping: ChatDraft?
    @State private var voice = ChatVoiceModel()
    @Environment(AppState.self) private var app
    @AppStorage("rjlove.keyboard-dismiss-after-send") private var closeKeyboardAfterSend = false
    private var recording: Bool { voice.active }
    /// Words are selected: only then there is more to see than a simple field.
    private var choosing: Bool { focused && !recording && !written.selection.isEmpty && ChatStore.shared.formats }
    private var hush: ChatHush? { ChatHush.of(app.partner?.presence) }
    private func add(_ words: String) { written.append(words) }
    private var ready: Bool { model.preparing == 0 && !model.dictating && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.drafts.isEmpty) && text.count <= 4000 }

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 9) {
                // While recording the plus is a big bin, in every phase at the same place.
                Button { if recording { voice.cancel() } else { togglePlus() } } label: {
                    ZStack {
                        Image(systemName: "plus").font(.title3.weight(.medium)).rotationEffect(.degrees(model.menu ? 45 : 0)).opacity(recording ? 0 : 1).scaleEffect(recording ? 0.4 : 1)
                        Image(systemName: "trash.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(voice.discarding ? AnyShapeStyle(.white) : AnyShapeStyle(.red)).opacity(recording ? 1 : 0).scaleEffect(recording ? 1 : 0.4)
                    }.frame(width: 40, height: 40).background { Circle().fill(.red).opacity(voice.discarding ? 1 : 0) }.contentShape(Rectangle().inset(by: recording ? -10 : 0))
                }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).scaleEffect(voice.discarding ? 1.25 : 1).accessibilityLabel(recording ? "Aufnahme verwerfen" : model.menu ? "Auswahl schließen" : "Nachricht hinzufügen").accessibilityIdentifier("chat-plus").disabled(!recording && model.editing != nil).zIndex(1)
                VStack(spacing: 0) {
                    if let message = model.editing { banner("Nachricht bearbeiten", message.payload.summary, "pencil") { model.editing = nil; written.clear() } }
                    else if let message = model.reply { banner((model.withEffect ? "Effekt für " : "Antwort an ") + (message.ownerID == ChatStore.shared.me ? "dich selbst" : partner), message.payload.summary, model.withEffect ? "sparkles" : "arrowshape.turn.up.left.fill") { model.reply = nil; model.withEffect = false } }
                    if let hush, model.editing == nil { ChatHushBanner(hush: hush, partner: partner, urgent: $model.urgent) }
                    else if model.urgent { banner("Wichtig", "Kommt auch bei Fokus und Ruhe an", "exclamationmark.bubble.fill", .orange) { model.urgent = false } }
                    if !model.drafts.isEmpty || model.preparing > 0 { tray }
                    // The field stays underneath: the keyboard remains open and nothing jumps.
                    // Covered instead of switched off: a field that takes no touches closes the keyboard.
                    // One group: text, cursor, buttons and glass follow the keyboard as a single piece.
                    field.geometryGroup().opacity(recording ? 0.015 : 1).accessibilityHidden(recording).overlay { if recording { Color.clear.contentShape(Rectangle()).onTapGesture {} } }.overlay(alignment: .bottom) { if recording { ChatVoiceBar(model: voice, theme: theme).transition(.opacity) } }
                    if choosing { FormatBar(theme: theme).transition(.move(edge: .bottom).combined(with: .opacity)) }
                }.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        // Always there and only hidden: a button that is just being put back misses the next finger.
                        ChatMicButton(model: voice, theme: theme).scaleEffect(micVisible ? 1 : 0.3).opacity(micVisible ? 1 : 0).allowsHitTesting(micVisible).accessibilityHidden(!micVisible)
                    }
            }
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
        .animation(.spring(duration: 0.32, bounce: 0.15), value: model.reply?.id).animation(.spring(duration: 0.32, bounce: 0.15), value: model.editing?.id).animation(.spring(duration: 0.3), value: model.urgent).animation(.spring(duration: 0.3, bounce: 0.1), value: choosing).animation(.spring(duration: 0.35, bounce: 0.1), value: hush).animation(.spring(duration: 0.28, bounce: 0.3), value: micVisible)
        .fileImporter(isPresented: $model.importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { if case .success(let files) = $0 { model.add(files: files) } }
        .fullScreenCover(isPresented: $effects) { picker }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .init("rj-preview-paint"))) { _ in effects = true }
        #endif
        .fullScreenCover(item: $cropping) { draft in CropView(file: draft.original ?? draft.file, note: draft.kind == .live ? "Ein zugeschnittenes Live Photo wird zu einem normalen Foto." : nil) { cut(draft, $0) } }
        .onChange(of: text) { _, value in
            if value.isEmpty { ChatStore.shared.stopTyping() } else { ChatStore.shared.type() }
        }
        .onChange(of: focused) { _, on in if on { withAnimation { model.menu = false } } }
        .task { if SpeechEngine.chosen == .device { await LocalSpeech.shared.refresh() } }
        .onAppear { ChatVoiceModel.ready(); voice.failed = { model.note = $0 }; voice.send = { sendVoice($0) }; voice.prepared = { prepare($0) }; voice.dictated = { write($0) } }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .init("rj-perf-plus"))) { _ in togglePlus() }
        .onReceive(NotificationCenter.default.publisher(for: .init("rj-perf-mic"))) { if $0.object as? String == "press" { voice.press() } else { voice.release() } }
        #endif
        // Asked for by the widget on the Home Screen.
        .task(id: app.chatStart) {
            guard let wish = app.chatStart else { return }
            Task { try? await Task.sleep(for: .milliseconds(450)); app.chatStart = nil; if wish == "record" { voice.handsFree() } else { focused = true } }
        }
        .onDisappear { if voice.playing { voice.togglePlay() } else { voice.listen() } }
    }

    private var picker: some View {
        ChatEffectPicker(text: text, theme: theme, attachment: model.drafts.first, wantsEffect: model.withEffect, start: ChatSendWish(silent: model.silent)) { wish in
            effects = false; model.color = wish.color; model.custom = wish.custom; model.silent = wish.silent; model.time = wish.time; send(wish.effect)
        } surprise: { wish in
            effects = false
            Task { try? await Task.sleep(for: .milliseconds(450)); model.surprise = .init(words: text, color: wish.color, moment: wish.time?.date) }
        }
    }
    private func togglePlus() { withAnimation(.spring(duration: 0.38, bounce: 0.22)) { model.menu.toggle() }; if model.menu { focused = false }; Haptics.impact(.light) }
    private var field: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ChatInput(text: text, spans: written.spans, focused: $focused, placeholder: model.dictating ? "Wird zu Text …" : model.drafts.isEmpty ? (hush != nil && !model.urgent && model.editing == nil ? "Stille Nachricht" : "Nachricht") : "Etwas dazu schreiben", tint: theme.tint, received: { model.drafts.append($0) }, dropped: { model.take($0, words: add) }, hovering: { model.hovering = $0 }).transaction { $0.animation = nil }.padding(.leading, 9)
            if focused, text.isEmpty { Button { focused = false } label: { Image(systemName: "keyboard.chevron.compact.down").font(.subheadline).foregroundStyle(.secondary).frame(width: 34, height: 40) }.buttonStyle(.plain).accessibilityLabel("Tastatur schließen").accessibilityIdentifier("chat-dismiss-keyboard").transition(.opacity) }
            if model.dictating {
                // Words that are still on their way belong to this message, so sending waits for them. A touch gives up on them.
                Button { model.stopDictating() } label: { ProgressView().frame(width: 36, height: 40).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Wird in Text umgewandelt. Tippen zum Abbrechen").accessibilityIdentifier("chat-dictating")
            }
            else if app.features?.speechReady == true || SpeechEngine.chosen == .device && LocalSpeech.shared.state == .ready { Button { voice.handsFree(dictating: true) } label: { Image(systemName: "text.bubble").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary).frame(width: 36, height: 40).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Diktieren").accessibilityIdentifier("chat-dictate").transition(.opacity) }
            if ready || model.editing != nil {
                Image(systemName: model.editing != nil ? "checkmark" : model.withEffect ? "sparkles" : "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink).frame(width: 32, height: 32).background(theme.gradient, in: Circle()).opacity(ready ? 1 : 0.4)
                    .padding(4).contentShape(Circle())
                    .gesture(LongPressGesture(minimumDuration: 0.35).onEnded { _ in if ready, model.editing == nil { Haptics.impact(.medium); focused = false; effects = true } }.exclusively(before: TapGesture().onEnded { if ready { if model.withEffect, model.editing == nil { focused = false; effects = true } else { send(nil) } } }))
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
                    .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel("Nachricht senden").accessibilityHint("Gedrückt halten für Still, Planen, Überraschung, Farben und Effekte").accessibilityAction { if ready { send(nil) } }.accessibilityAction(named: "Mit Effekt senden") { effects = true }
            } else if model.preparing > 0 { ProgressView().frame(width: 40, height: 40) }
            else { Color.clear.frame(width: 40, height: 40) }  // the microphone lies above
        }.animation(.spring(duration: 0.28, bounce: 0.3), value: ready).frame(minHeight: 40)
    }
    private func banner(_ title: String, _ detail: String, _ symbol: String, _ tint: Color? = nil, close: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(tint ?? theme.tint)
            VStack(alignment: .leading, spacing: 0) { Text(title).font(.caption.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Spacer(minLength: 0)
            Button(action: close) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 30, height: 30) }.buttonStyle(.plain).accessibilityLabel("Entfernen")
        }.padding(.leading, 14).padding(.trailing, 6).padding(.top, 6).transition(.move(edge: .bottom).combined(with: .opacity))
    }
    private var tray: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(model.drafts) { draft in
                        ZStack {
                            if draft.kind == .sticker, let image = UIImage(contentsOfFile: draft.file.path) { Image(uiImage: image).resizable().scaledToFit().frame(width: 92, height: 92) }
                            else if let image = draft.thumb.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFill().frame(width: 92 * min(1.5, max(0.7, (draft.width ?? 1) / max(1, draft.height ?? 1))), height: 92).clipped() }
                            else { VStack(spacing: 6) { Image(systemName: draft.kind == .audio ? (draft.waveform == nil ? "music.note" : "waveform") : "doc.fill").font(.title2); Text(draft.name).font(.caption2).lineLimit(2).multilineTextAlignment(.center) }.padding(7).frame(width: 104, height: 92).background(.quaternary) }
                            if draft.kind == .video { Image(systemName: "play.fill").foregroundStyle(.white).padding(9).background(.black.opacity(0.4), in: Circle()) }
                        }.clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(alignment: .bottomLeading) { if draft.kind == .image || draft.kind == .live { Image(systemName: "crop").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 24, height: 24).background(.black.opacity(0.55), in: Circle()).padding(5).allowsHitTesting(false) } }
                            .contentShape(Rectangle()).onTapGesture { if draft.kind == .image || draft.kind == .live { cropping = draft } }
                            .accessibilityAction(named: "Zuschneiden") { if draft.kind == .image || draft.kind == .live { cropping = draft } }.accessibilityIdentifier("chat-draft")
                            .overlay(alignment: .topTrailing) { Button { withAnimation(.spring(duration: 0.3)) { model.drafts.removeAll { $0.id == draft.id } } } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: Circle()).padding(5) }.buttonStyle(.plain).accessibilityLabel("Anhang entfernen") }
                    }
                    if model.preparing > 0 { ProgressView().frame(width: 60, height: 92) }
                }.padding(.horizontal, 9).padding(.top, 9)
            }.scrollIndicators(.hidden)
            HStack(spacing: 6) {
            if model.drafts.contains(where: ChatDraftModel.guardable), ChatStore.shared.guards {
                Menu {
                    Picker("Schutz", selection: $model.guarding.animation(.spring(duration: 0.3))) {
                        Label("Normal senden", systemImage: "photo").tag(String?.none)
                        Label("Einmal ansehen", systemImage: "1.circle").tag(String?.some("once"))
                        Label("Immer ansehen, aber geschützt", systemImage: "lock.fill").tag(String?.some("always"))
                    }
                } label: { Label(model.guarding == "once" ? "Einmal ansehen" : model.guarding == "always" ? "Geschützt" : "Schützen", systemImage: model.guarding == "once" ? "1.circle.fill" : model.guarding == nil ? "lock.open" : "lock.fill").font(.caption2.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6).foregroundStyle(model.guarding == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(theme.ink)).background { Capsule().fill(model.guarding == nil ? AnyShapeStyle(.quaternary) : AnyShapeStyle(theme.gradient)) } }
                    .padding(.leading, 9).padding(.top, 3).accessibilityIdentifier("chat-guard")
            }
            if model.drafts.contains(where: { $0.kind == .image || $0.kind == .video }) {
                Button { model.compact.toggle(); Haptics.selection() } label: { Label(model.compact ? "Platzsparend" : "Originalqualität", systemImage: model.compact ? "arrow.down.right.and.arrow.up.left" : "checkmark.seal.fill").font(.caption2.weight(.semibold)) }.tint(.secondary).padding(.leading, 6).padding(.top, 3)
            }
            }
        }
    }

    /// The cut picture takes the place of the old one. The original stays until it is sent, so everything can be changed again.
    private func cut(_ draft: ChatDraft, _ choice: CropChoice) {
        let original = draft.original ?? draft.file
        guard !choice.changesNothing || draft.original != nil else { return }
        model.preparing += 1
        Task {
            defer { model.preparing -= 1 }
            let file: URL? = choice.changesNothing ? original : await Task.detached { () -> URL? in ImageCropper.cut(original, choice).flatMap { ImageCropper.save($0, like: original) } }.value
            guard let file else { model.note = "Das Bild ließ sich nicht zuschneiden."; return }
            var next = await Task.detached { ChatDrafts.image(file) }.value; next.original = choice.changesNothing ? nil : original
            if let index = model.drafts.firstIndex(where: { $0.id == draft.id }) { withAnimation(.spring(duration: 0.3)) { model.drafts[index] = next } }
        }
    }

    // MARK: Voice

    private var micVisible: Bool { voice.phase == .holding || (voice.phase == .idle && !ready && model.editing == nil && model.preparing == 0) }
    /// Dictated words are added to what is already there and can be changed before sending.
    private func write(_ clip: ChatVoiceModel.Clip) {
        let edited = model.editing?.id, model = model, app = app
        model.dictate {
            defer { try? FileManager.default.removeItem(at: clip.file) }
            do {
                let words = SpeechEngine.chosen == .device ? try await LocalSpeech.shared.words(of: clip.file) : try await app.api.dictate(clip.file)
                guard !Task.isCancelled else { return }
                guard !words.isEmpty else { model.note = "Es wurden keine Worte erkannt."; return }
                // An edit that was begun meanwhile keeps its own words.
                guard model.editing?.id == edited else { model.note = "Das Diktat ist fertig, aber du bearbeitest gerade etwas anderes:\n„" + words + "“"; return }
                // Always behind what stands there now, never instead of it and never with something older.
                if !DraftText.shared.append(words) { model.note = "Mehr als 4000 Zeichen passen nicht in eine Nachricht. Das Ende des Diktats fehlt." }
                focused = true
            } catch { if !Task.isCancelled { model.note = error.localizedDescription } }
        }
    }
    /// The send button was held: the recording lies above the field and the choice opens.
    private func prepare(_ clip: ChatVoiceModel.Clip, choosing: Bool = true) {
        withAnimation(.spring(duration: 0.3)) { model.drafts.append(ChatDraft(kind: .audio, file: clip.file, mime: "audio/mp4", name: "Sprachnachricht.m4a", duration: clip.seconds, waveform: clip.wave)) }
        guard choosing else { return }
        Haptics.impact(.medium); focused = false; Task { try? await Task.sleep(for: .milliseconds(250)); effects = true }
    }
    private func sendVoice(_ clip: ChatVoiceModel.Clip) {
        model.gate(app.partner?.presence) { prepare(clip, choosing: false) } send: { deliver(clip) }
    }
    private func deliver(_ clip: ChatVoiceModel.Clip) {
        var payload = ChatPayload(); payload.answer(model.reply); payload.notificationPriority = model.urgent ? "urgent" : nil; model.reply = nil; model.urgent = false
        ChatStore.shared.send(payload, drafts: [ChatDraft(kind: .audio, file: clip.file, mime: "audio/mp4", name: "Sprachnachricht.m4a", duration: clip.seconds, waveform: clip.wave)])
    }
}

/// The plus: everything that can go into the message, and below it everything the two can start together.
struct ChatPlusMenu: View {
    @Bindable var model: ChatDraftModel
    let theme: ChatTheme
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("rjlove.keyboard-dismiss-after-send") private var closeKeyboardAfterSend = false
    private struct Item: Identifiable { let id: String; let symbol: String; let color: Color; let act: () -> Void }
    private var attach: [Item] { [
        Item(id: "Fotos & Videos", symbol: "photo.on.rectangle.angled", color: Color(chatRGB: 0xE8315F)) { model.sheet = .photos },
        Item(id: "Kamera", symbol: "camera.fill", color: Color(chatRGB: 0x5E6472)) { model.sheet = .camera },
        Item(id: "Dateien", symbol: "folder.fill", color: Color(chatRGB: 0x2F7DE8)) { model.importing = true },
        Item(id: "Standort", symbol: "location.fill", color: Color(chatRGB: 0x25A562)) { model.sheet = .place },
        Item(id: "Sticker", symbol: "face.smiling.inverse", color: Color(chatRGB: 0xF08A24)) { model.sheet = .stickers },
        Item(id: "Süße Stimme", symbol: "heart.fill", color: Color(chatRGB: 0xD13C8A)) { model.sheet = .voice },
        Item(id: "Termin", symbol: "alarm.fill", color: Color(chatRGB: 0x7B4FE0)) { model.sheet = .plan },
        Item(id: "Aussehen", symbol: "paintpalette.fill", color: Color(chatRGB: 0x1C9DB0)) { model.sheet = .look }] }
    private func surprise() { if app.features?.surprisesEnabled == true { model.surprise = .init() } else { model.note = "Überraschungen brauchen das neue Server-Update 13.3.0." } }
    private var together: [Item] { [
        Item(id: "Furz", symbol: "wind", color: LovePalette.violet) { app.open(.recordFart) },
        Item(id: "Herz", symbol: "heart.fill", color: LovePalette.pink) { Task { await app.sendThought() } },
        Item(id: "Funk", symbol: "antenna.radiowaves.left.and.right", color: LovePalette.coral) { app.open(.walkie) },
        Item(id: "Malen", symbol: "paintbrush.pointed.fill", color: LovePalette.pink) { app.open(.loveNotes) },
        Item(id: "Moment", symbol: "sparkles", color: LovePalette.blue) { app.open(.captureMoment) },
        Item(id: "Fotowunsch", symbol: "camera.on.rectangle.fill", color: LovePalette.blue) { model.sheet = .wish },
        Item(id: "Frage", symbol: "questionmark.bubble.fill", color: LovePalette.violet) { app.open(.question) },
        Item(id: "Drop-Poop", symbol: "toilet.fill", color: LovePalette.coral) { app.open(.logPoop) },
        Item(id: "KI-Chat", symbol: "wand.and.sparkles", color: LovePalette.violet) { app.open(.aiChat) },
        Item(id: "Zu dritt", symbol: "person.3.fill", color: LovePalette.pink) { app.open(.groupChat) },
        Item(id: "Wecken", symbol: "sunrise.fill", color: LovePalette.coral) { app.open(.wake) },
        Item(id: "Überraschung", symbol: "gift.fill", color: LovePalette.pink) { surprise() },
        Item(id: "Geplant", symbol: "calendar.badge.clock", color: LovePalette.blue) { app.open(.plans) },
        Item(id: "Alles", symbol: "square.grid.2x2.fill", color: Color(chatRGB: 0x5E6472)) { app.open(.partner) }] }
    var body: some View {
        // As tall as its content, but never taller than the room between header and field. What does not fit can be scrolled.
        ScrollView { content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0; Self.known = $0 } }
            .scrollBounceBehavior(.basedOnSize).scrollIndicatorsFlash(onAppear: true).accessibilityIdentifier("plus-menu")
            .frame(maxWidth: 420, maxHeight: tall).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous)).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
    /// The height from last time, so the menu opens in its final size without a jump.
    private static var known: CGFloat = 690
    @State private var tall = ChatPlusMenu.known
    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            grid(attach); Divider()
            Text("Für euch zwei").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            grid(together); Divider()
            VStack(spacing: 6) {
                Toggle(isOn: $model.urgent) { Label("Wichtig, trotz Fokus", systemImage: "exclamationmark.bubble.fill").font(.subheadline) }.tint(.orange)
                Toggle(isOn: $closeKeyboardAfterSend) { Label("Tastatur danach zu", systemImage: "keyboard.chevron.compact.down").font(.subheadline) }.tint(theme.tint)
            }
        }.padding(18)
    }
    private func grid(_ items: [Item]) -> some View {
        EvenGrid(items: items, columns: typeSize.isAccessibilitySize ? 2 : 4, spacing: 4, rowSpacing: 13) { item in
                Button { withAnimation(.spring(duration: 0.28)) { model.menu = false }; item.act() } label: {
                    VStack(spacing: 5) { Image(systemName: item.symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).frame(width: 48, height: 48).background(item.color.gradient, in: Circle()); Text(item.id).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75) }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.lovePress).accessibilityIdentifier("plus-" + item.id)
        }
    }
}
