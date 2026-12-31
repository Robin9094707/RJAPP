import SwiftUI

/// Voice messages by hand: hold and let go to send, slide up to keep both hands free and listen first, slide left and let go to throw it away.
/// A short tap starts the hands-free recording at once.
@MainActor @Observable final class ChatVoiceModel {
    enum Phase { case idle, holding, locked, review }
    struct Clip { let file: URL; let seconds: Double; let wave: [Double] }
    private(set) var phase = Phase.idle
    private(set) var clip: Clip?
    var drag = CGSize.zero
    /// Says why nothing could be recorded.
    var failed: ((String) -> Void)?
    var send: ((Clip) -> Void)?
    /// Held instead of tapped: choose first how it goes out.
    var prepared: ((Clip) -> Void)?
    var dictated: ((Clip) -> Void)?
    /// The words go into the input field instead of being sent as a voice.
    private(set) var dictating = false
    @ObservationIgnored private var began = Date.distantPast
    @ObservationIgnored private var run = 0
    /// Very light, and on unless somebody switches it off: the finger feels at once that the recording begins.
    static let hapticKey = "rjlove.voice-haptic"
    private static let feather = UIImpactFeedbackGenerator(style: .soft)
    private static var haptic: Bool { UserDefaults.standard.object(forKey: hapticKey) as? Bool ?? true }
    static func ready() { if haptic { feather.prepare() } }
    static func tap() { if haptic { feather.impactOccurred(intensity: 0.45); feather.prepare() } }
    static let lockHeight: CGFloat = 78, cancelWidth: CGFloat = 52
    private var voice: VoiceNoteService { .shared }
    var active: Bool { phase != .idle }
    /// Letting go now throws the recording away. Sliding back takes that back.
    private(set) var discarding = false
    var playing: Bool { phase == .review && voice.playing }

    func press() {
        guard phase == .idle else { return }
        Self.tap(); dictating = false; began = .now; begin(.holding)
    }
    func handsFree(dictating: Bool = false) { guard phase == .idle else { return }; self.dictating = dictating; begin(.locked) }
    private func begin(_ first: Phase) {
        guard !ChatStore.shared.legacy else { failed?("Für Sprachnachrichten im Chat braucht euer Server noch das Update auf 12.1.0."); return }
        run += 1; let mine = run
        drag = .zero; discarding = false; clip = nil; set(first)
        ChatAudio.shared.stop()
        Task {
            await voice.record(limit: 600)
            guard mine == run, active else { if mine == run { discardFile() }; return }
            guard voice.recording else { set(.idle); if let error = voice.error { failed?(error) }; return }
            while mine == run, voice.recording { ChatStore.shared.type(dictating ? "dictate" : "audio"); try? await Task.sleep(for: .seconds(1)) }
            // The time limit or a phone call ended it: keep what was said.
            if mine == run, phase == .holding || phase == .locked { listen() }
        }
    }
    func move(_ translation: CGSize) {
        guard phase == .holding else { return }
        drag = CGSize(width: min(0, translation.width), height: min(0, translation.height))
        if -drag.height > Self.lockHeight, -drag.height > -drag.width { Haptics.impact(.rigid); set(.locked); return }
        let away = -drag.width > Self.cancelWidth
        if away != discarding { Self.tap(); withAnimation(.spring(duration: 0.25, bounce: 0.35)) { discarding = away } }
    }
    func release() {
        guard phase == .holding else { return }
        if discarding { cancel() }
        else if Date.now.timeIntervalSince(began) < 0.3 || voice.starting { set(.locked) }
        else if voice.recording { finish() }
        else { cancel() }
    }
    /// iOS took the finger away, for example for a question about the microphone. Nothing is sent without being asked.
    func interrupted() { if phase == .holding { discarding ? cancel() : set(.locked) } }

