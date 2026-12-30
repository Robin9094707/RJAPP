#if DEBUG
import UIKit

/// An invented conversation that contains one of everything, so the look can be judged without a second device.
@MainActor enum ChatSamples {
    static func make() -> (messages: [ChatMessage], theme: ChatTheme, pinned: [String]) {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--chat-empty") { return ([], ChatTheme(), []) }
        var list: [ChatMessage] = []
        func add(_ id: String, _ mine: Bool, _ minutes: Double, _ payload: ChatPayload, _ reactions: [ChatReaction] = [], read: Bool = true, deleted: Bool = false) {
            let date = Date.now.addingTimeInterval(-minutes * 60)
            list.append(ChatMessage(id: id, ownerID: mine ? "me" : "partner", date: date, payload: payload, reactions: reactions, pinnedAt: id == "c3" ? ChatClock.text(.now) : nil, readAt: read ? ChatClock.text(date.addingTimeInterval(40)) : nil, deliveredAt: ChatClock.text(date), deleted: deleted))
        }
        func text(_ words: String) -> ChatPayload { var payload = ChatPayload(); payload.text = words; return payload }
        func picture(_ id: String, _ width: Int, _ height: Int, _ kind: ChatAttachment.Kind, _ top: UIColor, _ bottom: UIColor, _ symbol: String) -> ChatAttachment {
            let size = CGSize(width: width, height: height)
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                let gradient = CGGradient(colorsSpace: nil, colors: [top.cgColor, bottom.cgColor] as CFArray, locations: nil)!
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width * 0.3, y: size.height), options: [])
                UIColor.white.withAlphaComponent(0.92).setFill(); UIBezierPath(ovalIn: CGRect(x: size.width * 0.62, y: size.height * 0.16, width: size.width * 0.16, height: size.width * 0.16)).fill()
                for (index, alpha) in [0.28, 0.45, 0.7].enumerated() { let y = size.height * (0.58 + 0.12 * Double(index)), hill = UIBezierPath(); hill.move(to: CGPoint(x: 0, y: y)); hill.addCurve(to: CGPoint(x: size.width, y: y - 20), controlPoint1: CGPoint(x: size.width * 0.3, y: y - 90), controlPoint2: CGPoint(x: size.width * 0.6, y: y + 70)); hill.addLine(to: CGPoint(x: size.width, y: size.height)); hill.addLine(to: CGPoint(x: 0, y: size.height)); UIColor(red: 0.10, green: 0.16, blue: 0.28, alpha: alpha).setFill(); hill.fill() }
                UIImage(systemName: symbol)?.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: size.width * 0.12, y: size.height * 0.72, width: size.width * 0.14, height: size.width * 0.13))
            }
            ChatMedia.shared.keep(image, for: id)
            return ChatAttachment(assetID: id, kind: kind, name: "Foto.jpg", mime: "image/jpeg", width: Double(width), height: Double(height), duration: kind == .video ? 74 : nil)
        }
        add("c1", false, 1500, text("Guten Morgen, Sonnenschein ☀️"))
        add("c2", true, 1498, text("Guten Morgen du 💗 Hast du gut geschlafen?"), [ChatReaction(userID: "partner", emoji: "❤️")])
        add("c3", false, 1496, text("Wie ein Murmeltier. Denkst du an die Karten für Samstag? 19:30 Uhr am Haupteingang."))
        var photo = ChatPayload(); photo.attachments = [picture("p1", 900, 1150, .image, .systemOrange, .systemPink, "heart.fill")]; photo.text = "Schau mal, der Himmel gerade!"
        add("c4", false, 190, photo, [ChatReaction(userID: "me", emoji: "😍")])
        add("c5", true, 188, text("Wow"))
        add("c6", true, 187, text("Da müssen wir unbedingt zusammen hin."))
        var reply = text("Nächstes Wochenende?"); reply.replyTo = "c6"
        add("c7", false, 185, reply)
        var grid = ChatPayload(); grid.attachments = [picture("g1", 600, 600, .image, .systemTeal, .systemIndigo, "leaf.fill"), picture("g2", 600, 600, .video, .systemPurple, .systemPink, "moon.fill"), picture("g3", 600, 600, .image, .systemYellow, .systemOrange, "sun.max.fill"), picture("g4", 600, 600, .live, .systemMint, .systemBlue, "sparkles"), picture("g5", 600, 600, .image, .systemRed, .systemPurple, "star.fill")]
        add("c8", true, 100, grid, [ChatReaction(userID: "partner", emoji: "❤️")])
        var voice = ChatPayload(); voice.attachments = [ChatAttachment(assetID: "v1", kind: .audio, name: "Sprachnachricht.m4a", mime: "audio/mp4", duration: 23, waveform: (0..<48).map { abs(sin(Double($0) * 0.55)) * (0.4 + 0.6 * abs(cos(Double($0) * 0.17))) })]
        add("c9", false, 98, voice)
        var file = ChatPayload(); file.attachments = [ChatAttachment(assetID: "f1", kind: .file, name: "Reiseplan Sommer.pdf", mime: "application/pdf", size: 842_000)]
        add("c10", true, 60, file)
        var place = ChatPayload(); place.place = ChatPlace(latitude: 51.2277, longitude: 6.7735, name: "Rheinufer", address: "40213 Düsseldorf")
        add("c11", false, 40, place)
        add("c12", true, 39, text(""), deleted: true)
        var edited = text("Bin in 10 Minuten da!"); edited.editedAt = ChatClock.text(.now)
        add("c13", true, 38, edited)
        add("c14", false, 12, text("🥰"))
        var ink = text("Ich hab eine Überraschung für dich."); ink.effect = "ink"
        add("c15", false, 11, ink)
        add("c16", false, 10, text("Mehr verrate ich nicht 🤫"))
        add("c17", true, 4, text("Jetzt bin ich aber neugierig!"), [ChatReaction(userID: "partner", emoji: "😂")])
        add("c18", true, 3, text("Kuss 💋"))
        var theme = ChatTheme()
        for argument in arguments { if argument.hasPrefix("--chat-theme=") { theme.theme = String(argument.dropFirst(13)) }; if argument.hasPrefix("--chat-backdrop=") { theme.backdrop = String(argument.dropFirst(16)) } }
        return (list, theme, ["c3"])
    }
}
#endif
