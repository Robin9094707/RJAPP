import AVFoundation
import Speech
import SwiftUI

/// Who turns a voice message into words. Everybody decides for their own iPhone, and nothing ever changes over by itself.
enum SpeechEngine: String, CaseIterable, Identifiable {
    case openai, device
    static let key = "rjlove.speech-engine"
    static var chosen: SpeechEngine { SpeechEngine(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .openai }
    var id: String { rawValue }
    var title: String { self == .openai ? "OpenAI" : "Auf diesem iPhone" }
    var symbol: String { self == .openai ? "cloud.fill" : "iphone" }
}

/// Apple's speech model for German. iOS keeps it outside of the app; it hears the recording only on this iPhone.
/// Compared with Whisper small and large-v3-turbo it was as good in quiet, better in noise and many times faster.
@MainActor @Observable final class LocalSpeech {
    static let shared = LocalSpeech()
    enum State: Equatable { case checking, unavailable, missing, loading, paused, ready }
    private(set) var state = State.checking
    private(set) var share = 0.0
    /// Known as soon as iOS starts loading.
    private(set) var bytes: Int64 = Int64(UserDefaults.standard.integer(forKey: "rjlove.local-speech-size"))
    private(set) var error: String?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var progress: Progress?
    static let locale = Locale(identifier: "de-DE")
    private static func model() -> SpeechTranscriber { SpeechTranscriber(locale: locale, preset: .transcription) }

    func refresh() async {
        guard state != .loading, state != .paused else { return }
        #if DEBUG
        if let show = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--local-speech=") })?.dropFirst(15) { bytes = 312_000_000; share = 0.42; state = show == "ready" ? .ready : show == "loading" ? .loading : show == "paused" ? .paused : .missing; return }
        #endif
        guard SpeechTranscriber.isAvailable, await SpeechTranscriber.supportedLocale(equivalentTo: Self.locale) != nil else { state = .unavailable; return }
        let held = await AssetInventory.reservedLocales.contains { $0.language.languageCode == Self.locale.language.languageCode }
        let status = await AssetInventory.status(forModules: [Self.model()])
        state = held && status == .installed ? .ready : .missing
    }
    func load() {
        guard work == nil else { return }
        error = nil; state = .loading; share = 0
        work = Task {
            defer { work = nil; progress = nil }
            do {
                _ = try await AssetInventory.reserve(locale: Self.locale)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [Self.model()]) {
                    progress = request.progress
                    let watch = Task { [weak self] in
                        while !Task.isCancelled { self?.look(); try? await Task.sleep(for: .milliseconds(200)) }
                    }
                    defer { watch.cancel() }
                    try await request.downloadAndInstall()
                }
                guard !Task.isCancelled else { return }
                state = .checking; await refresh()
                if state == .ready { Haptics.success() } else { error = "iOS hat das Modell noch nicht fertig eingerichtet. Bitte gleich noch einmal versuchen." }
            } catch {
                guard state != .paused, !Task.isCancelled else { return }
                self.error = error.localizedDescription; state = .missing
            }
        }
    }
    private func look() {
        guard let progress else { return }
        share = progress.fractionCompleted
        if progress.kind == .file || progress.totalUnitCount > 5_000_000 { bytes = progress.totalUnitCount; UserDefaults.standard.set(Int(bytes), forKey: "rjlove.local-speech-size") }
    }
    /// iOS keeps what it has already loaded and goes on from there.
    func pause() { guard state == .loading else { return }; state = .paused; progress?.cancel(); work?.cancel(); work = nil }
    func stop() async { pause(); await remove() }
    func remove() async { _ = await AssetInventory.release(reservedLocale: Self.locale); share = 0; state = .missing }