    func listen() {
        guard phase == .holding || phase == .locked else { return }
        guard let clip = stop() else { cancel(); return }
        self.clip = clip; set(.review); ChatStore.shared.stopTyping()
    }
    func togglePlay() {
        guard let clip else { return }
        if voice.playing { voice.stop() } else { do { try voice.play(clip.file) } catch { failed?("Die Aufnahme lässt sich nicht abspielen.") } }
    }
    func finish(choosing: Bool = false) {
        if playing { voice.stop() }
        guard let clip = clip ?? stop() else { cancel(); return }
        run += 1; self.clip = nil; set(.idle); ChatStore.shared.stopTyping()
        if dictating { dictated?(clip) } else if choosing { prepared?(clip) } else { send?(clip) }; Haptics.impact(.light)
    }
    func cancel() {
        guard active else { return }
        run += 1
        if let clip { if voice.playing { voice.stop() }; try? FileManager.default.removeItem(at: clip.file) } else { discardFile() }
        clip = nil; set(.idle); ChatStore.shared.stopTyping(); Haptics.warning()
    }
    private func stop() -> Clip? {
        let wave = voice.waveform; if voice.recording { voice.stopRecording() }
        guard let file = voice.file, voice.duration > 0.5 else { return nil }
        voice.file = nil
        return Clip(file: file, seconds: voice.duration, wave: wave)
    }
    private func discardFile() { if voice.recording || voice.starting { voice.stopRecording() }; if let file = voice.file { try? FileManager.default.removeItem(at: file) }; voice.file = nil }
    private func set(_ next: Phase) { withAnimation(.spring(duration: next == .holding ? 0.2 : 0.32, bounce: 0.18)) { phase = next; if next != .holding { drag = .zero; discarding = false } } }
}

/// The microphone at the end of the input field. It stays the same view from the first touch to letting go, otherwise iOS would lose the finger.
struct ChatMicButton: View {
    let model: ChatVoiceModel
    let theme: ChatTheme
    @GestureState private var touching = false
    @State private var pressed = false
    private var holding: Bool { model.phase == .holding }
    private var toLock: Double { min(1, max(0, -model.drag.height / ChatVoiceModel.lockHeight)) }
    var body: some View {
        ZStack {
            Circle().fill(theme.gradient).frame(width: 40, height: 40).scaleEffect(holding ? 1.75 + 0.35 * VoiceNoteService.shared.level : 0.5).opacity(holding ? 1 : 0).animation(.easeOut(duration: 0.12), value: VoiceNoteService.shared.level)
            Image(systemName: holding ? "mic.fill" : "mic").font(.system(size: holding ? 24 : 18, weight: .medium)).foregroundStyle(holding ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.secondary))
        }
        .frame(width: 44, height: 42).contentShape(Rectangle())
        .offset(x: holding ? max(-64, model.drag.width * 0.6) : 0, y: holding ? model.drag.height * 0.5 : 0)
        .overlay(alignment: .bottom) { if holding { lock.offset(y: -66).transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity)) } }
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global).updating($touching) { _, state, _ in state = true }
            .onChanged { value in if !pressed { pressed = true; model.press() }; model.move(value.translation) }
            .onEnded { _ in model.release() })
        .onChange(of: touching) { _, on in if !on { pressed = false; Task { try? await Task.sleep(for: .milliseconds(60)); model.interrupted() } } }
        .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel("Sprachnachricht aufnehmen").accessibilityHint("Gedrückt halten und loslassen zum Senden, hochwischen zum Feststellen").accessibilityAction { model.handsFree() }.accessibilityIdentifier("chat-mic")
    }
    private var lock: some View {
        VStack(spacing: 9) {
            Image(systemName: toLock > 0.85 ? "lock.fill" : "lock.open.fill").font(.system(size: 17, weight: .semibold)).contentTransition(.symbolEffect(.replace))
            Image(systemName: "chevron.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.secondary).opacity(1 - toLock).phaseAnimator([0, -4]) { $0.offset(y: $1) } animation: { _ in .easeInOut(duration: 0.55) }
        }.frame(width: 42, height: 76 - 26 * toLock).glassEffect(.regular, in: Capsule()).scaleEffect(1 + 0.12 * toLock).accessibilityHidden(true)
    }
}

