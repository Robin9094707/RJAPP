import SwiftUI
import WatchKit

/// The emergency fart: recording runs before the screen has finished opening.
struct WatchFartRecorder: View {
    @Environment(WatchModel.self) private var model
    @State private var clip: WatchRecorder.Clip?
    @State private var kept = false
    var body: some View {
        let recorder = WatchRecorder.shared
        VStack(spacing: 6) {
            if recorder.denied { WatchMicrophone() }
            else if let clip { review(clip) }
            else { live(recorder) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .navigation) { RadialGradient(colors: [LovePalette.violet.opacity(recorder.recording ? 0.75 : 0.4), .black], center: .center, startRadius: 5, endRadius: 150) }
        .navigationTitle("Notfallfurz").navigationBarTitleDisplayMode(.inline)
        .task { if clip == nil { await begin() } }
        .onDisappear { if !kept { recorder.cancel(); drop() } }
    }
    private func begin() async { drop(); clip = nil; await WatchRecorder.shared.start(limit: 60) { finish() } }
    private func finish() { clip = WatchRecorder.shared.stop(); if clip == nil, !WatchRecorder.shared.denied { model.notice = "Das war zu kurz. Versuch es noch einmal." } }
    private func drop() { if let clip { WatchPlayer.shared.stop(); try? FileManager.default.removeItem(at: clip.file) } }
    private func live(_ recorder: WatchRecorder) -> some View {
        Button { if recorder.recording { finish() } else { Task { await begin() } } } label: {
            ZStack {
                let level = recorder.levels.last ?? 0
                ForEach(0..<3, id: \.self) { ring in Circle().stroke(LovePalette.violet.opacity(0.5 - Double(ring) * 0.14), lineWidth: 2).scaleEffect(1 + (Double(ring) + 1) * 0.11 * (0.35 + level)) }
                Circle().fill(LovePalette.wind)
                VStack(spacing: 1) {
                    Image(systemName: recorder.recording ? "stop.fill" : "wind").font(.system(size: 30, weight: .bold)).contentTransition(.symbolEffect(.replace))
                    if recorder.recording { TimelineView(.periodic(from: .now, by: 0.1)) { _ in Text(String(format: "%.1f s", locale: Locale(identifier: "de_DE"), Date.now.timeIntervalSince(recorder.since))).font(.footnote.monospacedDigit().weight(.semibold)) } }
                    else { Text("Aufnehmen").font(.footnote.weight(.semibold)) }
                }.foregroundStyle(.white)
            }.frame(width: 104, height: 104).animation(.spring(duration: 0.18), value: recorder.levels.count)
        }.buttonStyle(.plain).accessibilityLabel(recorder.recording ? "Aufnahme beenden" : "Aufnehmen").accessibilityIdentifier("fart-stop")
    }
    private func review(_ clip: WatchRecorder.Clip) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(String(format: "%.1f Sekunden Kunst", locale: Locale(identifier: "de_DE"), clip.seconds)).font(.footnote.weight(.semibold))
                Button { WatchPlayer.shared.toggle(clip.name, file: clip.file) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: WatchPlayer.shared.playing == clip.name ? "stop.fill" : "play.fill").font(.body.weight(.bold)).frame(width: 34, height: 34).background(LovePalette.wind, in: Circle())
                        TimelineView(.animation(minimumInterval: 0.08, paused: WatchPlayer.shared.playing != clip.name)) { _ in WatchBars(values: clip.wave, tint: LovePalette.violet, progress: WatchPlayer.shared.playing == clip.name ? WatchPlayer.shared.progress : 1) }.frame(height: 32)
                    }
                }.buttonStyle(.plain).accessibilityLabel("Anhören")
                Button { WatchModel.shared.path = []; send(clip, "") } label: { Label("An \(model.name) senden", systemImage: "paperplane.fill").lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.violet).accessibilityIdentifier("fart-send")
                TextFieldLink(prompt: Text("Titel")) { Label("Mit Titel senden", systemImage: "character.cursor.ibeam").frame(maxWidth: .infinity) } onSubmit: { words in send(clip, words); model.path = [] }
                Button { Task { await begin() } } label: { Label("Noch einmal", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity) }
            }.buttonStyle(.glass)
        }
    }
    private func send(_ clip: WatchRecorder.Clip, _ title: String) {
        kept = true; WatchPlayer.shared.stop(); var payload = ChatPayload(); payload.text = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        WatchOutbox.shared.add(WatchOutgoing(payload: payload, file: clip.name, seconds: clip.seconds, wave: clip.wave, fart: true))
    }
}