    /// The recording is read here and nowhere else. No network is involved.
    func words(of file: URL) async throws -> String {
        await refresh()
        guard state == .ready else { throw LocalSpeechError.missing }
        return try await Task.detached(priority: .userInitiated) {
            let model = SpeechTranscriber(locale: Self.locale, preset: .transcription), analyzer = SpeechAnalyzer(modules: [model]), audio = try AVAudioFile(forReading: file)
            async let words = model.results.reduce(into: "") { $0 += String($1.text.characters) }
            if let end = try await analyzer.analyzeSequence(from: audio) { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
            return try await words.trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
}
enum LocalSpeechError: LocalizedError {
    case missing
    var errorDescription: String? { "Das Sprachmodell ist auf diesem iPhone noch nicht geladen. Du findest es unter „Sprachnachrichten & Text“. An OpenAI wurde nichts geschickt." }
}

/// Which way is used, and the model for this iPhone.
struct LocalSpeechSection: View {
    let keyReady: Bool
    let supported: Bool
    @AppStorage(SpeechEngine.key) private var engine = SpeechEngine.openai.rawValue
    @State private var removing = false
    private var local: LocalSpeech { LocalSpeech.shared }
    var body: some View {
        Section {
            ForEach(SpeechEngine.allCases) { way in choice(way) }
        } header: { Text("Womit umwandeln?") } footer: { Text(engine == SpeechEngine.device.rawValue ? "Beim Umwandeln verlässt keine Aufnahme dieses iPhone. Nur der fertige Text kommt in euren Chat. Es wird nie heimlich zu OpenAI gewechselt." : "Beim Antippen schickt euer Server die Aufnahme an OpenAI. Die Auswahl gilt nur für dich.") }
        Section { card } header: { Text("Modell auf diesem iPhone") } footer: { Text("Apples Spracherkennung für Deutsch. iOS bewahrt das Modell selbst auf, es zählt nicht zur Größe von RJ Love. Nach dem Löschen gibt iOS den Platz frei, sobald keine andere App es braucht.") }
            .task { await local.refresh() }
            .confirmationDialog("Modell von diesem iPhone löschen?", isPresented: $removing, titleVisibility: .visible) { Button("Löschen", role: .destructive) { Task { await local.remove() } } } message: { Text("Vorhandene Texte bleiben. Du kannst es jederzeit wieder laden.") }
    }
    private func choice(_ way: SpeechEngine) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { engine = way.rawValue } } label: {
            HStack(spacing: 13) {
                Image(systemName: way.symbol).font(.body.weight(.semibold)).foregroundStyle(.white).frame(width: 34, height: 34).background((way == .openai ? LovePalette.blue : LovePalette.violet).gradient, in: Circle())
                VStack(alignment: .leading, spacing: 2) { Text(way.title).font(.body.weight(.medium)).foregroundStyle(Color.primary); Text(detail(way)).font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 8)
                Image(systemName: engine == way.rawValue ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(engine == way.rawValue ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary)).contentTransition(.symbolEffect(.replace))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(engine == way.rawValue ? [.isSelected] : []).accessibilityIdentifier("speech-" + way.rawValue)
            .disabled(way == .device && (!supported || local.state == .unavailable))
    }
    private func detail(_ way: SpeechEngine) -> String {
        if way == .openai { return keyReady ? "Über euren Server · sehr genau" : "Braucht einen Schlüssel" }
        if !supported { return "Braucht das neue Server-Update 13.3.0" }
        switch local.state { case .ready: return "Bereit · privat und schnell"; case .unavailable: return "Auf diesem iPhone nicht möglich"; case .loading, .paused: return "Modell wird geladen"; default: return "Modell zuerst laden" }
    }
    @ViewBuilder private var card: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 13) {
                Image(systemName: "waveform").font(.title3.weight(.semibold)).foregroundStyle(.white).frame(width: 46, height: 46).background(LinearGradient(colors: [LovePalette.violet, LovePalette.pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) { Text("Deutsch").font(.headline); Text(line).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText()) }
                Spacer(minLength: 0)
                if local.state == .ready { Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(.green) }
            }
            if local.state == .loading || local.state == .paused { ProgressView(value: local.share).tint(local.state == .paused ? Color.secondary : LovePalette.pink).animation(.smooth, value: local.share) }
            buttons
            if let error = local.error { Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
        }.padding(.vertical, 6).animation(.smooth(duration: 0.25), value: local.state)
    }
    @ViewBuilder private var buttons: some View {
        HStack(spacing: 10) {
            switch local.state {
            case .missing: Button("Laden", systemImage: "arrow.down.circle.fill") { local.load() }.buttonStyle(.glassProminent).accessibilityIdentifier("speech-load")
            case .loading: Button("Anhalten", systemImage: "pause.fill") { local.pause() }.buttonStyle(.glass)
            case .paused:
                Button("Weiter laden", systemImage: "arrow.down.circle.fill") { local.load() }.buttonStyle(.glassProminent)
                Button("Abbrechen", role: .destructive) { Task { await local.stop() } }.buttonStyle(.glass)
            case .ready: Button("Vom iPhone löschen", systemImage: "trash", role: .destructive) { removing = true }.buttonStyle(.glass)
            case .checking: ProgressView()
            case .unavailable: EmptyView()
            }
        }.tint(LovePalette.pink).font(.subheadline.weight(.semibold))
    }
    private var size: String? { local.bytes > 0 ? local.bytes.formatted(.byteCount(style: .file)) : nil }
    private var line: String {
        switch local.state {
        case .checking: return "Wird geprüft …"
        case .unavailable: return "Dieses iPhone unterstützt es nicht"
        case .missing: return size ?? "Größe zeigt iOS beim Laden"
        case .loading: return "\(Int(local.share * 100)) %" + (size.map { " von " + $0 } ?? "")
        case .paused: return "Angehalten bei \(Int(local.share * 100)) %"
        case .ready: return "Geladen" + (size.map { " · " + $0 } ?? "")
        }
    }
}

/// Which texts are open. Kept outside of the rows, because a row is thrown away as soon as it leaves the screen.
@MainActor @Observable final class ChatTranscripts {
    static let shared = ChatTranscripts()
    private static let key = "rjlove.transcripts-closed"
    private(set) var closed = Set(UserDefaults.standard.stringArray(forKey: ChatTranscripts.key) ?? [])
    private(set) var busy: Set<String> = []
    func toggle(_ id: String) {
        Haptics.selection()
        if closed.remove(id) == nil { closed.insert(id) }
        UserDefaults.standard.set(Array(closed.suffix(400)), forKey: Self.key)
    }
    func convert(_ message: ChatMessage) {
        guard busy.insert(message.id).inserted else { return }
        Haptics.impact(.light)
        Task { await ChatStore.shared.transcribe(message); closed.remove(message.id); busy.remove(message.id) }
    }
}

/// Beside the wave: asks for the words, and later opens and closes them.
struct ChatTranscriptButton: View {
    let message: ChatMessage
    let ink: Color
    @Environment(AppState.self) private var app
    @AppStorage(SpeechEngine.key) private var engine = SpeechEngine.openai.rawValue
    private var words: Bool { message.payload.transcript?.isEmpty == false }
    private var local: Bool { engine == SpeechEngine.device.rawValue }
    private var possible: Bool { message.seq > 0 && (words || app.features?.localTranscriptEnabled == true || app.features?.speechReady == true) }
    var body: some View {
        if possible {
            let list = ChatTranscripts.shared, busy = list.busy.contains(message.id), open = words && !list.closed.contains(message.id)
            Button { if words { withAnimation(.smooth(duration: 0.3)) { list.toggle(message.id) } } else { list.convert(message) } } label: {
                ZStack {
                    Circle().fill(ink.opacity(open ? 0.26 : 0.15))
                    if busy { ProgressView().controlSize(.small).tint(ink) }
                    else if words { Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(open ? 180 : 0)) }
                    else { Image(systemName: "text.bubble").font(.system(size: 14, weight: .semibold)) }
                }.frame(width: 32, height: 32).contentShape(Rectangle().inset(by: -7))
            }.buttonStyle(.plain).disabled(busy)
                .accessibilityLabel(words ? (open ? "Text zuklappen" : "Text aufklappen") : busy ? "Wird umgewandelt" : "In Text umwandeln, " + (local ? "auf diesem iPhone" : "über OpenAI")).accessibilityIdentifier("chat-transcribe")
        }
    }
}

/// Lines of light where the words will stand in a moment.
struct ChatWritingLines: View {
    let ink: Color
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calm)) { time in
            let t = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            VStack(alignment: .leading, spacing: 7) { ForEach([1.0, 0.86, 0.55], id: \.self) { share in Capsule().frame(height: 9).containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in min(width, 210) * share } } }
                .foregroundStyle(LinearGradient(colors: [ink.opacity(0.14), ink.opacity(0.42), ink.opacity(0.14)], startPoint: UnitPoint(x: t * 2 - 1, y: 0.4), endPoint: UnitPoint(x: t * 2, y: 0.6)))
        }.accessibilityLabel("Wird in Text umgewandelt")
    }
}

