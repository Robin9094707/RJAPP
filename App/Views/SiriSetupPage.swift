import AppIntents
import Intents
import SwiftUI

struct SiriSetupRow: View { var body: some View { NavigationLink { SiriSetupPage() } label: { Label("Mit Siri schreiben", systemImage: "waveform") }.accessibilityIdentifier("siri-setup") } }

/// How to write without opening the app and without saying its name.
struct SiriSetupPage: View {
    @State private var status = INPreferences.siriAuthorizationStatus()
    private var name: String { SiriPeople.partner?.name ?? "Schatzi" }
    var body: some View {
        Form {
            Section {
                LabeledContent { if status == .authorized { Label("Erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else if status == .notDetermined { Button("Erlauben") { allow() } } else { Button("Einstellungen") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } } } } label: { Label("Siri", systemImage: "waveform") }
            } footer: { Text("Unter der Nachricht steht dann „Per Siri gesendet“.") }
            Section {
                words("Schreib \(name) mit RJ Love: Bin gleich da"); words("Nachricht an Schatzi")
            } header: { Text("Das geht sofort") } footer: { Text("„Schatzi“, „Schatz“ und „Liebling“ versteht Siri als Namen für RJ Love.") }
            Section {
                step(1, "Tippe unten auf „Kurzbefehle“ und wähle „Nachricht senden“."); step(2, "Lege daraus einen eigenen Kurzbefehl an."); step(3, "Nenne ihn zum Beispiel „Schreib \(name)“.")
                ShortcutsLink().shortcutsLinkStyle(.automatic).frame(maxWidth: .infinity)
            } header: { Text("Nur mit dem Namen, ganz sicher") } footer: { Text("Danach reicht „Schreib \(name)“, ohne RJ Love zu sagen. Mit der Zeit schlägt Siri RJ Love bei \(name) auch von selbst vor. Das entscheidet aber Siri.") }
        }.navigationTitle("Mit Siri schreiben").navigationBarTitleDisplayMode(.inline)
    }
    private func words(_ text: String) -> some View { Label("„\(text)“", systemImage: "quote.opening").font(.callout.weight(.medium)) }
    private func step(_ number: Int, _ text: String) -> some View { Label(text, systemImage: "\(number).circle.fill") }
    private func allow() { INPreferences.requestSiriAuthorization { answer in DispatchQueue.main.async { status = answer; SiriPeople.teach() } } }
}