/// Takes the place of the input field while recording and listening.
struct ChatVoiceBar: View {
    let model: ChatVoiceModel
    let theme: ChatTheme
    @State private var start = Date.now
    private var voice: VoiceNoteService { .shared }
    var body: some View {
        HStack(spacing: 8) {
            switch model.phase {
            case .holding: dot.padding(.leading, 16); time(voice.duration); Spacer(minLength: 0); slide; Spacer(minLength: 58)
            case .locked: dot.padding(.leading, 16); time(voice.duration); live
                if model.dictating { Label("Diktat", systemImage: "text.bubble.fill").font(.caption.weight(.semibold)).foregroundStyle(theme.tint).fixedSize().padding(.leading, 2) }
                if !model.dictating { Button { model.listen() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 26)).foregroundStyle(.red).frame(width: 36, height: 42) }.buttonStyle(.plain).accessibilityLabel("Aufnahme beenden und anhören") }
                arrow
            case .review:
                Button { model.togglePlay() } label: { Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(theme.tint).contentTransition(.symbolEffect(.replace)).frame(width: 40, height: 42).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.leading, 4).accessibilityLabel(model.playing ? "Pause" : "Aufnahme anhören")
                recorded; time(model.clip?.seconds ?? 0); arrow
            case .idle: EmptyView()
            }
        }.frame(minHeight: 40).onChange(of: model.playing) { _, on in if on { start = .now } }
    }
    private var dot: some View { Circle().fill(.red).frame(width: 9, height: 9).phaseAnimator([1, 0.25]) { $0.opacity($1) } animation: { _ in .easeInOut(duration: 0.7) }.accessibilityHidden(true) }
    private func time(_ seconds: Double) -> some View { Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).font(.subheadline.monospacedDigit().weight(.medium)).fixedSize() }
    private var slide: some View {
        HStack(spacing: 5) { Image(systemName: "chevron.left").font(.caption.weight(.bold)); Text(model.discarding ? "Loslassen: weg" : "Wischen zum Abbrechen").font(.subheadline.weight(model.discarding ? .semibold : .regular)) }.foregroundStyle(model.discarding ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).lineLimit(1).minimumScaleFactor(0.8)
            .offset(x: max(-30, model.drag.width * 0.45))
    }
    private var live: some View { let recent = Array(voice.levels.suffix(24)); return bars((0..<24).map { $0 >= 24 - recent.count ? recent[$0 - 24 + recent.count] : 0 }) { _ in true } }
    private var recorded: some View {
        TimelineView(.animation(paused: !model.playing)) { line in
            let wave = model.clip?.wave ?? [], shown = wave.isEmpty ? Array(repeating: 0.1, count: 24) : (0..<24).map { wave[$0 * wave.count / 24] }
            let part = model.playing ? line.date.timeIntervalSince(start) / max(0.1, model.clip?.seconds ?? 1) : 1
            bars(shown) { Double($0) / 24 <= part }
        }
    }
    private func bars(_ values: [Double], lit: @escaping (Int) -> Bool) -> some View {
        HStack(spacing: 2) { ForEach(values.indices, id: \.self) { index in Capsule().fill(theme.tint).opacity(lit(index) ? 1 : 0.3).frame(maxWidth: 3).frame(height: 3 + 24 * values[index]) } }.frame(maxWidth: .infinity).frame(height: 28).accessibilityHidden(true)
    }
    private var arrow: some View { Image(systemName: model.dictating ? "text.badge.checkmark" : "arrow.up").font(.system(size: model.dictating ? 14 : 16, weight: .bold)).foregroundStyle(theme.ink).frame(width: 32, height: 32).background(theme.gradient, in: Circle()).padding(4).contentShape(Circle())
        .gesture(LongPressGesture(minimumDuration: 0.35).onEnded { _ in model.finish(choosing: !model.dictating) }.exclusively(before: TapGesture().onEnded { model.finish() }))
        .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel(model.dictating ? "In Text umwandeln" : "Sprachnachricht senden").accessibilityAction { model.finish() }.accessibilityAction(named: "Still, geplant oder mit Effekt senden") { model.finish(choosing: true) } }
}