/// Below the wave: the words, with a quiet sign where they came from.
struct ChatTranscript: View {
    let message: ChatMessage
    let ink: Color
    @State private var whole = false
    var body: some View {
        if let words = message.payload.transcript, !words.isEmpty, !ChatTranscripts.shared.closed.contains(message.id) {
            VStack(alignment: .leading, spacing: 4) {
                Text("„" + words + "“").font(.subheadline).padding(.top, 6).foregroundStyle(ink.opacity(0.94)).lineLimit(whole ? nil : 8).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle()).onTapGesture { withAnimation(.smooth(duration: 0.25)) { whole.toggle() } }.accessibilityLabel("Text der Sprachnachricht: " + words)
                if let source = message.payload.transcriptSource {
                    Label(source == "device" ? "Auf dem iPhone umgewandelt" : "Mit OpenAI umgewandelt", systemImage: source == "device" ? "iphone" : "cloud").font(.system(size: 10, weight: .medium)).foregroundStyle(ink.opacity(0.6)).labelStyle(.titleAndIcon)
                }
            }.frame(maxWidth: 244).transition(.opacity.combined(with: .offset(y: -8)))
        } else if ChatTranscripts.shared.busy.contains(message.id) {
            ChatWritingLines(ink: ink).padding(.top, 8).frame(maxWidth: 244).transition(.opacity)
        }
    }
}
