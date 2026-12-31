import SwiftUI
import MapKit
import WatchKit

/// Everything that can be done with one message.
struct WatchMessageSheet: View {
    let id: String
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var big = false
    @State private var asking = false
    var body: some View {
        if let message = model.message(id) {
            let mine = message.ownerID == model.account?.userID
            ScrollView {
                VStack(spacing: 9) {
                    Text(message.date.formatted(date: Calendar.current.isDateInToday(message.date) ? .omitted : .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                        ForEach(["❤️", "😂", "😘", "👍", "😮", "😢"], id: \.self) { emoji in
                            let chosen = message.reactions.contains { $0.userID == model.account?.userID && $0.emoji == emoji }
                            Button { model.react(message, emoji, big: big); dismiss() } label: { Text(emoji).font(.system(size: big ? 30 : 24)).frame(maxWidth: .infinity, minHeight: 42).glassEffect(.regular.tint(chosen ? LovePalette.pink.opacity(0.8) : .clear).interactive(), in: Capsule()) }
                                .buttonStyle(.plain).accessibilityLabel("Mit \(emoji) reagieren").accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                    if model.features?.superReactionsEnabled == true { Toggle("Super groß", isOn: $big.animation(.spring)).font(.footnote).padding(.horizontal, 10) }
                    TextFieldLink(prompt: Text("Antwort")) { WatchTile(title: "Antworten", symbol: "arrowshape.turn.up.left.fill", tint: LovePalette.blue) } onSubmit: { model.send($0, replyTo: id); dismiss() }
                    if let place = message.payload.place { Button { WatchMaps.open(place.latitude, place.longitude, place.name ?? "Standort") } label: { WatchTile(title: "In Karten öffnen", detail: place.address, symbol: "map.fill", tint: .green) } }
                    if message.payload.items.contains(where: { $0.kind == .file }) { Text("Dateien öffnest du am iPhone.").font(.caption2).foregroundStyle(.secondary) }
                    if mine { Button { asking = true } label: { WatchTile(title: "Für beide löschen", symbol: "trash.fill", tint: .red) } }
                }.buttonBorderShape(.roundedRectangle(radius: 22)).buttonStyle(.glass)
            }
            .confirmationDialog("Nachricht für beide löschen?", isPresented: $asking, titleVisibility: .visible) { Button("Für beide löschen", role: .destructive) { model.delete(message); dismiss() }; Button("Abbrechen", role: .cancel) {} }
        } else { Text("Diese Nachricht gibt es nicht mehr.").font(.footnote).foregroundStyle(.secondary) }
    }
}

enum WatchMaps {
    static func open(_ latitude: Double, _ longitude: Double, _ name: String) {
        let item = MKMapItem(location: CLLocation(latitude: latitude, longitude: longitude), address: nil); item.name = name; item.openInMaps()
    }
}

/// Emoji and sentences that go out with one tap. Own sentences can be added.
struct WatchQuick: View {
    let send: (String, Bool) -> Void
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("rjlove.watch.sentences") private var stored = ""
    @State private var silent = false
    private static let ready = ["Ich liebe dich", "Bin gleich da", "Bin unterwegs", "Ruf dich gleich an", "Vermiss dich", "Ja, gern!", "Gerade geht es nicht", "Schlaf schön"]
    private var own: [String] { stored.split(separator: "\n").map(String.init) }
    var body: some View {
        List {
            Section {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                    ForEach(["❤️", "😘", "😂", "🥰", "👍", "🤗", "💨", "🔥"], id: \.self) { emoji in Button { go(emoji) } label: { Text(emoji).font(.system(size: 25)).frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.plain).accessibilityLabel("\(emoji) senden") }
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if model.features?.silentEnabled == true { Toggle(isOn: $silent) { Label("Leise senden", systemImage: "bell.slash.fill") } }
            Section {
                ForEach(own, id: \.self) { words in Button(words) { go(words) }.swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { stored = own.filter { $0 != words }.joined(separator: "\n") } } }
                ForEach(Self.ready, id: \.self) { words in Button(words) { go(words) } }
            }
            TextFieldLink(prompt: Text("Eigener Satz")) { Label("Eigenen Satz merken", systemImage: "plus") } onSubmit: { words in
                let clean = words.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces); if !clean.isEmpty, !own.contains(clean) { stored = ([clean] + own).joined(separator: "\n") }
            }
        }
    }
    private func go(_ words: String) { send(words, silent); dismiss() }
}

/// Recording starts at once and goes out with one tap.
struct WatchVoice: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var clip: WatchRecorder.Clip?
    @State private var sent = false
    var body: some View {
        let recorder = WatchRecorder.shared
        VStack(spacing: 8) {
            if recorder.denied { WatchMicrophone() }
            else {
                WatchMeter(levels: recorder.levels, tint: model.theme.tint).frame(height: 52)
                TimelineView(.periodic(from: .now, by: 0.2)) { _ in Text(WatchTime.text(recorder.recording ? Date.now.timeIntervalSince(recorder.since) : clip?.seconds ?? 0)).font(.title3.monospacedDigit().weight(.semibold)) }
                HStack(spacing: 14) {
                    Button { recorder.cancel(); drop(); dismiss() } label: { Image(systemName: "trash.fill").font(.title3).frame(width: 50, height: 50) }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Verwerfen")
                    Button { send() } label: { Image(systemName: "arrow.up").font(.title2.weight(.bold)).frame(width: 58, height: 58) }.buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(model.theme.tint).accessibilityLabel("Senden").accessibilityIdentifier("voice-send")
                }
            }
        }
        .task {
            if await recorder.start(limit: 300, full: { clip = recorder.stop() }) {
                while !Task.isCancelled, recorder.recording { if let api = model.api { try? await api.post("/v1/chat/typing", ["active": true, "kind": "audio"]) }; try? await Task.sleep(for: .seconds(4)) }
            }
        }
        .onDisappear { if !sent { recorder.cancel(); drop() }; if let api = model.api { Task { try? await api.post("/v1/chat/typing", ["active": false]) } } }
    }
    private func drop() { if let clip { try? FileManager.default.removeItem(at: clip.file) } }
    private func send() {
        guard let done = clip ?? WatchRecorder.shared.stop() else { model.notice = "Das war zu kurz."; dismiss(); return }
        sent = true; WatchOutbox.shared.add(WatchOutgoing(file: done.name, seconds: done.seconds, wave: done.wave)); dismiss()
    }
}
struct WatchMicrophone: View {
    var body: some View {
        VStack(spacing: 7) { Image(systemName: "mic.slash.fill").font(.title).foregroundStyle(.orange); Text("RJ Love darf das Mikrofon der Uhr noch nicht benutzen. Erlaube es in den Einstellungen der Uhr unter „Datenschutz“.").font(.footnote).multilineTextAlignment(.center) }
    }
}
/// The last seconds of sound, moving from right to left.
struct WatchMeter: View {
    let levels: [Double]
    let tint: Color
    var body: some View {
        Canvas { context, size in
            let count = Int(size.width / 5), shown = levels.suffix(count)
            for (index, value) in shown.enumerated() {
                let x = size.width - CGFloat(shown.count - index) * 5, height = max(3, size.height * value)
                context.fill(Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: 3, height: height), cornerRadius: 1.5), with: .linearGradient(Gradient(colors: [tint, .white]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 1.6)))
            }
        }.accessibilityHidden(true)
    }
}
