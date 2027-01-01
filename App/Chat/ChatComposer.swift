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
    /// No sound, no vibration, no lit display over there.
    var silent = false
    var time: ChatPlanTime?
    var surprise: SurpriseWish?
    struct SurpriseWish: Identifiable { let id = UUID(); var words = ""; var color: String?; var moment: Date? }
    var dictating = false
    /// Smaller pictures and videos are the rule. The button beside them sends the original for once.
    var compact = ChatShrink.on
    /// The pictures of this message are protected: "once" or "always".
    var guarding: String?
    static func guardable(_ draft: ChatDraft) -> Bool { [.image, .live, .video].contains(draft.kind) }
    var sheet: Sheet?
    var note: String?
    var menu = false
    var importing = false
    enum Sheet: String, Identifiable { case photos, camera, place, stickers, voice, plan, look; var id: String { rawValue } }

    func add(_ results: [PHPickerResult]) {
        for result in results { preparing += 1; Task { if let draft = await ChatPhotoPicker.load(result) { withAnimation(.spring(duration: 0.3)) { drafts.append(draft) } } else { note = "Ein Bild konnte nicht geladen werden." }; preparing -= 1 } }
    }
    func add(files: [URL]) { for file in files { preparing += 1; Task { if let draft = await ChatDrafts.file(file) { withAnimation { drafts.append(draft) } } else { note = "„\(file.lastPathComponent)“ konnte nicht gelesen werden." }; preparing -= 1 } } }
    func add(_ media: SelectedMedia) {
        guard let file = media.files.first else { return }
        preparing += 1
        Task { let draft = media.kind == "video" ? await ChatDrafts.video(file) : ChatDrafts.image(file, kind: media.kind == "live" && media.files.count > 1 ? .live : .image, video: media.kind == "live" ? media.files.last : nil); withAnimation { drafts.append(draft) }; preparing -= 1 }
    }
    func clear() { drafts = []; guarding = nil; reply = nil; editing = nil; urgent = false; compact = ChatShrink.on; withEffect = false; color = nil; silent = false; time = nil }
}

