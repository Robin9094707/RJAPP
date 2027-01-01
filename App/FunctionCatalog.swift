import SwiftUI

/// The pages behind "Ich": each one can be opened from the list, from the search and from outside.
enum SettingsPage: String, CaseIterable, Hashable, Identifiable {
    case icon, home, events, look, watch, chatStorage, speech, backup, ai
    case sharing, privacy, permissions, delivery, policy, capabilities
    case account, connection, storage, setup, news
    var id: String { rawValue }
    var title: String { switch self {
    case .icon: "App-Symbol"; case .home: "Zuhause & Seitenleiste"
    case .events: "Ereignisse im Chat"; case .look: "Hintergrund & Farben"; case .chatStorage: "Chat-Medien aufräumen"; case .watch: "Apple Watch"
    case .speech: "Sprachnachrichten & Text"; case .backup: "Automatische Sicherung"; case .ai: "KI & ChatGPT"
    case .sharing: "Meine Freigaben"; case .privacy: "Privatsphäre & Verhalten"; case .permissions: "iOS-Berechtigungen"; case .delivery: "Push, Wecker & Hintergrund"; case .policy: "Datenschutz"; case .capabilities: "Funktionen auf diesem iPhone"
    case .account: "Mein Zugang"; case .connection: "Verbindung & Diagnose"; case .storage: "Gemeinsamer Speicher"; case .setup: "Einrichtung erneut ansehen"; case .news: "Neu in dieser Version"
    } }
    var symbol: String { switch self {
    case .icon: "app.fill"; case .home: "house.fill"
    case .events: "rectangle.stack.fill"; case .look: "paintpalette.fill"; case .chatStorage: "sparkles"; case .watch: "applewatch"
    case .speech: "waveform.badge.mic"; case .backup: "arrow.triangle.2.circlepath"; case .ai: "wand.and.sparkles"
    case .sharing: "location.fill"; case .privacy: "hand.raised.fill"; case .permissions: "checkmark.shield.fill"; case .delivery: "bell.badge.fill"; case .policy: "lock.shield.fill"; case .capabilities: "checkmark.seal.fill"
    case .account: "person.badge.key.fill"; case .connection: "network"; case .storage: "externaldrive.fill"; case .setup: "checklist"; case .news: "gift.fill"
    } }
    var tint: Color { switch self {
    case .look, .news, .watch, .icon: LovePalette.pink; case .home: .orange; case .events, .speech, .ai, .privacy: LovePalette.violet; case .delivery: .red; case .capabilities, .permissions: .green; case .storage: LovePalette.coral; case .setup, .chatStorage: .gray; case .policy, .account: LovePalette.blue; default: LovePalette.cyan
    } }
    /// Words somebody may type while looking for it.
    var words: String { switch self {
    case .icon: "icon symbol logo bild app name umbenennen kurzbefehl home bildschirm aussehen"; case .home: "homekit seitenleiste strich rand kamera geräte freigeben freigabe ausblenden lampe schloss apple home"
    case .events: "karten verlauf furz herz momente ausblenden abschalten"
    case .look: "design aussehen blasen farbe hintergrund foto theme himmel sonne mond sterne name vor dem profilbild kopf"; case .watch: "uhr watch handgelenk zifferblatt komplikation armbanduhr"; case .chatStorage: "speicher platz cache löschen aufräumen bilder"; case .speech: "diktieren abschrift transkript schlüssel openai sprachnachricht sprache zu text nacheinander automatisch abspielen mikrofon haptik tippen"
    case .backup: "sicherung backup wiederherstellen einstellungen"; case .ai: "chatgpt gpt künstliche intelligenz anmelden modell"; case .sharing: "standort health teilen freigabe wlan musik kopfhörer lautstärke ort"
    case .privacy: "wiedergabe fotowunsch kamera tagesrückblick abspielen süße nachricht"; case .permissions: "mikrofon mitteilungen kalender bewegung erlauben kamera berechtigung"; case .delivery: "benachrichtigung mitteilung ton wecker alarm bark ntfy push nachtruhe ruhezeit ruhe fokus kein ton stumm leise wichtig fokus"
    case .policy: "daten privat sicherheit"; case .capabilities: "gerät geht was möglich"; case .account: "passwort benutzername ändern konto"; case .connection: "server https synchronisieren debug konsole netz"
    case .storage: "limit belegt megabyte platz"; case .setup: "einrichten anleitung assistent start"; case .news: "neuigkeiten changelog was ist neu version"
    } }
}

