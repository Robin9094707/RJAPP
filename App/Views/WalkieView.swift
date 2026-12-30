import SwiftUI

/// "Funk": hold the big button and speak. With live radio on, the other iPhone plays the voice at once,
/// even when locked. Without it, the recording is delivered and plays when RJ Love is opened.
struct WalkieView: View {
    @Environment(AppState.self) private var app
    @State private var walkie = WalkieService.shared
    @State private var radio = RadioService.shared
    @ObservedObject private var device = DeviceStatusService.shared
    @State private var holding = false
    @State private var cancelZone = false
    private var partnerName: String { app.partner?.displayName ?? "Dein Lieblingsmensch" }

    @State private var showingHistory = false
    @State private var showingStyle = false
    @State private var showingVolume = false
    @State private var showingSounds = false
    @State private var showingPause = false
    @AppStorage("rjlove.radio-case") private var style = RadioCase.graphite
    @AppStorage("rjlove.radio-activity") private var activity = true

    var body: some View {
        RadioBody(style: style, sending: talking) {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    LovePulseDot(color: stateColor)
                    Text("RJ LOVE").font(.system(.caption, design: .rounded, weight: .heavy)).tracking(3)
                    Spacer()
                    Text(radio.enabled ? "LIVE" : "NACHRICHT").font(.system(.caption2, design: .rounded, weight: .heavy)).tracking(2).opacity(0.75)
                }.foregroundStyle(style.ink).padding(.horizontal, 6)
                RadioDisplay(partner: partnerName, state: displayState, detail: seenText, presence: app.partner?.presence,
                             ownType: device.networkType, ownDetail: device.networkDetail,
                             active: talking || radio.phase == .listening, sending: talking, lit: radio.enabled || walkie.connected,
                             level: talking && radio.phase != .talking ? walkie.level : radio.level,
                             seconds: radio.phase == .talking || radio.phase == .listening ? radio.seconds : walkie.recordDuration)
                if radio.enabled { RadioGrille(level: radio.phase == .listening ? radio.level : 0, tint: LovePalette.pink).frame(minHeight: 26, maxHeight: .infinity) } else { enableCard }
                HStack(spacing: 10) {
                    RadioKey(title: "Verlauf", symbol: "list.bullet", style: style, badge: walkie.unheard.count) { showingHistory = true }.accessibilityIdentifier("radio-history")
                    RadioKey(title: "Pause", symbol: "pause.fill", style: style, on: radio.server?.pause != nil) { showingPause = true }.accessibilityIdentifier("radio-pause")
                    RadioKey(title: "Töne", symbol: "face.smiling.inverse", style: style) { showingSounds = true }.accessibilityIdentifier("radio-sounds")
                    RadioKey(title: "Lautstärke", symbol: "speaker.wave.3.fill", style: style) { showingVolume = true }.accessibilityIdentifier("radio-volume")
                    RadioKey(title: radio.enabled ? "An" : "Aus", symbol: "power", style: style, on: radio.enabled) { Haptics.impact(.medium); Task { await radio.setEnabled(!radio.enabled) } }
                        .accessibilityLabel(radio.enabled ? "Live-Funk ausschalten" : "Live-Funk einschalten")
                }
                Text(statusLine).font(.footnote.weight(.semibold)).foregroundStyle(cancelZone ? AnyShapeStyle(Color.red) : AnyShapeStyle(style.ink.opacity(0.85)))
                    .monospacedDigit().multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                talkButton
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 14)
        .frame(maxWidth: 520).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LoveBackground())
        .chatReturn().navigationTitle("Funk")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Live-Funk", systemImage: "antenna.radiowaves.left.and.right", isOn: Binding(get: { radio.enabled }, set: { value in Task { await radio.setEnabled(value) } }))
                    Toggle("Beim Öffnen automatisch abspielen", systemImage: "play.circle", isOn: Binding(get: { walkie.autoplay }, set: { walkie.autoplay = $0 }))
                    Toggle("Laut abspielen", systemImage: "speaker.wave.3.fill", isOn: Binding(get: { walkie.loud }, set: { walkie.loud = $0 }))
                    Toggle("Funktöne", systemImage: "waveform", isOn: Binding(get: { RadioTones.shared.enabled }, set: { RadioTones.shared.enabled = $0 }))
                    Toggle("Live-Aktivität beim Funken", systemImage: "platter.filled.top.iphone", isOn: $activity)
                    Button("Funktöne und Aussehen", systemImage: "paintpalette") { showingStyle = true }
                } label: { Image(systemName: "slider.horizontal.3") }
                .accessibilityLabel("Funk einstellen")
            }
        }
        .sheet(isPresented: $showingHistory) { WalkieHistoryView(partnerName: partnerName).presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $showingStyle) { RadioStyleView() }
        .sheet(isPresented: $showingVolume) { RadioVolumeView() }
        .sheet(isPresented: $showingSounds) { RadioSoundsView() }
        .sheet(isPresented: $showingPause) { RadioPauseView() }
        .onChange(of: activity) { _, on in Task { await app.setRadioActivity(on) } }
        .onAppear { radio.screenVisible = true }
        .onDisappear { radio.screenVisible = false }
        .task(id: app.phase == .authenticated) {
            walkie.attach(app); walkie.refresh(); await radio.prepare(); await radio.refresh()
            if radio.enabled, activity { await app.showRadioActivity() }
        }
        .onChange(of: radio.enabled) { _, on in if on, activity { Task { await app.showRadioActivity() } } }
    }

    private var enableCard: some View {
        VStack(spacing: 10) {
            Text("Live sprechen, auch wenn das iPhone gesperrt ist. iOS zeigt dabei eine Funk-Anzeige.").font(.footnote).foregroundStyle(style.ink.opacity(0.9)).multilineTextAlignment(.center)
            Button { Task { await radio.setEnabled(true) } } label: { Text("Live-Funk einschalten").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("radio-enable")
        }.frame(maxHeight: .infinity)
    }
    private var displayState: String {
        if let pause = radio.server?.pause, !talking { return "Deine Funkpause bis " + JourneyText.time(pause) }
        if app.myStatus?.isQuiet == true, !talking, radio.phase != .listening { return "Du bist im Ruhemodus" }
        return stateText
    }
    private var seenText: String? {
        guard let seen = (app.partner?.presence?.updatedAt ?? app.partner?.presence?.reportedAt)?.rjDate else { return nil }
        return Date.now.timeIntervalSince(seen) < 60 ? "jetzt" : seen.formatted(.relative(presentation: .numeric, unitsStyle: .narrow))
    }
    private var stateColor: Color {
        switch radio.phase {
        case .talking, .listening: LovePalette.pink
        case .ready: radio.server?.partnerJoined == true ? .green : .orange
        case .connecting: .orange
        case .off, .unavailable: walkie.connected ? .green : .orange
        }
    }
    private var stateText: String {
        switch radio.phase {
        case .talking: return "hört dich gerade"
        case .listening: return "spricht gerade"
        case .connecting: return "Kanal wird verbunden …"
        case .ready:
            guard let state = radio.server else { return "Server gerade nicht erreichbar" }
            if !state.pushReady { return "Auf dem Server fehlt noch der Push-Schlüssel" }
            if let pause = state.partnerPause { return "Funkpause bis " + JourneyText.time(pause) }
            if state.partnerQuiet { return "ist gerade im Ruhemodus" }
            return state.partnerJoined ? "ist auf Empfang" : "hat den Live-Funk aus"
        case .off, .unavailable:
            if !walkie.connected { return "Verbinde …" }
            return partnerOnline ? "ist gerade in RJ Love" : "bekommt eine Sprachnachricht"
        }
    }

    private var partnerOnline: Bool {
        guard let presence = app.partner?.presence, presence.appState == "foreground",
              let seen = (presence.updatedAt ?? presence.reportedAt)?.rjDate else { return false }
        return Date.now.timeIntervalSince(seen) < 120
    }

    private var statusLine: String {
        if let error = radio.error ?? walkie.error { return error }
        if walkie.sending { return "Wird gefunkt …" }
        if !talking, radio.enabled, app.partner?.presence?.permissions?.radio == false { return "\(partnerName) hat den Live-Funk ausgeschaltet. Dein Funkspruch kommt als Mitteilung an." }
        if !talking, radio.server?.partnerPause != nil, let words = radio.server?.partnerPauseMessage, !words.isEmpty { return "„" + words + "“" }
        if radio.sendingSound { return "Ton wird gefunkt …" }
        if !talking, let notice = radio.notice { return notice }
        if talking {
            if cancelZone { return radio.phase == .talking ? "Loslassen: wird nicht gespeichert" : "Loslassen zum Verwerfen" }
            return "Nach oben ziehen zum Abbrechen"
        }
        return "Gedrückt halten und sprechen"
    }

    private var talking: Bool { radio.phase == .talking || walkie.recording }
    private func begin() async {
        if radio.canTalk { radio.startTalking() } else { await walkie.beginRecording() }
    }
    private func end(discarding: Bool = false) async {
        radio.stopTalking(discarding: discarding)
        guard walkie.recording else { return }
        if discarding { walkie.cancelRecording() } else { await walkie.finishRecording() }
    }
    private var talkButton: some View {
        let active = talking
        return ZStack {
            Circle().fill(.black.opacity(0.4)).frame(width: 128, height: 128)
            VoiceRings(active: active, level: radio.phase == .talking ? radio.level : walkie.level, tint: cancelZone ? .red : LovePalette.pink, size: 112)
            Circle().fill(cancelZone ? AnyShapeStyle(Color.red) : AnyShapeStyle(LovePalette.heart))
                .overlay { Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .black.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 3) }
                .overlay { VStack(spacing: 5) {
                    Image(systemName: active ? "waveform" : "mic.fill").font(.system(size: 34, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                    Text("PTT").font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(2)
                }.foregroundStyle(.white) }
                .frame(width: 112, height: 112)
                .shadow(color: active ? LovePalette.pink.opacity(0.6) : .black.opacity(0.4), radius: active ? 18 : 6, y: holding ? 1 : 5)
                .scaleEffect(holding ? 0.95 : 1)
                .animation(LoveMotion.snappy, value: holding)
        }
        .frame(height: 132)
        .contentShape(Circle())
        .opacity(walkie.sending ? 0.5 : 1)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if !holding {
                        holding = true; cancelZone = false; radio.error = nil; walkie.error = nil; Haptics.impact(.rigid)
                        Task {
                            await begin()
                            if !holding { await end() }
                        }
                    }
                    let shouldCancel = value.translation.height < -90
                    if shouldCancel != cancelZone { cancelZone = shouldCancel; Haptics.selection() }
                }
                .onEnded { _ in
                    holding = false
                    let discarding = cancelZone; cancelZone = false
                    Task { await end(discarding: discarding) }
                }
        )
        .disabled(walkie.sending)
        .accessibilityElement()
        .accessibilityLabel(active ? "Du sprichst. Doppeltippen zum Beenden" : "Funken")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            Task { if talking { await end() } else { await begin() } }
        }
        .accessibilityIdentifier("walkie-talk")
    }
}

