import SwiftUI

/// Something prepared for the other one. It plays exactly once, the next time the screen is free over there.
struct ChatSurprise: Decodable, Identifiable, Equatable {
    struct Waiting: Decodable, Identifiable, Equatable { let id, effect, text: String; let color: String?; let revision: Int }
    let id, effect, text: String
    let color, notBefore: String?
    let createdAt: String
    let seenAt: String?
    let revision: Int
    enum CodingKeys: String, CodingKey { case id, effect, text, color, revision; case notBefore = "not_before", createdAt = "created_at", seenAt = "seen_at" }
    var scene: SurpriseEffect { SurpriseEffect(rawValue: effect) ?? .lanterns }
}
private struct SurpriseAnswer: Decodable { let item: ChatSurprise }

/// Waits for a free screen and shows what the other one prepared.
@MainActor @Observable final class SurpriseStage {
    static let shared = SurpriseStage()
    struct Playing: Identifiable, Equatable { let id: String; let effect: SurpriseEffect; let text: String; let color: String?; var trial = false; let start = Date.now }
    private(set) var playing: Playing?
    @ObservationIgnored private var waiting: [ChatSurprise.Waiting] = []
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var keyboard = false
    @ObservationIgnored weak var app: AppState?
    private static let key = "rjlove.surprises-seen"
    /// Seen here but maybe not yet known to the server. Kept across a restart, so nothing ever plays twice.
    private var seen: [String] { get { UserDefaults.standard.stringArray(forKey: Self.key) ?? [] } set { UserDefaults.standard.set(Array(newValue.suffix(200)), forKey: Self.key) } }
    private init() {
        for (name, open) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)] { NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in SurpriseStage.shared.keyboard = open } } }
    }
    func reset() { waiting = []; looking?.cancel(); looking = nil; playing = nil }
    func expect(_ list: [ChatSurprise.Waiting]) {
        waiting = list
        // The server still counts one that already played here: tell it again.
        for item in list where seen.contains(item.id) { report(item.id) }
        look()
    }
    func look() {
        guard looking == nil, next != nil else { return }
        looking = Task {
            defer { looking = nil }
            while !Task.isCancelled, next != nil {
                try? await Task.sleep(for: .milliseconds(700))
                guard UIApplication.shared.applicationState == .active else { return }  // continues when the app is opened
                guard free, let item = next else { continue }
                // Free for a moment longer: nothing starts in the middle of a movement.
                try? await Task.sleep(for: .milliseconds(500)); guard free, next == item else { continue }
                await play(item)
            }
        }
    }
    /// A newer app may know scenes this one does not. Those wait for the update.
    private var next: ChatSurprise.Waiting? { let done = seen; return waiting.first { !done.contains($0.id) && SurpriseEffect(rawValue: $0.effect) != nil } }
    private var free: Bool {
        guard let app, UIApplication.shared.applicationState == .active, app.phase == .authenticated, playing == nil, app.path.isEmpty, StackTrim.depth <= 1, ChatStore.shared.uncovered, !ChatStore.shared.playing, !keyboard else { return false }
        return !busy
    }
    /// An emergency recording always comes first; other recordings, the radio and films are not disturbed either.
    private var busy: Bool { guard let app else { return true }; if FocusService.shared.asking { return true }; return AudioSessionGate.recording || app.showingFartRecorder || app.pendingQuickCapture != nil || app.setupJourney.presented || app.studio.playingID != nil || RadioService.shared.audioActive || VoiceNoteService.shared.playing || ChatAudio.shared.playing != nil }
    private func play(_ item: ChatSurprise.Waiting) async {
        guard let effect = SurpriseEffect(rawValue: item.effect) else { return }
        withAnimation(.easeInOut(duration: 0.6)) { playing = Playing(id: item.id, effect: effect, text: item.text, color: item.color) }
        Haptics.impact(.soft)
        let begun = Date.now, enough = effect.words.start + 1.2
        var counted = false
        while let now = playing, now.id == item.id {
            try? await Task.sleep(for: .milliseconds(100))
            let gone = Date.now.timeIntervalSince(begun)
            // Left or interrupted before the words could be read: it has not been seen and comes again.
            if UIApplication.shared.applicationState != .active || recordingBegan || FocusService.shared.asking { withAnimation(.easeOut(duration: 0.15)) { playing = nil }; return }
            if !counted, gone > enough { counted = true; seen.append(item.id); report(item.id) }
            if gone > effect.seconds(item.text) { withAnimation(.easeInOut(duration: 0.9)) { playing = nil } }
        }
        if !counted { seen.append(item.id); report(item.id) }  // closed by hand
        waiting.removeAll { $0.id == item.id }
        try? await Task.sleep(for: .seconds(1.2))
    }
    private var recordingBegan: Bool { AudioSessionGate.recording || app?.showingFartRecorder == true || app?.pendingQuickCapture != nil }
    func close() { guard let playing, Date.now.timeIntervalSince(playing.start) > (playing.trial ? 0.3 : playing.effect.words.start + 1.2) else { return }; withAnimation(.easeInOut(duration: 0.5)) { self.playing = nil } }
    private func report(_ id: String) {
        guard let api = app?.api else { return }
        struct Answer: Decodable { let seen: Bool }
        Task { for pause in [0.0, 3, 15] { if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }; if (try? await api.chatPost("/surprises/\(id)/seen", [:], as: Answer.self)) != nil { return } } }
    }
}
/// Lies above everything of the main page, below every sheet.
struct SurpriseOverlay: View {
    @Environment(AppState.self) private var app
    var body: some View {
        ZStack {
            if let show = SurpriseStage.shared.playing {
                SurpriseScene(effect: show.effect, text: show.text, color: show.color, start: show.start).contentShape(Rectangle()).onTapGesture { SurpriseStage.shared.close() }.id(show.id).transition(.opacity).accessibilityAddTraits(.isModal).accessibilityAction(.escape) { SurpriseStage.shared.close() }
            }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--scenes") { SurpriseSheet() }
            #endif
        }.onAppear { SurpriseStage.shared.app = app }
    }
}