struct ChatComposer: View {
    @Bindable var model: ChatDraftModel
    static let draftKey: String = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return "rjlove.preview-chat-draft" }
        #endif
        return "rjlove.chat-draft"
    }()
    @AppStorage(ChatComposer.draftKey) private var text = ""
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
    private var hush: ChatHush? { ChatHush.of(app.partner?.presence) }
    private func add(_ words: String) { text += (text.isEmpty || text.hasSuffix(" ") || text.hasSuffix("\n") ? "" : " ") + words }
    private var ready: Bool { model.preparing == 0 && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.drafts.isEmpty) && text.count <= 4000 }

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
                    if let message = model.editing { banner("Nachricht bearbeiten", message.payload.summary, "pencil") { model.editing = nil; text = "" } }
                    else if let message = model.reply { banner((model.withEffect ? "Effekt für " : "Antwort an ") + (message.ownerID == ChatStore.shared.me ? "dich selbst" : partner), message.payload.summary, model.withEffect ? "sparkles" : "arrowshape.turn.up.left.fill") { model.reply = nil; model.withEffect = false } }
                    if let hush, model.editing == nil { ChatHushBanner(hush: hush, partner: partner, urgent: $model.urgent) }
                    else if model.urgent { banner("Wichtig", "Kommt auch bei Fokus und Ruhe an", "exclamationmark.bubble.fill", .orange) { model.urgent = false } }
                    if !model.drafts.isEmpty || model.preparing > 0 { tray }
                    // The field stays underneath: the keyboard remains open and nothing jumps.
                    // Covered instead of switched off: a field that takes no touches closes the keyboard.
                    // One group: text, cursor, buttons and glass follow the keyboard as a single piece.
                    field.geometryGroup().opacity(recording ? 0.015 : 1).accessibilityHidden(recording).overlay { if recording { Color.clear.contentShape(Rectangle()).onTapGesture {} } }.overlay(alignment: .bottom) { if recording { ChatVoiceBar(model: voice, theme: theme).transition(.opacity) } }
                }.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        // Always there and only hidden: a button that is just being put back misses the next finger.
                        ChatMicButton(model: voice, theme: theme).scaleEffect(micVisible ? 1 : 0.3).opacity(micVisible ? 1 : 0).allowsHitTesting(micVisible).accessibilityHidden(!micVisible)
                    }
            }
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
        .animation(.spring(duration: 0.32, bounce: 0.15), value: model.reply?.id).animation(.spring(duration: 0.32, bounce: 0.15), value: model.editing?.id).animation(.spring(duration: 0.3), value: model.urgent).animation(.spring(duration: 0.35, bounce: 0.1), value: hush).animation(.spring(duration: 0.28, bounce: 0.3), value: micVisible)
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
            effects = false; model.color = wish.color; model.silent = wish.silent; model.time = wish.time; send(wish.effect)
        } surprise: { wish in
            effects = false
            Task { try? await Task.sleep(for: .milliseconds(450)); model.surprise = .init(words: text, color: wish.color, moment: wish.time?.date) }
        }
    }
    private func togglePlus() { withAnimation(.spring(duration: 0.38, bounce: 0.22)) { model.menu.toggle() }; if model.menu { focused = false }; Haptics.impact(.light) }
    private var field: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ChatInput(text: $text, focused: $focused, placeholder: model.dictating ? "Wird zu Text …" : model.drafts.isEmpty ? (hush != nil && !model.urgent && model.editing == nil ? "Stille Nachricht" : "Nachricht") : "Etwas dazu schreiben", tint: theme.tint, received: { model.drafts.append($0) }, dropped: { model.take($0, words: add) }, hovering: { model.hovering = $0 }).transaction { $0.animation = nil }.padding(.leading, 9)
            if focused, text.isEmpty { Button { focused = false } label: { Image(systemName: "keyboard.chevron.compact.down").font(.subheadline).foregroundStyle(.secondary).frame(width: 34, height: 40) }.buttonStyle(.plain).accessibilityLabel("Tastatur schließen").accessibilityIdentifier("chat-dismiss-keyboard").transition(.opacity) }
            if model.dictating { ProgressView().frame(width: 36, height: 40).accessibilityLabel("Wird in Text umgewandelt") }
            else if app.features?.speechReady == true || SpeechEngine.chosen == .device && LocalSpeech.shared.state == .ready, text.isEmpty, model.editing == nil { Button { voice.handsFree(dictating: true) } label: { Image(systemName: "text.bubble").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary).frame(width: 36, height: 40).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Diktieren").accessibilityIdentifier("chat-dictate").transition(.opacity) }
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
        model.dictating = true
        let edited = model.editing?.id
        Task {
            defer { model.dictating = false; try? FileManager.default.removeItem(at: clip.file) }
            do {
                let words = SpeechEngine.chosen == .device ? try await LocalSpeech.shared.words(of: clip.file) : try await app.api.dictate(clip.file)
                guard !words.isEmpty else { model.note = "Es wurden keine Worte erkannt."; return }
                // An edit that was begun meanwhile keeps its own words.
                guard model.editing?.id == edited else { model.note = "Das Diktat ist fertig, aber du bearbeitest gerade etwas anderes:\n„" + words + "“"; return }
                text = String([text.trimmingCharacters(in: .whitespacesAndNewlines), words].filter { !$0.isEmpty }.joined(separator: " ").prefix(4000)); focused = true
            } catch { model.note = error.localizedDescription }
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
        Item(id: "Fotowunsch", symbol: "camera.on.rectangle.fill", color: LovePalette.blue) { app.open(.instant) },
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

/// Everything the held send button can add. All of it goes together, and nothing of it has to be chosen.
struct ChatSendWish: Equatable { var effect: ChatEffect?; var color: String?; var silent = false; var time: ChatPlanTime? }

/// "Mit Effekt senden": every effect can be tried before it goes out.
struct ChatEffectPicker: View {
    let text: String
    let theme: ChatTheme
    let attachment: ChatDraft?
    let send: (ChatSendWish) -> Void
    let surprise: (ChatSendWish) -> Void
    /// Only colour and effect are chosen, nothing is sent.
    let choosing: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var silent: Bool
    @State private var time: ChatPlanTime?
    @State private var planning = false
    @State private var choice: ChatEffect?
    @State private var color: String?
    @State private var own = Color(chatRGB: 0xFF5A8A)
    @State private var group: Int
    @State private var arrival = 1
    @State private var playing: UUID?
    private let paints = ChatStore.shared.colors
    private let groups = [("Blase", ChatEffect.bubble), ("Bildschirm", ChatEffect.screen), ("Für uns", ChatEffect.love)].map { ($0.0, ChatStore.shared.topics ? $0.1 : $0.1.filter { !ChatEffect.fresh.contains($0) }) }
    init(text: String, theme: ChatTheme, attachment: ChatDraft?, wantsEffect: Bool, start: ChatSendWish = ChatSendWish(), choosing: Bool = false, send: @escaping (ChatSendWish) -> Void, surprise: @escaping (ChatSendWish) -> Void = { _ in }) {
        self.text = text; self.theme = theme; self.attachment = attachment; self.send = send; self.surprise = surprise; self.choosing = choosing
        let effects = wantsEffect || !ChatStore.shared.colors, known = start.effect
        _group = State(initialValue: known.map { effect in ChatEffect.bubble.contains(effect) ? 0 : ChatEffect.screen.contains(effect) ? 1 : 2 } ?? (effects ? 0 : -1)); _choice = State(initialValue: known ?? (effects ? .slam : nil))
        _color = State(initialValue: start.color); _silent = State(initialValue: start.silent); _time = State(initialValue: start.time)
    }
    private var wish: ChatSendWish { ChatSendWish(effect: choice, color: color, silent: silent, time: time) }
    private var final: String {
        if choosing { return "Übernehmen" }
        if let time { return (time.rhythm == .none ? "Für " + ChatPlanTime.when(time.date ?? .now) : "Regelmäßig") + (silent ? " still planen" : " planen") }
        if silent { return choice == nil && color == nil ? "Still senden" : "Still " + words.prefix(1).lowercased() + words.dropFirst() }
        return words
    }
    /// The small row on top: quietly, later, or as a surprise.
    @ViewBuilder private var extras: some View {
        let features = ChatStore.shared.features
        if !choosing, features?.silentEnabled == true || features?.scheduledEnabled == true || features?.surprisesEnabled == true {
            GlassEffectContainer(spacing: 10) { HStack(spacing: 10) {
                if features?.silentEnabled == true { extra("Still", silent ? "bell.slash.fill" : "bell.slash", silent) { silent.toggle() } }
                if features?.scheduledEnabled == true { extra(time.map { $0.rhythm == .none ? ChatPlanTime.when($0.date ?? .now).localizedCapitalizedFirst : "Regelmäßig" } ?? "Planen", "calendar.badge.clock", time != nil) { planning = true } }
                if features?.surprisesEnabled == true { extra("Überraschung", "gift.fill", false) { surprise(wish) } }
            } }.padding(.horizontal)
        }
    }
    private func extra(_ title: String, _ symbol: String, _ on: Bool, act: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25), act) } label: {
            VStack(spacing: 5) { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(height: 24); Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).contentTransition(.opacity) }
                .foregroundStyle(on ? AnyShapeStyle(look.ink) : AnyShapeStyle(.primary)).frame(maxWidth: .infinity).padding(.horizontal, 6).frame(height: 62).contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
            .buttonStyle(.plain).glassEffect(on ? .regular.tint(look.tint).interactive() : .regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("send-" + symbol)
    }
    private var look: ChatTheme { theme.painted(color) ?? theme }
    private var words: String {
        let paint = ChatTheme.paints.first { $0.color == color }?.name
        switch (choice, color) {
        case (nil, nil): return "Normal senden"
        case (let effect?, nil): return "Mit \(effect.title) senden"
        case (nil, _): return paint.map { "In \($0) senden" } ?? "In deiner Farbe senden"
        case (let effect?, _): return "\(paint ?? "Farbig") mit \(effect.title) senden"
        }
    }
    var body: some View {
        ZStack {
            ChatBackdrop(theme: theme).ignoresSafeArea()
            if let playing, let choice, choice.fullScreen { ChatScreenEffect(effect: choice, text: text) { self.playing = nil }.id(playing) }
            VStack(spacing: 18) {
                ZStack { Text(paints ? "Farbe und Effekt" : "Mit Effekt senden").font(.headline); HStack { Button("Schließen", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large); Spacer() } }.padding(.horizontal)
                extras
                Spacer()
                HStack { Spacer(minLength: 60); preview.modifier(ChatArrival(effect: choice, trigger: arrival, mine: true)).id(choice) }.padding(.horizontal, 22)
                VStack(spacing: 14) {
                    Picker("Art", selection: $group) { if paints { Text("Farbe").tag(-1) }; ForEach(0..<3, id: \.self) { Text(groups[$0].0).tag($0) } }.pickerStyle(.segmented)
                    if group < 0 { colors } else { effects }
                    Button { send(wish) } label: { Label(final, systemImage: choosing ? "checkmark" : time != nil ? "calendar.badge.clock" : "arrow.up").font(.headline).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(look.ink).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(look.tint).controlSize(.large).accessibilityIdentifier("chat-effect-send")
                }.padding(18).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous)).padding(.horizontal, 12)
            }.padding(.vertical, 8)
        }
        .onAppear { if choice != nil { play() } }
        .sheet(isPresented: $planning) { PlanTimeSheet(time: time) { value in withAnimation(.smooth(duration: 0.25)) { time = value } } }
    }
    private var effects: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) { ForEach(groups[group].1) { effect in
                Button { choice = choice == effect && paints ? nil : effect; play() } label: { VStack(spacing: 7) { Group { if effect == .butterflies { Text("🦋") } else { Image(systemName: effect.symbol) } }.font(.title2).frame(width: 58, height: 58).foregroundStyle(choice == effect ? AnyShapeStyle(theme.ink) : AnyShapeStyle(theme.tint)).background { Circle().fill(choice == effect ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(.quaternary)) }; Text(effect.title).font(.caption2.weight(.medium)).lineLimit(1) }.frame(width: 78) }.buttonStyle(.lovePress).accessibilityAddTraits(choice == effect ? .isSelected : [])
            } }
        }.scrollIndicators(.hidden).id(group)
    }
    private var colors: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                paint("Normal", nil)
                VStack(spacing: 7) {
                    ColorPicker("Eigene Farbe", selection: $own, supportsOpacity: false).labelsHidden().scaleEffect(1.45).frame(width: 50, height: 50)
                    Text("Eigene").font(.caption2.weight(.medium))
                }.frame(width: 66).onChange(of: own) { _, value in withAnimation(.smooth(duration: 0.25)) { color = value.chatHex } }
                ForEach(ChatTheme.paints, id: \.color) { paint($0.name, $0.color) }
            }.padding(.vertical, 4)
        }.scrollIndicators(.hidden)
    }
    private func paint(_ name: String, _ value: String?) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { color = value } } label: {
            VStack(spacing: 7) {
                Circle().fill((theme.painted(value) ?? theme).gradient).frame(width: 42, height: 42).overlay { Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.7) }
                    .padding(4).overlay { if color == value { Circle().strokeBorder(.primary, lineWidth: 2.5) } }
                Text(name).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(width: 66)
        }.buttonStyle(.lovePress).accessibilityLabel("Farbe " + name).accessibilityAddTraits(color == value ? .isSelected : [])
    }
    @ViewBuilder private var preview: some View {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .trailing, spacing: 4) {
            if let image = attachment?.thumb.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 190, maxHeight: 200).clipShape(BubbleShape(mine: true, tail: words.isEmpty)).modifier(ChatInk(active: choice == .ink, dust: .white)) }
            if attachment?.kind == .audio { Label("Sprachnachricht", systemImage: "waveform").font(.subheadline.weight(.semibold)).foregroundStyle(look.ink).padding(.horizontal, 14).padding(.vertical, 11).background { BubbleShape(mine: true, tail: words.isEmpty).fill(look.gradient) } }
            if !words.isEmpty || attachment == nil { Text(words.isEmpty ? "💗" : words).lineLimit(6).foregroundStyle(look.ink).padding(.horizontal, 13).padding(.vertical, 8).modifier(ChatInk(active: choice == .ink, dust: look.ink)).background { BubbleShape(mine: true).fill(look.gradient) } }
        }
    }
    private func play() { Haptics.selection(); arrival += 1; playing = choice?.fullScreen == true ? UUID() : nil }
}