extension HomeQuickAction {
    var words: String { switch self {
    case .home: ""
    case .wake: "wecker alarm aufwecken liebeswecker morgen"; case .together: "wünsche besondere tage gefühle stimmung für uns"; case .experience: "erleben spiele date roulette gutscheine wertschätzung danke liebe"
    case .cinema: "film youtube plex fernsehen kino serie"; case .homeKit: "homekit kamera licht szene geräte haus"; case .airplay: "fernseher apple tv widgets"; case .documents: "dateien ordner pdf unterlagen"
    case .moments: "fotos bilder album galerie erinnerungen"; case .captureMoment: "foto aufnehmen kamera"; case .instant: "bereal fotowunsch selfie"; case .studio: "furz pups archiv sammlung bilanz furzstudio"; case .recordFart: "furz aufnehmen pups notfall"
    case .playlist: "abend abspielen player"; case .journal: "tagesrückblick tag journal"; case .feed: "alle ereignisse neuigkeiten verlauf"; case .messenger: "chat nachrichten schreiben"; case .status: "status notiz pop-up ruhe nicht stören stimmung info sprechblase schlafe 24 stunden"
    case .partner: "profil kontakt profilbild vorschlagen"; case .nearby: "suchen finden uwb entfernung nähe"; case .map: "karte standort wo ist ort"; case .health: "schlaf gesundheit schritte puls herzfrequenz"; case .countdowns: "jahrestag tage zählen countdown"
    case .planner: "termin kalender planen erinnerung"; case .ritual: "abendritual dankbarkeit"; case .notes: "notiz erinnerung kalender liste"; case .live: "sperrbildschirm dynamic island live widget"; case .profile: "einstellungen ich profil profilbild ändern foto"
    case .updates: "update testflight version aktualisieren"; case .aiSummary: "ki rückblick zusammenfassung"; case .poop: "klo toilette kacken poop"; case .logPoop: "klo toilette eintragen"; case .momentMap: "fotos karte orte"
    case .walkie: "walkie talkie funken sprechen töne pause"; case .question: "frage antwort des tages"; case .diary: "tagebuch schreiben privat"; case .aiChat: "ki chatgpt fragen"; case .companion: "ki tagebuch übersicht"
    case .groupChat: "gruppe ki chatgpt zu dritt"; case .loveNotes: "malen zeichnen bild signal kuss widget"; case .timeline: "standortverlauf wege fahrten reise strecke"
    } }
    var full: String { switch self { case .studio: "Furzstudio"; case .recordFart: "Furz aufnehmen"; case .notes: "Notizen & Erinnerungen"; case .partner: "Profil"; case .profile: "Mein Profil"; case .status: "Mein Status"; case .experience: "Spiele & Gutscheine"; case .together: "Wünsche & Gefühle"; default: title } }
}