#if DEBUG
/// All scenes at once, for pictures.
private struct SurpriseSheet: View {
    @State private var start = Date.now
    var body: some View { GeometryReader { room in LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 4), spacing: 3) { ForEach(SurpriseEffect.allCases) { SurpriseScene(effect: $0, text: "Ich denk an dich, mein Schatz, ich liebe dich", mine: true, small: true, start: start).frame(width: room.size.width / 4 - 3, height: room.size.width / 4 * 2.1).clipped() } } }.background(.black).ignoresSafeArea() }
}
#endif
/// Words, scene and moment for a surprise, with the real scene running behind it.
struct SurpriseEditor: View {
    var surprise: ChatSurprise?
    var words = ""
    var tint: String?
    var moment: Date?
    var done: (String) -> Void = { _ in }
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var effect = SurpriseEffect.lanterns
    @State private var color: String?
    @State private var later = false
    @State private var date = Date.now
    @State private var start = Date.now
    @State private var trying: Date?
    @State private var saving = false
    @State private var error: String?
    @State private var id = UUID().uuidString
    @FocusState private var writing: Bool
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var version: String? { app.partner?.presence?.appVersion }
    private var old: Bool { version.map { RJVersion.older($0, than: "13.3.0") } ?? false }
    private var shown: String { let value = text.trimmingCharacters(in: .whitespacesAndNewlines); return value.isEmpty ? "Ich denk an dich" : value }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    preview
                    if old { Label("\(name) hat noch RJ Love \(version ?? ""). Die Überraschung wartet, bis dort 13.3.0 installiert ist.", systemImage: "clock.badge.exclamationmark.fill").font(.footnote.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.horizontal, 18).accessibilityIdentifier("surprise-old-app") }
                    TextField("Ich denk an dich, ich liebe dich …", text: $text, axis: .vertical).lineLimit(2...6).font(.title3).focused($writing).padding(16).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 18).accessibilityIdentifier("surprise-text")
                        .onChange(of: text) { _, value in if value.count > 400 { text = String(value.prefix(400)) } }
                    scenes; colors
                    LoveGroup("Wann?", footer: "\(name) erfährt vorher nichts davon, auch nicht durch eine Mitteilung.") {
                        Toggle(isOn: $later.animation(.smooth(duration: 0.25))) { VStack(alignment: .leading, spacing: 1) { Text("Erst ab einem Zeitpunkt"); Text(later ? "Vorher spielt sie nicht" : "Sobald \(name) RJ Love das nächste Mal öffnet").font(.footnote).foregroundStyle(.secondary) } }.tint(.green)
                        if later { DatePicker("Frühestens", selection: $date, in: Date.now...) }
                    }.padding(.horizontal, 18)
                }.padding(.vertical, 12).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }.scrollDismissesKeyboard(.interactively).background(LoveBackground()).navigationTitle(surprise == nil ? "Überraschung" : "Überraschung ändern").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } } }
                .safeAreaInset(edge: .bottom) {
                    Button { Task { await save() } } label: { Label(surprise == nil ? "Überraschung bereitlegen" : "Änderung sichern", systemImage: "gift.fill").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(saving || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).padding(.horizontal, 18).padding(.bottom, 6).accessibilityIdentifier("surprise-save")
                }
                .alert("Das hat nicht geklappt", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
        }
        .overlay { if let trying { SurpriseScene(effect: effect, text: shown, color: color, mine: true, start: trying).contentShape(Rectangle()).onTapGesture { withAnimation(.easeInOut(duration: 0.4)) { self.trying = nil } }.transition(.opacity).task { try? await Task.sleep(for: .seconds(effect.seconds(shown))); withAnimation(.easeInOut(duration: 0.8)) { self.trying = nil } } } }
        .onAppear {
            if let surprise { text = surprise.text; effect = surprise.scene; color = surprise.color; if let start = surprise.notBefore?.rjDate, start > .now { later = true; date = start } }
            else { text = words; color = tint; if let moment { later = true; date = moment } }
        }
        // The small picture begins anew when its scene is over.
        .task(id: effect) { while !Task.isCancelled { start = .now; try? await Task.sleep(for: .seconds(effect.words.start + 5)) } }
    }
    private var preview: some View {
        SurpriseScene(effect: effect, text: shown, color: color, mine: true, small: true, start: start).id(effect).frame(width: 196, height: 408).clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 1) }.shadow(color: .black.opacity(0.22), radius: 18, y: 10)
            .overlay(alignment: .bottom) { Button { writing = false; withAnimation(.easeInOut(duration: 0.4)) { trying = .now } } label: { Label("Ganz ansehen", systemImage: "play.fill").font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()).padding(.bottom, 14).accessibilityIdentifier("surprise-try") }
    }
    private var scenes: some View {
        VStack(spacing: 10) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 12) { ForEach(SurpriseEffect.allCases) { item in
                        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.3)) { effect = item; reader.scrollTo(item.id, anchor: .center) } } label: {
                            VStack(spacing: 7) {
                                Image(systemName: item.symbol).font(.title2).foregroundStyle(item.bright ? item.ink : .white).frame(width: 66, height: 66).background(LinearGradient(colors: item.sky.map(Color.init(chatRGB:)), startPoint: .top, endPoint: .bottom), in: Circle()).padding(4).overlay { if effect == item { Circle().strokeBorder(LovePalette.pink, lineWidth: 3) } }
                                Text(item.title).font(.caption.weight(effect == item ? .semibold : .medium)).lineLimit(1)
                            }.frame(width: 88)
                        }.buttonStyle(.lovePress).accessibilityAddTraits(effect == item ? .isSelected : []).id(item.id)
                    } }.padding(.horizontal, 18)
                }.scrollIndicators(.hidden)
            }
            Text(effect.detail).font(.footnote).foregroundStyle(.secondary).contentTransition(.opacity)
        }
    }
    private var colors: some View {
        ScrollView(.horizontal) { HStack(spacing: 12) {
            swatch("Passend", nil, Circle().fill(AngularGradient(colors: [.pink, .orange, .yellow, .mint, .blue, .purple, .pink], center: .center)))
            ForEach(ChatTheme.paints, id: \.color) { paint in swatch(paint.name, paint.color, Circle().fill(ChatStore.shared.theme.painted(paint.color)?.gradient ?? ChatStore.shared.theme.gradient)) }
        }.padding(.horizontal, 18).padding(.vertical, 3) }.scrollIndicators(.hidden)
    }
    private func swatch(_ name: String, _ value: String?, _ mark: some View) -> some View {
        Button { Haptics.selection(); color = value } label: { mark.frame(width: 34, height: 34).padding(4).overlay { if color == value { Circle().strokeBorder(.primary, lineWidth: 2.5) } } }.buttonStyle(.lovePress).accessibilityLabel("Farbe " + name).accessibilityAddTraits(color == value ? .isSelected : [])
    }
    private func save() async {
        saving = true; defer { saving = false }
        var body: [String: Any] = ["effect": effect.rawValue, "text": text.trimmingCharacters(in: .whitespacesAndNewlines), "color": color ?? NSNull(), "not_before": later ? date.rjISO8601 : NSNull()]
        do {
            if let surprise { ChatStore.shared.adopt(try await app.api.chatPost("/surprises/\(surprise.id)/edit", body, as: SurpriseAnswer.self).item) }
            else { body["id"] = id; ChatStore.shared.adopt(try await app.api.chatPost("/surprises", body, as: SurpriseAnswer.self).item) }
            Haptics.success(); done("Überraschung wartet"); dismiss()
        } catch { self.error = error.localizedDescription; Haptics.warning() }
    }
}

