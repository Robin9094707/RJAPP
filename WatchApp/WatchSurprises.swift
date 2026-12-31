import SwiftUI
import WatchKit

/// The same twelve scenes as on the iPhone, on the whole watch.
struct WatchSurpriseStage: View {
    let effect: SurpriseEffect
    let text: String
    let color: String?
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date.now
    var body: some View {
        SurpriseScene(effect: effect, text: text, color: color, small: true, start: start).ignoresSafeArea().toolbar(.hidden).onTapGesture { if Date.now.timeIntervalSince(start) > 2 { dismiss() } }
            .task {
                WKInterfaceDevice.current().play(.notification)
                try? await Task.sleep(for: .seconds(effect.words.start)); WKInterfaceDevice.current().play(.success)
                try? await Task.sleep(for: .seconds(max(1, effect.seconds(text) - effect.words.start + 1))); if !Task.isCancelled { dismiss() }
            }
    }
}

struct WatchSurpriseMaker: View {
    @Environment(WatchModel.self) private var model
    @State private var effect = SurpriseEffect.lanterns
    @State private var words = "Ich denk an dich"
    @State private var trying = false
    @State private var sending = false
    @State private var done = false
    @State private var id = UUID().uuidString.lowercased()
    private static let ready = ["Ich denk an dich", "Ich liebe dich", "Du fehlst mir", "Schön, dass es dich gibt", "Bis gleich"]
    var body: some View {
        List {
            Section {
                TextFieldLink(prompt: Text("Deine Worte")) { WatchTile(title: words, detail: "Tippe zum Ändern", symbol: "quote.opening", tint: LovePalette.pink) } onSubmit: { value in let clean = value.trimmingCharacters(in: .whitespacesAndNewlines); if !clean.isEmpty { words = String(clean.prefix(400)) } }
                Picker("Fertige Worte", selection: $words) { ForEach(Self.ready + (Self.ready.contains(words) ? [] : [words]), id: \.self) { Text($0).tag($0) } }.pickerStyle(.navigationLink)
            }
            Section("Szene") {
                NavigationLink { WatchScenes(effect: $effect) } label: { WatchTile(title: effect.title, detail: effect.detail, symbol: effect.symbol, tint: Color(chatRGB: effect.sky[1])) }
                Button("Ansehen", systemImage: "play.fill") { trying = true }
            }
            Section {
                Button { send() } label: { Label(done ? "Wartet auf \(model.name)" : "Bereitlegen", systemImage: done ? "checkmark" : "gift.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.coral).disabled(sending || done).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            } footer: { Text("Sie erscheint von selbst, sobald \(model.name) RJ Love öffnet. Vorher verrät nichts etwas davon.") }
            let waiting = model.prepared.filter { $0.seenAt == nil }
            if !waiting.isEmpty { Section("Liegt bereit") { ForEach(waiting) { item in WatchTile(title: item.text.isEmpty ? item.scene.title : item.text, detail: item.scene.title, symbol: item.scene.symbol, tint: Color(chatRGB: item.scene.sky[1])) } } }
        }
        .navigationTitle("Überraschung").fullScreenCover(isPresented: $trying) { WatchSurpriseStage(effect: effect, text: words, color: nil) }
        .onChange(of: words) { fresh() }.onChange(of: effect) { fresh() }
    }
    private func fresh() { if done { done = false; id = UUID().uuidString.lowercased() } }
    private func send() { sending = true; Task { if await model.surprise(effect, words, id: id) { withAnimation { done = true }; WKInterfaceDevice.current().play(.success) }; sending = false } }
}
private struct WatchScenes: View {
    @Binding var effect: SurpriseEffect
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List(SurpriseEffect.allCases) { item in
            Button { effect = item; dismiss() } label: { WatchTile(title: item.title, symbol: item.symbol, tint: Color(chatRGB: item.sky[1])) { if item == effect { Image(systemName: "checkmark").foregroundStyle(LovePalette.pink) } } }
                .listRowBackground(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: item.sky.map { Color(chatRGB: $0).opacity(0.75) }, startPoint: .leading, endPoint: .trailing)))
        }.navigationTitle("Szene")
    }
}
