import SwiftUI

struct WakeComposerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var message = "Guten Morgen, mein Schatz 💗"
    @State private var confirming = false
    @State private var scheduled = false
    @State private var dueAt = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now.addingTimeInterval(3600)
    @State private var sending = false
    @State private var repeatUntilAck = false
    @State private var partnerPush: PartnerPushStatus?

    var body: some View {
        NavigationStack {
            Form {
                Section("Wecknachricht") {
                    TextField("Nachricht", text: $message, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section("Zeitpunkt") {
                    Toggle("Weckruf im Voraus planen", isOn: $scheduled)
                    if scheduled { DatePicker("Weckzeit", selection: $dueAt, in: Date.now.addingTimeInterval(10)...Date.now.addingTimeInterval(30 * 86400)).datePickerStyle(.compact) }
                    Text("Der Server versendet den Weckruf zur gewählten Zeit. Das Empfänger-iPhone braucht Internet und erlaubte Mitteilungen. Ruhezeiten werden beim Versand erneut geprüft.").font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    if let partnerPush, partnerPush.quiet.active {
                        Label(partnerPush.quiet.label + " · Weckrufe derzeit gesperrt", systemImage: "moon.zzz.fill")
                    }
                    Toggle("Wiederholen, bis Schatzi bestätigt", isOn: $repeatUntilAck)
                        .disabled(partnerPush?.provider == "ntfy")
                    Label("RJ Love stellt auf dem anderen iPhone einen Wecker und schickt eine Mitteilung mit Weckton. Bark klingelt bis zu 30 Sekunden, ntfy versendet normale Hinweise. Auf Wunsch alle 45 Sekunden erneut, bis zur Bestätigung, Ruhezeit oder Zeitgrenze.", systemImage: "info.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Schatzi wecken").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Wecken") { confirming = true }
                        .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                }
            }
            .confirmationDialog(
                "Weckruf wirklich senden?",
                isPresented: $confirming,
                titleVisibility: .visible
            ) {
                Button(scheduled ? "Weckruf für diese Zeit senden" : "Ja, jetzt wecken", role: .destructive) {
                    sending = true
                    Task {
                        if await appState.sendWake(message: message, dueAt: scheduled ? dueAt : .now.addingTimeInterval(2), repeatUntilAck: repeatUntilAck) { dismiss() }
                        sending = false
                    }
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Der Weckruf wird über den gewählten Push-Dienst versendet. Die Ruhezeit deines Gegenübers hat Vorrang.")
            }
        }
        .task { if let status = try? await appState.api.externalPushStatus() { partnerPush = status.partners.first } }
        .presentationDetents([.medium, .large])
    }
}
