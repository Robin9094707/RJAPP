#if DEBUG
import UIKit

/// An invented conversation that contains one of everything, so the look can be judged without a second device.
@MainActor enum ChatSamples {
    static func events() -> [ChatEvent] {
        let arguments = ProcessInfo.processInfo.arguments
        guard !arguments.contains("--chat-empty"), !arguments.contains("--chat-plain") else { return [] }
        func event(_ kind: String, _ mine: Bool, _ minutes: Double, count: Int = 1, _ change: (inout ChatEvent.Details) -> Void = { _ in }) -> ChatEvent { var details = ChatEvent.Details(); change(&details); return ChatEvent(id: "e-" + kind + (mine ? "m" : "p"), kind: kind, ownerID: mine ? "me" : "partner", date: .now.addingTimeInterval(-minutes * 60), count: count, details: details) }
        func clip(_ mine: Bool) -> FartClip { FartClip(id: mine ? "fm" : "fp", ownerID: mine ? "me" : "partner", title: mine ? "Der leise Donner" : "Sonntagskonzert", caption: mine ? "" : "Direkt nach dem Frühstück", category: "Naturtalent", duration: 3.4, waveform: (0..<44).map { abs(sin(Double($0) * 0.4)) * (0.35 + 0.65 * abs(cos(Double($0) * 0.13))) }, sizeBytes: 1000, createdAt: ChatClock.text(.now), ratings: mine ? [FartRating(userID: "partner", overall: 4, power: 4, style: 5, comment: "Stark!", updatedAt: "")] : [], reactions: mine ? [FartReaction(userID: "partner", emoji: "😂")] : [], commentCount: mine ? 2 : 0) }
        return [event("heart", false, 1490, count: 3), event("moment", false, 1480) { $0.caption = "Unser Lieblingsplatz" }, event("fart", false, 170) { $0.clip = clip(false) }, event("question", false, 150) { $0.title = "Was war heute dein schönster Moment?"; $0.answered = false }, event("fart", true, 90) { $0.clip = clip(true) },
                event("sleep", false, 12) { $0.night = SleepSamples.night(0) }, event("call", true, 9) { $0.reason = "ended"; $0.seconds = 754 }, event("call", false, 7) { $0.reason = "missed"; $0.seconds = 0 },
                event("calendar", true, 58) { $0.title = "Konzert in der Stadt"; $0.startAt = ChatClock.text(.now.addingTimeInterval(86400 * 3)) }, event("poop", false, 45), event("photo_request", true, 5) { $0.title = "Zeig mir deine Aussicht 🌤️" }, event("lovenote", false, 36) { $0.noteKind = "signal"; $0.emoji = "💋" }]
            + (arguments.contains("--bereal") ? [event("instant", false, 2.5) { $0.picture = true; $0.pictures = [.init(id: "b1", assetID: "p1", caption: "Bitte lächeln, nur für mich 💗", capturedAt: ChatClock.text(.now.addingTimeInterval(-150)))] }, event("instant", true, 1, count: 2) { $0.picture = true; $0.pictures = [.init(id: "b2", assetID: "g3", caption: "Unser Jetzt", capturedAt: ChatClock.text(.now.addingTimeInterval(-60)), seenAt: ChatClock.text(.now)), .init(id: "b3", assetID: "g1")] }] : [])
    }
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
        voice.transcript = "Hey, ich bin gleich da. Soll ich noch Brötchen mitbringen? Ich freu mich auf dich!"; voice.transcriptSource = "device"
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
        var red = text("Mehr verrate ich nicht 🤫"); red.color = "#ff5a5f,#d7263d"; add("c16", false, 10, red)
        add("c17", true, 4, text("Jetzt bin ich aber neugierig!"), [ChatReaction(userID: "partner", emoji: "😂", big: true)])
        var green = text("Kuss 💋"); green.color = "#4cd17b,#16994b"; add("c18", true, 3, green)
        if arguments.contains(where: { $0.hasPrefix("--chat-show=format") }) {
            func rich(_ words: String, _ looks: [(String, TextLook)]) -> ChatPayload { var payload = text(words); payload.formats = looks.compactMap { part, look in let range = (words as NSString).range(of: part); return range.location == NSNotFound ? nil : TextSpan(at: range.location, count: range.length, look: look) }; return payload }
            add("x0", false, 2.9, rich("Fett, kursiv, unterstrichen und weg damit. Dünn oder extra dick?", [("Fett", TextLook(weight: "bold")), ("kursiv", TextLook(italic: true)), ("unterstrichen", TextLook(underline: true)), ("weg damit", TextLook(strike: true)), ("Dünn", TextLook(weight: "thin")), ("extra dick", TextLook(weight: "heavy"))]))
            add("x1", true, 2.8, rich("Klein, Groß, RIESIG und klassisch, rund, Maschine", [("Klein", TextLook(size: "small")), ("Groß", TextLook(size: "big")), ("RIESIG", TextLook(weight: "heavy", size: "huge")), ("klassisch", TextLook(font: "serif")), ("rund", TextLook(font: "round")), ("Maschine", TextLook(font: "mono"))]))
            add("x2", false, 2.7, rich("Welle Wackeln Hüpfen Herzschlag Tanzen Leuchten Funkeln Regenbogen", [("Welle", TextLook(effect: "wave")), ("Wackeln", TextLook(effect: "shake")), ("Hüpfen", TextLook(effect: "bounce")), ("Herzschlag", TextLook(effect: "pulse")), ("Tanzen", TextLook(effect: "dance")), ("Leuchten", TextLook(color: "#ff9500", effect: "glow")), ("Funkeln", TextLook(effect: "sparkle")), ("Regenbogen", TextLook(weight: "bold", effect: "rainbow"))]))
            add("x3", false, 2.6, rich("Heute Abend gibt es deine Lieblingspizza und danach einen Kinofilm, versprochen!", [("deine Lieblingspizza", TextLook(cover: "tap")), ("einen Kinofilm", TextLook(weight: "bold", cover: "wipe"))]))
            add("x4", true, 2.5, rich("Rot, Blau, Grün, Weiß, Verlauf von links nach rechts und Regenbogen 🌈 siehe https://www.example.com", [("Rot", TextLook(color: "#ff3b30")), ("Blau", TextLook(color: "#0a84ff")), ("Grün", TextLook(color: "#34c759")), ("Weiß", TextLook(color: "#ffffff")), ("Verlauf von links nach rechts", TextLook(weight: "bold", color: "#f9d423,#ff4e50")), ("Regenbogen", TextLook(color: "rainbow"))]))
            add("x5", false, 2.4, rich("Rot, Blau, Grün, Schwarz, Verlauf von links nach rechts", [("Rot", TextLook(color: "#ff3b30")), ("Blau", TextLook(color: "#0a84ff")), ("Grün", TextLook(color: "#34c759")), ("Schwarz", TextLook(color: "#000000")), ("Verlauf von links nach rechts", TextLook(weight: "bold", color: "#ff2d78,#7a5cff"))]))
        }
        if arguments.contains("--chat-links") {
            for (index, address) in ["https://www.youtube.com/watch?v=jNQXAC9IVRw", "https://www.tiktok.com/@scout2015/video/6718335390845095173", "https://open.spotify.com/track/4PTG3Z6ehGkBFwjybzWkR8", "https://vimeo.com/76979871"].enumerated() { add("k\(index)", index % 2 == 0, 2.5 - Double(index) * 0.5, text(address)) }
        }
        if arguments.contains("--chat-long") {
            let words = ["Ja", "Das klingt richtig gut, lass uns das am Wochenende machen, wenn wir beide Zeit haben.", "Bin gleich da 💗", "Weißt du noch, wie wir damals im Regen standen und keinen Schirm hatten? Daran musste ich heute denken, als ich an der Haltestelle war. Es war so schön mit dir, und irgendwie war das Wetter ganz egal.", "Haha", "Kannst du noch Milch mitbringen?", "Klar, mache ich!"]
            for index in 0..<400 { add("l\(index)", index % 5 < 2, 9000 - Double(index) * 18, text(words[index % 7])) }
            list.sort(by: <)
        }
        var theme = ChatTheme()
        for argument in arguments { if argument.hasPrefix("--chat-theme=") { theme.theme = String(argument.dropFirst(13)) }; if argument.hasPrefix("--chat-backdrop=") { theme.backdrop = String(argument.dropFirst(16)) } }
        return (list, theme, ["c3", "c18", "c16"])
    }
}
#endif