/// Functions and settings, found on the iPhone itself: that also works without a connection.
struct FunctionEntry: Identifiable {
    let id: String, title: String, symbol: String, tint: Color, words: String, place: AppPlace
    static let all: [FunctionEntry] =
        HomeQuickAction.allCases.filter { $0 != .home }.map { FunctionEntry(id: $0.rawValue, title: $0.full, symbol: $0.symbol, tint: $0.tint, words: $0.words + " " + $0.title, place: .action($0)) }
        + SettingsPage.allCases.map { FunctionEntry(id: "s-" + $0.rawValue, title: $0.title, symbol: $0.symbol, tint: $0.tint, words: $0.words, place: .setting($0)) }
        + ChatDetailsView.Tab.allCases.map { FunctionEntry(id: "t-" + $0.key, title: "Geteilt: " + $0.rawValue, symbol: $0.symbol, tint: LovePalette.blue, words: "geteilt chat " + $0.rawValue + ($0 == .tags ? " thema tag ordnen schlagwort" : $0 == .media ? " zeitleiste timeline datum" : ""), place: .shared($0)) }
        + [FunctionEntry(id: "sleep", title: "Schlaf", symbol: "moon.zzz.fill", tint: LovePalette.violet, words: "schlafen schlafindex schlafscore nacht nächte rem tiefschlaf wach aufgewacht nickerchen", place: .sleep),
            FunctionEntry(id: "numbers", title: "Unser Chat in Zahlen", symbol: "chart.bar.xaxis", tint: LovePalette.coral, words: "statistik statistiken chat zahlen wörter häufigste emojis schreibzeiten stoßtage nachrichten rekord", place: .numbers),
            FunctionEntry(id: "calls", title: "Anrufe", symbol: "phone.fill", tint: .green, words: "anrufen telefonieren telefon anruf anrufliste sprachanruf klingeln verpasst", place: .calls),
           FunctionEntry(id: "hearts", title: "Herzen & Monate", symbol: "heart.fill", tint: LovePalette.pink, words: "herz herzgedanken herzchronik beziehung monate jahrestag zähler übersicht", place: .hearts),
           FunctionEntry(id: "shortcuts", title: "Schnellzugriffe anpassen", symbol: "square.grid.2x2.fill", tint: LovePalette.coral, words: "schnellaktionen buttons knöpfe übersicht karten", place: .action(.partner)),
           FunctionEntry(id: "vibration", title: "Vibration", symbol: "iphone.radiowaves.left.and.right", tint: LovePalette.coral, words: "vibrieren haptik rütteln", place: .action(.profile)),
           FunctionEntry(id: "widgets", title: "Widgets verbinden", symbol: "widget.small", tint: LovePalette.pink, words: "widget sperrbildschirm home bildschirm", place: .setting(.delivery)),
           FunctionEntry(id: "facts", title: "Beide iPhones im Vergleich", symbol: "iphone.gen3", tint: LovePalette.cyan, words: "akku netz genaue angaben zeiten aktualisieren", place: .facts),
           FunctionEntry(id: "compare", title: "Vergleich", symbol: "hourglass", tint: LovePalette.violet, words: "bildschirmzeit bluetooth wlan netzwerk geräte umgebung nerd statistik teilen", place: .compare)]
    static func find(_ query: String) -> [FunctionEntry] {
        let wanted = FuzzyWords.words(query); guard !wanted.isEmpty else { return [] }
        return all.compactMap { entry -> (FunctionEntry, Int)? in
            let title = FuzzyWords.score(wanted, in: FuzzyWords.words(entry.title)), rest = FuzzyWords.score(wanted, in: FuzzyWords.words(entry.title + " " + entry.words))
            return rest == 0 ? nil : (entry, title * 2 + rest)
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }
}

/// The same patience with typing mistakes as on the server.
enum FuzzyWords {
    static func words(_ text: String) -> [String] {
        text.lowercased().folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "ae", with: "a").replacingOccurrences(of: "oe", with: "o").replacingOccurrences(of: "ue", with: "u").split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    /// 0 when one of the wanted words is missing.
    static func score(_ wanted: [String], in list: [String]) -> Int {
        var sum = 0
        for word in wanted {
            let best = list.map { rate(word, $0) }.max() ?? 0
            if best == 0 { return 0 }; sum += best
        }
        return sum
    }
    private static func rate(_ a: String, _ b: String) -> Int {
        if a == b { return 6 }; if b.hasPrefix(a) { return 5 }; if a.count > 2, b.contains(a) { return 3 }
        let limit = a.count > 7 ? 2 : a.count > 3 ? 1 : 0; guard limit > 0 else { return 0 }
        return distance(Array(a), Array(b), limit) || (b.count > a.count && distance(Array(a), Array(b.prefix(a.count)), limit)) ? 2 : 0
    }
    private static func distance(_ a: [Character], _ b: [Character], _ limit: Int) -> Bool {
        guard abs(a.count - b.count) <= limit else { return false }
        var before: [Int] = [], last = Array(0...b.count)
        for i in 1...max(1, a.count) {
            var row = [i]
            for j in stride(from: 1, through: b.count, by: 1) {
                var cost = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { cost = min(cost, before[j - 2] + 1) }
                row.append(cost)
            }
            before = last; last = row
        }
        return last[b.count] <= limit
    }
}