/// Everything that was said, with playback and recall.
struct WalkieHistoryView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var walkie = WalkieService.shared
    @State private var deleting: WalkieMessage?
    let partnerName: String
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if walkie.messages.isEmpty {
                            ContentUnavailableView("Noch kein Funk", systemImage: "antenna.radiowaves.left.and.right", description: Text("Halte die Taste am Funkgerät gedrückt und sag etwas Liebes.")).padding(.top, 30)
                        }
                        ForEach(walkie.messages) { message in
                            WalkieBubble(message: message, mine: message.senderID == app.me?.id, partnerName: partnerName)
                                .id(message.id)
                                .contextMenu {
                                    Button("Abspielen", systemImage: "play.fill") { Task { await walkie.play(message) } }
                                    if message.senderID == app.me?.id {
                                        Button("Für beide zurückrufen", systemImage: "trash", role: .destructive) { deleting = message }
                                    }
                                }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(.horizontal, LoveMetrics.screenPadding).padding(.vertical, 12)
                }
                .onChange(of: walkie.messages.count) { _, _ in withAnimation(LoveMotion.gentle) { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .lovePage().navigationTitle("Funkverlauf").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .confirmationDialog("Funknachricht zurückrufen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Für beide zurückrufen", role: .destructive) { if let deleting { Task { await walkie.delete(deleting) } }; deleting = nil }
                Button("Behalten", role: .cancel) { deleting = nil }
            }
        }
    }
}

