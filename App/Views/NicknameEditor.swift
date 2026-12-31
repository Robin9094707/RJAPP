import SwiftUI

/// What one calls the other. It is kept on the server, so notifications and widgets use it too; the other one never sees it.
struct NicknameEditor: ViewModifier {
    @Binding var shown: Bool
    @Environment(AppState.self) private var app
    @State private var text = ""
    @State private var trouble: String?
    static var preview: Bool { ProcessInfo.processInfo.arguments.contains("--preview") }
    func body(content: Content) -> some View {
        content
            .onChange(of: shown) { _, on in if on { text = app.partner?.realName == nil ? "" : app.partner?.displayName ?? "" } }
            .alert("Spitzname", isPresented: $shown) {
                TextField(app.partner?.realName ?? app.partner?.displayName ?? "Schatzi", text: $text)
                Button("Speichern") { save(String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))) }
                if app.partner?.realName != nil { Button("Spitznamen entfernen", role: .destructive) { save("") } }
                Button("Abbrechen", role: .cancel) {}
            } message: { Text("So heißt \(app.partner?.realName ?? app.partner?.displayName ?? "Schatzi") bei dir: im Chat, in Mitteilungen und Widgets. Nur du siehst das.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { trouble != nil }, set: { if !$0 { trouble = nil } })) { Button("OK", role: .cancel) {} } message: { Text(trouble ?? "") }
    }
    private func save(_ name: String) { Task { do { try await app.setNickname(name); Haptics.success() } catch { trouble = error.localizedDescription } } }
}
