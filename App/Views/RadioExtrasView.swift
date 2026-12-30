import AVFoundation
import SwiftUI

@MainActor enum RadioSounds {
    /// One of your own recordings goes out over the radio.
    static func send(_ clip: FartClip, api: APIClient) async -> Bool {
        guard RadioService.shared.enabled else { return false }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            let data: Data = if let local = LocalFartStore.shared.audioURL(id: clip.id) { try Data(contentsOf: local) } else { try await api.fartAudio(id: clip.id) }
            try data.write(to: file)
            let buffer = try RadioSound.load(file)
            return await RadioService.shared.send(sound: buffer)
        } catch { RadioService.shared.error = error.localizedDescription; return false }
    }
}

struct RadioSoundsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var radio = RadioService.shared
    @State private var busy: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !radio.enabled { Label("Schalte zuerst den Live-Funk ein.", systemImage: "power").font(.subheadline).foregroundStyle(.orange) }
                    Text("Ein Tipp, und es tönt bei \(name). Ganz ohne Worte.").font(.subheadline).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 12)], spacing: 12) {
                        ForEach(RadioSound.allCases) { sound in
                            Button { play(sound.id) { sound.render() } } label: {
                                VStack(spacing: 7) {
                                    ZStack { Text(sound.emoji).font(.system(size: 38)).opacity(busy == sound.id ? 0.25 : 1); if busy == sound.id { ProgressView() } }
                                    Text(sound.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
                                }.frame(maxWidth: .infinity, minHeight: 96).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            }.buttonStyle(.lovePress)
                        }
                    }
                    if !app.farts.isEmpty {
                        Text("Aus dem Furzstudio").font(.headline)
                        VStack(spacing: 0) {
                            ForEach(app.farts.prefix(12)) { clip in
                                Button { send(clip) } label: {
                                    HStack(spacing: 12) {
                                        Text("💨").font(.title2)
                                        Text(clip.title).foregroundStyle(.primary).lineLimit(1)
                                        Spacer()
                                        if busy == clip.id { ProgressView() } else { Image(systemName: "paperplane.fill").foregroundStyle(LovePalette.pink) }
                                    }.frame(minHeight: 48).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if clip.id != app.farts.prefix(12).last?.id { Divider() }
                            }
                        }.loveCard()
                    }
                    if let error = radio.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                }.padding(18).disabled(!radio.enabled || busy != nil)
            }
            .background(LoveBackground()).navigationTitle("Töne funken").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    private func play(_ id: String, _ make: @escaping () -> AVAudioPCMBuffer?) {
        busy = id; radio.error = nil; Haptics.impact(.soft)
        Task { if let buffer = make(), await radio.send(sound: buffer) { Haptics.success() } else { Haptics.warning() }; busy = nil }
    }
    private func send(_ clip: FartClip) {
        busy = clip.id; radio.error = nil
        Task { if await RadioSounds.send(clip, api: app.api) { Haptics.success() } else { Haptics.warning() }; busy = nil }
    }
}

