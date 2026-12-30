import SwiftUI

struct SpeechStatus: Codable, Sendable {
    var ready: Bool, automatic: Bool, hint: String
    var ownKey: Bool
    enum CodingKeys: String, CodingKey { case ready, automatic, hint; case ownKey = "own_key" }
}
extension APIClient {
    func speech() async throws -> SpeechStatus { try await execute(try request(path: "/v1/speech", method: "GET"), as: SpeechStatus.self) }
    func saveSpeech(_ body: [String: Any]) async throws -> SpeechStatus { try await execute(try request(path: "/v1/speech", method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: SpeechStatus.self) }
    /// The recording goes to your own server, which asks OpenAI. It is not kept.
    func dictate(_ file: URL) async throws -> String {
        struct Answer: Decodable { let text: String }
        var call = try request(path: "/v1/speech/dictate", method: "POST", body: Data(contentsOf: file))
        call.setValue("audio/mp4", forHTTPHeaderField: "Content-Type"); call.timeoutInterval = 100
        return try await execute(call, as: Answer.self).text
    }
}

/// One OpenAI key for both, kept only on your own server.
struct SpeechSettingsView: View {
    @Environment(AppState.self) private var app
    @State private var status: SpeechStatus?
    @State private var key = ""
    @State private var busy = false
    @State private var error: String?
    @State private var removing = false
    @AppStorage(ChatAudio.skipKey) private var skipText = false
    @AppStorage(ChatVoiceModel.hapticKey) private var haptic = true
    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.badge.mic").font(.system(size: 40)).foregroundStyle(LovePalette.pink)
                    Text("Aus Stimme wird Text").font(.title2.bold())
                    Text("Sprachnachrichten bekommen ihren Text darunter, und im Chat könnt ihr diktieren. Ein Schlüssel reicht für euch beide.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            Section { Toggle("Ganz leicht tippen beim Aufnehmen", isOn: $haptic).tint(.green).accessibilityIdentifier("voice-haptic") } header: { Text("Mikrofon-Knopf") } footer: { Text("Du spürst sofort, dass die Aufnahme beginnt. Unabhängig vom Schalter „Vibration“.") }
            Section { Toggle("Auch über Text hinweg abspielen", isOn: $skipText).tint(.green).accessibilityIdentifier("voice-skip-text") } header: { Text("Nacheinander abspielen") } footer: { Text("Direkt aufeinanderfolgende Sprachnachrichten laufen immer von selbst weiter. Eingeschaltet auch dann, wenn bis zu fünf Textnachrichten dazwischenstehen. Gilt nur für dich.") }
            if app.features?.speechEnabled != true { Section { Label("Dafür braucht euer Server die Version 12.1.0.", systemImage: "server.rack") } }
            else {
                Section {
                    if let status, status.ready { LabeledContent { Text(status.hint.isEmpty ? "Aktiv" : "Aktiv · …" + status.hint).foregroundStyle(.green) } label: { Label("Schlüssel", systemImage: "checkmark.seal.fill") } }
                    SecureField(status?.ready == true ? "Neuen Schlüssel einfügen" : "OpenAI-Schlüssel (sk-…)", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().textContentType(.none).accessibilityIdentifier("speech-key")
                    Button { save(["api_key": key.trimmingCharacters(in: .whitespacesAndNewlines)]) } label: { HStack { Text("Prüfen und für beide speichern"); if busy { Spacer(); ProgressView() } } }.disabled(busy || key.trimmingCharacters(in: .whitespacesAndNewlines).count < 20)
                    if status?.ownKey == true { Button("Schlüssel entfernen", role: .destructive) { removing = true }.disabled(busy) }
                } header: { Text("OpenAI") } footer: { Text("Der Schlüssel liegt nur auf eurem Server. Keine App bekommt ihn zurück. Du erstellst ihn auf platform.openai.com unter „API keys“; OpenAI rechnet die Nutzung über dieses Konto ab.") }
                if status?.ready == true {
                    Section { Toggle("Neue Sprachnachrichten automatisch", isOn: Binding(get: { status?.automatic ?? true }, set: { status?.automatic = $0; save(["automatic": $0]) })).disabled(busy) } footer: { Text("Gilt für euch beide. Aus: Ihr tippt bei einer Sprachnachricht auf „In Text umwandeln“.") }
                }
                Section { Text("Zum Umwandeln schickt euer Server die Aufnahme an OpenAI. Ohne Schlüssel verlässt keine Aufnahme euren Server.").font(.footnote).foregroundStyle(.secondary) }
            }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Sprachnachrichten & Text").navigationBarTitleDisplayMode(.inline)
            .task { if app.features?.speechEnabled == true { do { status = try await app.api.speech() } catch { self.error = error.localizedDescription } } }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
            .confirmationDialog("Schlüssel für euch beide entfernen?", isPresented: $removing, titleVisibility: .visible) { Button("Entfernen", role: .destructive) { save(["api_key": ""]) } } message: { Text("Vorhandene Texte bleiben. Neue Sprachnachrichten bleiben ohne Text.") }
    }
    private func save(_ body: [String: Any]) {
        busy = true
        Task {
            defer { busy = false }
            do { status = try await app.api.saveSpeech(body); key = ""; Haptics.success(); _ = await app.syncNow(showErrors: false) }
            catch { self.error = error.localizedDescription; status = (try? await app.api.speech()) ?? status }
        }
    }
}

/// Below a voice message: its words, or the button that asks for them.
struct ChatTranscript: View {
    let message: ChatMessage
    let ink: Color
    @Environment(AppState.self) private var app
    @State private var busy = false
    @State private var whole = false
    var body: some View {
        if let words = message.payload.transcript, !words.isEmpty {
            Text(words).font(.subheadline).foregroundStyle(ink.opacity(0.92)).lineLimit(whole ? nil : 6).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 236, alignment: .leading).padding(.top, 5)
                .contentShape(Rectangle()).onTapGesture { withAnimation(.smooth(duration: 0.25)) { whole.toggle() } }.accessibilityLabel("Text der Sprachnachricht: " + words)
        } else if app.features?.speechReady == true, message.seq > 0 {
            Button { convert() } label: { HStack(spacing: 5) { if busy { ProgressView().controlSize(.mini).tint(ink) } else { Image(systemName: "text.quote") }; Text(busy ? "Wird umgewandelt …" : "In Text umwandeln") }.font(.caption.weight(.medium)).foregroundStyle(ink.opacity(0.75)) }.buttonStyle(.plain).disabled(busy).padding(.top, 4)
        }
    }
    private func convert() { busy = true; Task { await ChatStore.shared.transcribe(message); busy = false } }
}
