import SwiftUI

struct PrivacyView: View {
    private let topics: [(String, String, String)] = [
        ("server.rack", "Euer eigener Server", "Nachrichten, Bilder, Aufnahmen und Standorte liegen auf eurem Server. Es gibt keine Werbung und keine Analyse. Die Inhalte sind nicht Ende-zu-Ende-verschlüsselt: Wer den Server betreibt, kann sie lesen."),
        ("antenna.radiowaves.left.and.right", "Live-Funk", "Deine Stimme geht nur über euren Server, während du sprichst. Danach bleibt eine Kopie im Funk-Verlauf. Die Live-Teile werden nach kurzer Zeit gelöscht."),
        ("location.fill", "Standort und Akku", "Du entscheidest, ob du sie teilst, auch im Hintergrund. Verfolgt dein Gegenüber dich live, sendet dein iPhone für einige Minuten genauer und öfter."),
        ("bell.badge.fill", "Mitteilungen", "Apple stellt sie zu und verarbeitet dafür ihren Text. Wählst du Bark oder ntfy, gilt das für den jeweiligen Dienst."),
        ("wand.and.sparkles", "ChatGPT", "Texte gehen nur an OpenAI, wenn du dich angemeldet hast und etwas fragst oder ein KI-Werkzeug nutzt."),
        ("play.tv.fill", "YouTube und Plex", "Beide erhalten beim Abspielen die üblichen Verbindungsdaten. Du kannst sie im Kino trennen.")
    ]
    var body: some View {
        List(topics, id: \.1) { topic in
            HStack(alignment: .top, spacing: 14) {
                LoveIcon(symbol: topic.0, size: 30)
                VStack(alignment: .leading, spacing: 4) {
                    Text(topic.1).font(.headline)
                    Text(topic.2).font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 6)
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Datenschutz").navigationBarTitleDisplayMode(.inline)
    }
}