struct RadioVolumeView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var radio = RadioService.shared
    @State private var volume = RadioVolume.shared
    @State private var partner = 0.8
    @State private var changed = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        NavigationStack {
            Form {
                Section("Bei dir") {
                    Toggle("Beim Funken automatisch lauter", isOn: $volume.automatic)
                    level($volume.target).disabled(!volume.automatic)
                    Toggle("\(name) darf meine Lautstärke ändern", isOn: $volume.partnerMayChange)
                }
                Section {
                    Toggle("Bei Bluetooth leiser", isOn: $volume.limitsBluetooth)
                    if volume.limitsBluetooth { HStack { Text("Höchstens").foregroundStyle(.secondary); level($volume.bluetoothLimit) } }
                } header: { Label("Kopfhörer & Bluetooth", systemImage: "airpods.pro") } footer: { Text("Gilt für jeden Funkspruch, der bei dir über AirPods, andere Kopfhörer oder ein Bluetooth-Gerät ankommt. Danach ist deine Lautstärke wieder wie vorher.") }
                Section {
                    if let audio = app.partner?.presence?.audio, audio.bluetooth {
                        Label(audio.limitOn == false ? "\(name) hört gerade über \(audio.name ?? audio.title)" : "\(name) hört über \(audio.name ?? audio.title) · höchstens \(Int(((audio.limit ?? 0.4) * 100).rounded())) %", systemImage: audio.symbol).font(.footnote).foregroundStyle(LovePalette.violet)
                    }
                    if radio.server?.partnerVolumeLocked == true { Label("\(name) stellt die Lautstärke lieber selbst ein.", systemImage: "lock.fill").foregroundStyle(.secondary) }
                    else {
                        level($partner)
                        Button("Bei \(name) einstellen", systemImage: "speaker.wave.3.fill") { Task { await radio.setPartnerVolume(partner); changed = radio.error == nil } }
                        if changed { Label("Gilt ab dem nächsten Funkspruch", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.footnote) }
                        if let error = radio.error { Text(error).foregroundStyle(.orange).font(.footnote) }
                    }
                } header: { Text("Bei \(name)") } footer: { Text("RJ Love stellt das iPhone nur für den Funkspruch lauter und danach wieder zurück. Mit Kopfhörern wird nie lauter gestellt, damit nichts in den Ohren wehtut.") }
            }
            .lovePage().navigationTitle("Lautstärke").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .onAppear { radio.error = nil; partner = radio.server?.partnerVolume ?? 0.8 }
            .onDisappear { AudioRouteService.shared.refresh(); Task { await radio.shareVolume() } }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
    private func level(_ value: Binding<Double>) -> some View {
        HStack(spacing: 12) {
            Slider(value: value, in: 0.1...1, step: 0.05) { Text("Lautstärke") } minimumValueLabel: { Image(systemName: "speaker.fill") } maximumValueLabel: { Image(systemName: "speaker.wave.3.fill") }.foregroundStyle(.secondary)
            Text("\(Int((value.wrappedValue * 100).rounded())) %").font(.footnote.monospacedDigit()).frame(width: 46, alignment: .trailing)
        }
    }
}

struct RadioPauseView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var radio = RadioService.shared
    @State private var minutes = 60
    @State private var message = ""
    @State private var quiet = true
    @State private var saving = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var running: Date? { radio.server?.pause ?? app.myStatus?.radioPause }
    private let ideas = ["Bin arbeiten 💼", "Ich schlafe 😴", "Im Kino 🍿", "Beim Lernen 📚", "Bin in einem Termin", "Unterwegs, melde mich 🚗"]
    var body: some View {
        NavigationStack {
            Form {
                if let running {
                    Section {
                        Label("Pause bis " + JourneyText.time(running), systemImage: "pause.circle.fill").foregroundStyle(LovePalette.coral)
                        Button("Pause jetzt beenden", systemImage: "play.fill") { save(0) }
                    }
                }
                Section("Wie lange?") {
                    Picker("Dauer", selection: $minutes) { ForEach([15, 30, 60, 120, 240, 480], id: \.self) { Text($0 < 60 ? "\($0) Min." : "\($0 / 60) Std.").tag($0) } }.pickerStyle(.segmented)
                }
                Section {
                    TextField("Deine Worte dazu", text: $message, axis: .vertical).lineLimit(1...3).onChange(of: message) { _, value in if value.count > 120 { message = String(value.prefix(120)) } }
                    ScrollView(.horizontal) { HStack { ForEach(ideas, id: \.self) { idea in Button(idea) { message = idea; Haptics.selection() }.buttonStyle(.bordered).font(.footnote) } } }.scrollIndicators(.hidden)
                } header: { Text("Was \(name) liest") }
                Section { Toggle("Auch Mitteilungen von RJ Love stumm", isOn: $quiet) } footer: { Text("Während der Pause spricht niemand live aus deinem iPhone. Funksprüche warten im Verlauf. Wichtige Nachrichten kommen weiter an, wenn du das in den Mitteilungen erlaubst.") }
                Section { Button { save(minutes) } label: { Text(running == nil ? "Funkpause beginnen" : "Funkpause ändern").frame(maxWidth: .infinity) }.disabled(saving) }
            }
            .lovePage().navigationTitle("Funkpause").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Schließen") { dismiss() } } }
            .onAppear { if running != nil { message = app.myStatus?.radioPauseMessage ?? "" } }
        }.presentationDetents([.large]).presentationDragIndicator(.visible)
    }
    private func save(_ length: Int) { saving = true; Task { if await app.pauseRadio(minutes: length, message: message, quiet: quiet) { dismiss() }; saving = false } }
}