/// What waits and what was seen.
struct SurprisesPage: View {
    @Environment(AppState.self) private var app
    @State private var editing: ChatSurprise?
    @State private var adding = false
    @State private var removing: ChatSurprise?
    @State private var error: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var list: [ChatSurprise] { ChatStore.shared.surprises }
    var body: some View {
        List {
            Section { Button { adding = true } label: { Label("Neue Überraschung", systemImage: "gift.fill").font(.headline) }.accessibilityIdentifier("surprise-new") } footer: { Text("Sie spielt genau einmal, sobald \(name) RJ Love öffnet und der Bildschirm frei ist. Vorher verrät nichts etwas davon.") }
            let waiting = list.filter { $0.seenAt == nil }, seen = list.filter { $0.seenAt != nil }
            if !waiting.isEmpty { Section("Wartet") { ForEach(waiting) { item in row(item).swipeActions { Button("Zurücknehmen", systemImage: "arrow.uturn.backward", role: .destructive) { removing = item } } } } }
            if !seen.isEmpty { Section("Angesehen") { ForEach(seen) { item in row(item).swipeActions { Button("Entfernen", systemImage: "trash", role: .destructive) { Task { await remove(item) } } } } } }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Überraschungen").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $adding) { SurpriseEditor() }.sheet(item: $editing) { SurpriseEditor(surprise: $0) }
            .confirmationDialog("Überraschung zurücknehmen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { item in Button("Zurücknehmen", role: .destructive) { Task { await remove(item) } } } message: { _ in Text("\(name) erfährt nichts davon.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
            .task { ChatStore.shared.watch(app) }.onDisappear { ChatStore.shared.unwatch() }
    }
    private func row(_ item: ChatSurprise) -> some View {
        Button { if item.seenAt == nil { editing = item } } label: {
            HStack(spacing: 13) {
                Image(systemName: item.scene.symbol).font(.body.weight(.semibold)).foregroundStyle(item.scene.bright ? item.scene.ink : .white).frame(width: 46, height: 46).background(LinearGradient(colors: item.scene.sky.map(Color.init(chatRGB:)), startPoint: .top, endPoint: .bottom), in: Circle())
                VStack(alignment: .leading, spacing: 2) { Text(item.text).font(.body).foregroundStyle(Color.primary).lineLimit(2).multilineTextAlignment(.leading); HStack(spacing: 5) { Image(systemName: item.seenAt == nil ? "hourglass" : "eye.fill").font(.caption); Text(state(item)) }.font(.footnote).foregroundStyle(item.seenAt == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(LovePalette.pink)) }
                Spacer(minLength: 0); if item.seenAt == nil { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu { if item.seenAt == nil { Button("Ändern", systemImage: "pencil") { editing = item }; Button("Zurücknehmen", systemImage: "arrow.uturn.backward", role: .destructive) { removing = item } } }
    }
    private func state(_ item: ChatSurprise) -> String {
        if let date = item.seenAt?.rjDate { return "Angesehen " + ChatStore.when(date) }
        if let date = item.notBefore?.rjDate, date > .now { return "Wartet ab " + date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
        return "Wartet auf \(name)"
    }
    private func remove(_ item: ChatSurprise) async {
        struct Answer: Decodable { let removed: Bool; let seen_at: String? }
        do {
            let answer = try await app.api.execute(try app.api.request(path: "/v1/chat/surprises/\(item.id)", method: "DELETE"), as: Answer.self); ChatStore.shared.dropSurprise(item.id)
            if item.seenAt == nil, answer.seen_at != nil { error = "\(name) hat sie kurz vorher schon angesehen." }
        } catch { self.error = error.localizedDescription }
    }
}