struct WatchFarts: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                Button { model.path.append(.record) } label: { Label("Aufnehmen", systemImage: "mic.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.violet)
                let waiting = WatchOutbox.shared.items.filter(\.fart).count
                if waiting > 0 { Label(waiting == 1 ? "Ein Furz ist unterwegs" : "\(waiting) Fürze sind unterwegs", systemImage: "paperplane").font(.caption2).foregroundStyle(.secondary) }
                if model.clips.isEmpty { Text("Hier ist noch alles still.").font(.footnote).foregroundStyle(.secondary).padding(.top, 16) }
                ForEach(model.clips) { WatchFartCard(clip: $0, mine: $0.ownerID == model.account?.userID) }
            }
        }.navigationTitle("Fürze").task { await model.loadFarts() }
    }
}

struct WatchFartCard: View {
    let clip: FartClip
    let mine: Bool
    @Environment(WatchModel.self) private var model
    @State private var open = false
    var body: some View {
        let player = WatchPlayer.shared, playing = player.playing == clip.id
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { player.toggle(clip.id, path: "/v1/farts/\(clip.id)/audio") } label: {
                    ZStack { if player.loading == clip.id { ProgressView() } else { Image(systemName: playing ? "stop.fill" : "play.fill").contentTransition(.symbolEffect(.replace)) } }.font(.body.weight(.bold)).foregroundStyle(.white).frame(width: 36, height: 36).background(LovePalette.wind, in: Circle())
                }.accessibilityLabel(playing ? "Stoppen" : "\(clip.title) abspielen")
                VStack(alignment: .leading, spacing: 0) {
                    Text((FartCategory(rawValue: clip.category)?.emoji ?? "💨") + " " + clip.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    Text((mine ? "Du" : model.name) + (clip.date.map { " · " + $0.formatted(.dateTime.day().month(.twoDigits).hour().minute()) } ?? "")).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.animation(minimumInterval: 0.08, paused: !playing)) { _ in WatchBars(values: clip.waveform, tint: LovePalette.violet, progress: playing ? player.progress : 0).frame(height: 20) }
            Button { withAnimation(.spring(duration: 0.35)) { open.toggle() } } label: {
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { star in Image(systemName: (clip.stars ?? 0) >= star ? "star.fill" : "star").foregroundStyle((clip.stars ?? 0) >= star ? .yellow : .secondary) }
                    Spacer(minLength: 4); ForEach(clip.reactions, id: \.self) { Text($0.emoji) }; if mine { state }
                }.font(.caption2).contentShape(Rectangle())
            }.accessibilityLabel(clip.stars.map { "\($0) von 5 Sternen" } ?? "Noch keine Bewertung").accessibilityHint("Zeigt Bewertung und Reaktionen")
            if open { choices.transition(.opacity.combined(with: .move(edge: .top))) }
        }
        .buttonStyle(.plain).padding(10).background(LovePalette.violet.opacity(0.2), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onChange(of: playing) { _, on in if on { Task { try? await Task.sleep(for: .seconds(0.4)); if player.playing == clip.id || clip.duration < 0.5 { model.heard(clip) } } } }
    }
    @ViewBuilder private var state: some View { if clip.heardAt != nil { Image(systemName: "ear.fill").accessibilityLabel("Angehört") } else if clip.tracked == true { Image(systemName: clip.deliveredAt != nil ? "checkmark.circle" : "checkmark").accessibilityLabel(clip.deliveredAt != nil ? "Zugestellt" : "Gesendet") } }
    private var choices: some View {
        VStack(spacing: 7) {
            if !mine { HStack { ForEach(1...5, id: \.self) { star in Button { model.rate(clip, star) } label: { Image(systemName: (clip.stars ?? 0) >= star ? "star.fill" : "star").font(.title3).foregroundStyle(.yellow).frame(maxWidth: .infinity, minHeight: 32) }.accessibilityLabel("\(star) Sterne") } } }
            HStack { ForEach(["😂", "💨", "❤️", "🏆"], id: \.self) { emoji in
                let chosen = clip.reactions.contains { $0.userID == model.account?.userID && $0.emoji == emoji }
                Button { model.react(clip, emoji) } label: { Text(emoji).font(.title3).frame(maxWidth: .infinity, minHeight: 34).background(chosen ? AnyShapeStyle(LovePalette.violet.opacity(0.7)) : AnyShapeStyle(.white.opacity(0.1)), in: Capsule()) }.accessibilityAddTraits(chosen ? .isSelected : [])
            } }
            if !clip.caption.isEmpty { Text(clip.caption).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}