private struct WalkieBubble: View {
    @State private var walkie = WalkieService.shared
    let message: WalkieMessage
    let mine: Bool
    let partnerName: String
    private var playing: Bool { walkie.playingID == message.id }
    var body: some View {
        HStack {
            if mine { Spacer(minLength: 48) }
            Button { Task { await walkie.play(message) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(mine ? LovePalette.pink : .white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(mine ? AnyShapeStyle(Color.white) : AnyShapeStyle(LovePalette.pink)))
                    WalkieWave(seed: message.id, progress: playing ? walkie.playProgress : 0, tint: mine ? .white : LovePalette.pink)
                        .frame(height: 26)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(durationText).font(.caption.weight(.semibold)).monospacedDigit()
                        Text(statusText).font(.caption2).opacity(0.8)
                    }
                    .foregroundStyle(mine ? .white : .secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: 300)
                .background {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(mine ? AnyShapeStyle(LovePalette.heart) : AnyShapeStyle(LoveSurface.card))
                }
                .overlay(alignment: .topTrailing) {
                    if !mine && message.playedAt == nil && !playing {
                        Circle().fill(LovePalette.pink).frame(width: 10, height: 10).offset(x: 2, y: -2)
                            .accessibilityLabel("Neu")
                    }
                }
            }
            .buttonStyle(.lovePress)
            .accessibilityLabel((mine ? "Deine Funknachricht" : "Funk von \(partnerName)") + ", " + durationText + ", " + statusText)
            if !mine { Spacer(minLength: 48) }
        }
    }
    private var durationText: String {
        let seconds = max(1, Int(message.duration.rounded()))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private var statusText: String {
        let time = message.createdAt.rjDate.map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
        if mine { return time + (message.playedAt != nil ? " · gehört" : " · gesendet") }
        return time
    }
}

/// A calm, deterministic waveform per message (no audio analysis needed).
private struct WalkieWave: View {
    let seed: String
    let progress: Double
    let tint: Color
    var body: some View {
        let bars = Self.bars(for: seed)
        GeometryReader { geometry in
            HStack(alignment: .center, spacing: 2.5) {
                ForEach(bars.indices, id: \.self) { index in
                    Capsule()
                        .fill(tint.opacity(Double(index) / Double(bars.count) <= progress && progress > 0 ? 1 : 0.45))
                        .frame(width: max(2, (geometry.size.width - CGFloat(bars.count - 1) * 2.5) / CGFloat(bars.count)),
                               height: max(4, geometry.size.height * bars[index]))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
    static func bars(for seed: String) -> [CGFloat] {
        var value: UInt64 = 1469598103934665603
        for byte in seed.utf8 { value = (value ^ UInt64(byte)) &* 1099511628211 }
        return (0..<22).map { index in
            value = value &* 6364136223846793005 &+ 1442695040888963407
            let random = CGFloat((value >> 33) % 1000) / 1000
            let envelope = sin(CGFloat(index) / 21 * .pi) * 0.55 + 0.35
            return min(1, max(0.15, envelope * (0.5 + random * 0.7)))
        }
    }
}

/// Compact home card: unheard count, last message and a quick way in.
struct WalkieHomeCard: View {
    @Environment(AppState.self) private var app
    @State private var walkie = WalkieService.shared
    var compact = false
    var body: some View {
        NavigationLink { WalkieView() } label: {
            HStack(spacing: 14) {
                LoveIcon(symbol: "antenna.radiowaves.left.and.right", tint: LovePalette.pink, size: compact ? 40 : 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Funk").font(.headline).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if !walkie.unheard.isEmpty {
                    Text("\(walkie.unheard.count)").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(LovePalette.pink, in: Capsule())
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(compact ? 14 : 18)
            .loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.tileRadius + 2, style: .continuous))
        }
        .buttonStyle(.lovePress)
        .task { walkie.attach(app) }
    }
    private var subtitle: String {
        if !walkie.unheard.isEmpty { return walkie.unheard.count == 1 ? "Eine neue Nachricht wartet auf dich" : "\(walkie.unheard.count) neue Nachrichten warten" }
        if let last = walkie.messages.last, let date = last.createdAt.rjDate {
            return (last.senderID == app.me?.id ? "Du hast gefunkt · " : "Zuletzt gehört · ") + date.formatted(.relative(presentation: .named))
        }
        return RadioService.shared.enabled ? "Live-Funk ist an" : "Gedrückt halten und sprechen"
    }
}
