import SwiftUI

struct WhatsNewFeature: Identifiable {
    let id: String
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
}

/// One-time welcome for a new app version. Shown once per installed version (`rjlove.changelog-seen`).
struct WhatsNewView: View {
    @Environment(AppState.self) private var app

    static let features: [WhatsNewFeature] = [
        WhatsNewFeature(id: "effects14", symbol: "sparkles", tint: LovePalette.pink, title: "20 neue Effekte",
                        detail: "Amors Pfeil, Bärenumarmung, Kuscheldecke, Pummelchen, Speckliebe und viele mehr. Den Senden-Knopf gedrückt halten."),
        WhatsNewFeature(id: "effects-own", symbol: "paintbrush.pointed.fill", tint: LovePalette.violet, title: "Mach deinen eigenen Effekt",
                        detail: "Unter „Eigene“ Zeichen, Farben und Bewegung aussuchen oder mit dem Finger malen. Gespeichert, änderbar und auch auf der Uhr."),
        WhatsNewFeature(id: "effects-loved", symbol: "star.fill", tint: .orange, title: "Lieblingseffekte",
                        detail: "Ein Tipp auf den Stern, und der Effekt steht ganz vorn. Die Nachricht leuchtet jetzt passend zum Effekt mit."),
        WhatsNewFeature(id: "notice", symbol: "heart.text.square.fill", tint: LovePalette.pink, title: "Eine Notiz für deinen Schatz",
                        detail: "„Ich schlafe gerade“ oder „Mir geht’s nicht gut“: Die Notiz öffnet sich beim anderen von selbst mit dem Chat. Zu finden oben links im Chat unter „Mein Status“."),
        WhatsNewFeature(id: "send-end", symbol: "arrow.down.message.fill", tint: LovePalette.blue, title: "Senden, und du bist da",
                        detail: "Nach dem Senden landest du immer ganz unten, weich und ohne Hüpfen. Diktierte Worte kommen nicht mehr doppelt."),
        WhatsNewFeature(id: "tidy", symbol: "tag.fill", tint: LovePalette.violet, title: "Themen und Bilder aufräumen",
                        detail: "Themen umbenennen, zusammenlegen oder löschen. Eure kleinen Werke sind nach Datum geordnet und lassen sich einzeln oder alle löschen."),
        WhatsNewFeature(id: "chat-flow", symbol: "text.bubble.fill", tint: LovePalette.blue, title: "In Ruhe schreiben und lesen",
                        detail: "Der Chat reagiert schneller beim Tippen. Liest du weiter oben, kannst du dort weiterlesen, auch wenn gerade eine Nachricht ankommt."),
        WhatsNewFeature(id: "places", symbol: "house.and.flag.fill", tint: LovePalette.pink, title: "Unsere Orte",
                        detail: "Adresse suchen, Nadel und Kreis ziehen, Namen geben. Dann steht oben „Zuhause“ statt der Straße. Neue Orte bleiben still, bis ihr Mitteilungen einschaltet."),
        WhatsNewFeature(id: "place-rules", symbol: "calendar.badge.clock", tint: LovePalette.blue, title: "Nur wenn es passt",
                        detail: "Für jeden Ort wählst du Tage und Uhrzeiten. Im Urlaub legst du einfach eine Pause ein."),
        WhatsNewFeature(id: "floor", symbol: "building.2.fill", tint: LovePalette.violet, title: "Welches Stockwerk?",
                        detail: "Lässt es sich gut messen, zeigt die Karte Stockwerk und Höhe. Tippe auf „3D“, um nah ans Haus zu gehen."),
        WhatsNewFeature(id: "hush", symbol: "moon.zzz.fill", tint: LovePalette.violet, title: "Ruhezeit im Blick",
                        detail: "Hat dein Schatz Ruhe, steht das direkt im Textfeld. Vor dem Senden fragt die App kurz nach, danach schreibst du fünf Minuten einfach weiter. „Dringend“ kommt mit Ton durch."),
        WhatsNewFeature(id: "watch-place", symbol: "location.fill", tint: LovePalette.cyan, title: "Standort denkt mit",
                        detail: "Ist das iPhone leer oder liegt es zu Hause, zählt die Apple Watch. Sind beide wieder zusammen, zählt das iPhone. Die Uhr kannst du auf der Karte auch direkt fragen."),
        WhatsNewFeature(id: "depth", symbol: "faceid", tint: LovePalette.blue, title: "Geschützte Bilder, noch sicherer",
                        detail: "Die Face-ID-Kamera prüft, ob wirklich ein Gesicht nah davor ist. Fotos, Bildschirme und Handys zählen nicht."),
        WhatsNewFeature(id: "calls", symbol: "phone.fill", tint: .green, title: "Ruf doch mal an",
                        detail: "Richtige Sprachanrufe, auch wenn das iPhone gesperrt ist. Der Hörer steht oben im Chat, und während ihr sprecht, könnt ihr euch Herzen und mehr schicken."),
        WhatsNewFeature(id: "guarded", symbol: "lock.shield.fill", tint: LovePalette.violet, title: "Geschützte Fotos und Videos",
                        detail: "„Einmal ansehen“ oder dauerhaft geschützt. Zu sehen ist etwas nur, solange die Frontkamera genau ein Gesicht erkennt."),
        WhatsNewFeature(id: "fast-wish", symbol: "camera.fill", tint: LovePalette.blue, title: "Fotowunsch ohne Warten",
                        detail: "Die Kamera ist sofort da, das Foto auch. Mit neuem Sofortbild und Kameraklicken."),
        WhatsNewFeature(id: "chat-home", symbol: "message.fill", tint: LovePalette.pink, title: "Alles beginnt im Chat",
                        detail: "Die alte Übersicht ist weg. Alle Funktionen findest du im Profil, oben links im Chat."),
        WhatsNewFeature(id: "watch-calls", symbol: "applewatch", tint: LovePalette.cyan, title: "Anrufe auf der Uhr",
                        detail: "Anrufen und annehmen geht auch auf der Apple Watch, sogar ohne iPhone in der Nähe."),
        WhatsNewFeature(id: "songs", symbol: "music.note", tint: LovePalette.pink, title: "Lieder für euch zwei",
                        detail: "Musik im Chat hat jetzt einen eigenen Player. Du siehst, was dein Schatz gerade hört und an welcher Stelle, und kannst mithören."),
        WhatsNewFeature(id: "background-audio", symbol: "lock.fill", tint: LovePalette.blue, title: "Hören geht weiter",
                        detail: "Sprachnachrichten und Lieder laufen weiter, wenn du das iPhone sperrst oder die App verlässt."),
        WhatsNewFeature(id: "sticker-care", symbol: "face.smiling.inverse", tint: LovePalette.violet, title: "Sticker aufräumen",
                        detail: "Favoriten merken, Sticker löschen und wieder zurückholen. Halte dafür einen Sticker oder tippe auf „Auswählen“."),
        WhatsNewFeature(id: "calm-chat", symbol: "bubble.left.and.bubble.right.fill", tint: LovePalette.coral, title: "Ruhiger Chat",
                        detail: "Nichts hüpft mehr, wenn geschrieben oder aufgenommen wird, und beim Hochwischen bleibst du an deiner Stelle. „Offline“ erscheint nur noch mit gutem Grund."),
        WhatsNewFeature(id: "wonder", symbol: "gift.fill", tint: LovePalette.pink, title: "Eine kleine Überraschung",
                        detail: "Nur für euch zwei. Mehr wird nicht verraten, sie meldet sich von selbst."),
        WhatsNewFeature(id: "badge", symbol: "app.badge.fill", tint: .red, title: "Die Zahl stimmt wieder",
                        detail: "Am App-Symbol steht genau, wie viele Nachrichten du noch nicht gelesen hast. Nach dem Lesen ist sie weg."),
        WhatsNewFeature(id: "siri-chat", symbol: "waveform", tint: LovePalette.violet, title: "Siri kennt RJ Love als Chat",
                        detail: "Bitte einmal erlauben, wenn die App danach fragt. Danach steht sie bei Siri neben den anderen Nachrichten-Apps."),
        WhatsNewFeature(id: "compact", symbol: "photo.stack.fill", tint: LovePalette.blue, title: "Fotos und Videos schneller da",
                        detail: "Sie werden jetzt platzsparend gesendet. „Originalqualität“ geht weiter, je Nachricht oder immer in den Einstellungen unter Speicher."),
        WhatsNewFeature(id: "grow", symbol: "person.crop.circle.fill", tint: LovePalette.coral, title: "Schönere Wege",
                        detail: "Ein Tipp aufs Profilbild öffnet das Profil, und die Standortkarte wächst weich zur großen Karte."),
        WhatsNewFeature(id: "peek", symbol: "bubble.left.and.text.bubble.right.fill", tint: LovePalette.pink, title: "Chat-Vorschau in der Mitteilung",
                        detail: "Mitteilung gedrückt halten und den Chat sehen. Sprachnachrichten spielst du direkt dort ab, auch auf dem Sperrbildschirm."),
        WhatsNewFeature(id: "find", symbol: "location.fill", tint: LovePalette.blue, title: "Die neue Karte",
                        detail: "Fast wie „Wo ist“: Karte über den ganzen Bildschirm, alles Wichtige zum Hochziehen. Tipp auf die Person für Details, der Pfeil fragt nach der neuen Position."),
        WhatsNewFeature(id: "place-alert", symbol: "figure.walk.departure", tint: LovePalette.coral, title: "Sag mir einmal Bescheid",
                        detail: "Wenn der andere losgeht oder irgendwo ankommt. Die Mitteilung kommt genau einmal, und vorher kannst du sie wieder entfernen."),
        WhatsNewFeature(id: "care", symbol: "bell.badge.fill", tint: LovePalette.pink, title: "Mitteilungen füreinander",
                        detail: "Akku, länger offline, Fahrten: Ihr stellt gemeinsam ein, wer was erfährt. Zu finden im Profil und auf der Karte."),
        WhatsNewFeature(id: "companion", symbol: "figure.walk.motion", tint: LovePalette.cyan, title: "Wegbegleitung",
                        detail: "Zeig, dass du unterwegs bist und wann du ankommst. Bei der Ankunft gibt es eine kleine Überraschung."),
        WhatsNewFeature(id: "festival", symbol: "sparkles", tint: .orange, title: "Festtage und Geburtstage",
                        detail: "Silvester, Weihnachten, Ostern, Karneval und Halloween sehen jetzt auch so aus. Tragt eure Geburtstage ein!"),
        WhatsNewFeature(id: "siri", symbol: "waveform", tint: LovePalette.violet, title: "Mit Siri schreiben",
                        detail: "Unter der Nachricht steht „Per Siri gesendet“. Wie es nur mit dem Namen geht, steht in den Einstellungen unter Berechtigungen."),
        WhatsNewFeature(id: "ride", symbol: "car.fill", tint: LovePalette.blue, title: "Gute Fahrt!",
                        detail: "Losfahren, rote Ampel, Aussteigen: RJ Love merkt es jetzt viel schneller. Im Chat fährt ein kleines Auto mit, mit Dauer, Strecke und Tempo."),
        WhatsNewFeature(id: "ride-live", symbol: "road.lanes", tint: LovePalette.cyan, title: "Deine Fahrt auf dem Sperrbildschirm",
                        detail: "Die Live-Aktivität startet von selbst, auch aus der Tasche. Abschalten geht in der Zeitachse unter Einstellungen."),
        WhatsNewFeature(id: "ride-transit", symbol: "tram.fill", tint: LovePalette.violet, title: "Bus und Bahn (Versuch)",
                        detail: "Über den Fahrplan des VRR mit Linie, nächstem Halt und Gleis. Falsch geraten? Nach der Fahrt die Mitteilung gedrückt halten und ändern."),
        WhatsNewFeature(id: "arrived", symbol: "heart.fill", tint: LovePalette.pink, title: "Gut angekommen",
                        detail: "Dein Lieblingsmensch bekommt eine liebe Nachricht mit Strecke, Dauer und Verkehrsmittel."),
        WhatsNewFeature(id: "voice-heard", symbol: "ear.fill", tint: LovePalette.coral, title: "Schon angehört?",
                        detail: "An deinen Sprachnachrichten siehst du, ob sie ganz oder nur teilweise angehört wurden."),
        WhatsNewFeature(id: "run", symbol: "figure.run", tint: .orange, title: "Rennt gerade",
                        detail: "Wer länger rennt, sieht im Chat auch so aus, auf Wunsch mit dem Puls der Apple Watch."),
        WhatsNewFeature(id: "watch-only", symbol: "applewatch.radiowaves.left.and.right", tint: LovePalette.cyan, title: "iPhone aus? Uhr da?",
                        detail: "Ein stilles iPhone fällt jetzt schneller auf. Antwortet nur noch die Uhr, steht das im Chat, mit ihrem Akku und LTE oder WLAN."),
        WhatsNewFeature(id: "reached", symbol: "iphone.and.arrow.forward", tint: LovePalette.pink, title: "Wo ist es angekommen?",
                        detail: "Ganz klein unter deiner Nachricht: ein iPhone, eine Uhr oder beides."),
        WhatsNewFeature(id: "drive", symbol: "car.fill", tint: LovePalette.blue, title: "Fährt gerade Auto",
                        detail: "Fahrten werden schneller und sicherer erkannt. Danach siehst du Strecke, Dauer, Schnitt und wie der Verkehr war."),
        WhatsNewFeature(id: "watch-linked", symbol: "checkmark.applewatch", tint: LovePalette.pink, title: "Ist die Uhr verbunden?",
                        detail: "Ein Uhr-Symbol im Chat zeigt es. Im Profil unter „Apple Watch“ seht ihr beide, was auf euren Uhren erlaubt ist."),
        WhatsNewFeature(id: "from-watch", symbol: "message.fill", tint: LovePalette.cyan, title: "Per Apple Watch gesendet",
                        detail: "Das steht unter Nachrichten, die vom Handgelenk kommen."),
        WhatsNewFeature(id: "watch", symbol: "applewatch", tint: LovePalette.pink, title: "RJ Love auf der Apple Watch",
                        detail: "Chat, Sprachnachrichten, Notfallfurz, Herz und Überraschungen am Handgelenk. Ganz freiwillig: In der Watch-App auf „Installieren“ tippen, mehr nicht."),
        WhatsNewFeature(id: "watch-alone", symbol: "antenna.radiowaves.left.and.right", tint: LovePalette.blue, title: "Auch ohne iPhone",
                        detail: "Hat die Uhr WLAN oder Mobilfunk, läuft alles allein weiter, auch die Mitteilungen."),
        WhatsNewFeature(id: "watch-apart", symbol: "applewatch.radiowaves.left.and.right", tint: LovePalette.cyan, title: "Nur mit Uhr unterwegs?",
                        detail: "Ein kleines Symbol zeigt, wenn Uhr und iPhone getrennt sind. Auf der Karte wählst du, wessen Ort du siehst: automatisch, Uhr oder iPhone."),
        WhatsNewFeature(id: "surprise", symbol: "gift.fill", tint: LovePalette.pink, title: "Überraschungen",
                        detail: "Senden-Knopf gedrückt halten, „Überraschung“ antippen, Text und Szene aussuchen. Sie spielt, sobald der andere RJ Love öffnet, und vorher verrät nichts davon etwas."),
        WhatsNewFeature(id: "plan", symbol: "calendar.badge.clock", tint: LovePalette.violet, title: "Nachrichten planen",
                        detail: "Für heute Abend, morgen früh oder jeden Montag. Der Server sendet sie auch, wenn dein iPhone aus ist."),
        WhatsNewFeature(id: "silent", symbol: "bell.slash.fill", tint: LovePalette.blue, title: "Still senden",
                        detail: "Kommt an, macht aber nichts: kein Ton, keine Vibration, kein Aufleuchten."),
        WhatsNewFeature(id: "words", symbol: "text.bubble.fill", tint: LovePalette.cyan, title: "Sprachnachrichten als Text",
                        detail: "Auf das Symbol neben der Sprachnachricht tippen. Wer mag, lädt ein Modell und wandelt nur auf dem eigenen iPhone um."),
        WhatsNewFeature(id: "heard", symbol: "ear.fill", tint: LovePalette.coral, title: "Furz angehört?",
                        detail: "An jedem Furz siehst du, ob er zugestellt und wann er angehört wurde."),
        WhatsNewFeature(id: "server-storage", symbol: "externaldrive.fill", tint: LovePalette.violet, title: "Platz auf eurem Server",
                        detail: "Im Chatprofil siehst du, wer wie viel belegt, und kannst große Medien für euch beide löschen."),
        WhatsNewFeature(id: "video", symbol: "play.rectangle.fill", tint: LovePalette.blue, title: "Videos starten sofort",
                        detail: "Große Videos werden gestreamt, mit neuem Player und Bild im Bild."),
        WhatsNewFeature(id: "live", symbol: "bolt.fill", tint: .orange, title: "Alles live",
                        detail: "Bewertungen, Akku, Status, Namen und mehr ändern sich vor deinen Augen, ohne neu zu laden."),
        WhatsNewFeature(id: "fart", symbol: "cloud.fill", tint: LovePalette.violet, title: "Notfallfurz wieder ganz",
                        detail: "Die Aufnahme bricht nicht mehr nach einer halben Sekunde ab, auch wenn noch eine alte im Furzstudio liegt."),
        WhatsNewFeature(id: "reception", symbol: "cellularbars", tint: LovePalette.blue, title: "Wie gut ist der Empfang?",
                        detail: "Am WLAN- oder Mobilfunk-Symbol des anderen siehst du jetzt, ob der Empfang gut, mittel oder schwach ist."),
        WhatsNewFeature(id: "super", symbol: "burst.fill", tint: LovePalette.pink, title: "Super-Reaktionen",
                        detail: "Nachricht halten, dann ein Emoji gedrückt halten. Beim anderen füllt es den ganzen Bildschirm, sofort oder sobald der Chat wieder offen ist."),
        WhatsNewFeature(id: "paint", symbol: "paintpalette.fill", tint: LovePalette.coral, title: "Nachrichten in deiner Farbe",
                        detail: "Senden-Knopf gedrückt halten und eine Farbe aussuchen, auch zusammen mit einem Effekt."),
        WhatsNewFeature(id: "pinned", symbol: "pin.fill", tint: LovePalette.blue, title: "Nur Angeheftetes",
                        detail: "Oben auf die angeheftete Nachricht tippen, dann siehst du nur diese. „Zurück zum Chat“ bringt dich zurück."),
        WhatsNewFeature(id: "nickname", symbol: "face.smiling.inverse", tint: LovePalette.violet, title: "Spitzname",
                        detail: "Im Profil des anderen auf den Namen tippen. Er steht dann im Chat, in Mitteilungen und Widgets, und nur du siehst ihn."),
        WhatsNewFeature(id: "warmth", symbol: "thermometer.medium", tint: .orange, title: "iOS-Version und Temperatur",
                        detail: "Klein unter dem Namen im Chat und ausführlich im Vergleich."),
        WhatsNewFeature(id: "offline", symbol: "wifi.slash", tint: .red, title: "Offline? Das siehst du jetzt",
                        detail: "Hat der andere kein Internet mehr, steht es rot unter dem Namen. Deine Nachrichten reihen sich ein und kommen später von selbst an."),
        WhatsNewFeature(id: "compare", symbol: "hourglass", tint: LovePalette.violet, title: "Wer ist süchtiger?",
                        detail: "Bildschirmzeit von heute und der Woche nebeneinander im Profil. Nur die Summe, nie die Apps. Apple muss das noch freischalten, dann fragt die App euch beide noch einmal."),
        WhatsNewFeature(id: "nearby", symbol: "dot.radiowaves.left.and.right", tint: LovePalette.blue, title: "Eure Nerd-Ecke",
                        detail: "Welche Bluetooth-Geräte sind in der Nähe, welches WLAN, was hängt im Netzwerk? Jeder schaltet das selbst ein und wieder aus."),
        WhatsNewFeature(id: "battery", symbol: "battery.0percent", tint: LovePalette.coral, title: "Letzte Worte vom Akku",
                        detail: "Kurz bevor ein iPhone leer ist, bekommt der andere eine kleine Abschiedsmeldung."),
        WhatsNewFeature(id: "calm", symbol: "moon.zzz.fill", tint: LovePalette.violet, title: "Ruhe & Fokus im Chat",
                        detail: "Unter dem Namen steht, wer gerade Ruhe oder den Fokus an hat. Antippen: deine Ruhezeit für heute ausschalten oder ändern."),
        WhatsNewFeature(id: "drop", symbol: "square.and.arrow.down.on.square.fill", tint: LovePalette.cyan, title: "Einfach reinziehen",
                        detail: "Bilder, Videos und Dateien aus anderen Apps halten, zu RJ Love wechseln und im Chat loslassen. Kopieren und Einfügen geht auch."),
        WhatsNewFeature(id: "bin", symbol: "trash.fill", tint: LovePalette.coral, title: "Aufnahme leicht verwerfen",
                        detail: "Beim Aufnehmen wird das Plus zur Mülltonne. Oder kurz nach links wischen und loslassen."),
        WhatsNewFeature(id: "avatar", symbol: "person.crop.circle.fill", tint: LovePalette.pink, title: "Dein Profilbild",
                        detail: "Im Profil auf dein Bild tippen und eins aussuchen. Ihr könnt euch auch gegenseitig Bilder vorschlagen."),
        WhatsNewFeature(id: "sky", symbol: "sun.horizon.fill", tint: LovePalette.coral, title: "Der Himmel über euch",
                        detail: "Am Profilbild stehen Sonne, Wolken, Mond und Sterne, passend zur Uhrzeit. Abschaltbar unter „Hintergrund & Farben“."),
        WhatsNewFeature(id: "status", symbol: "bubble.left.fill", tint: LovePalette.violet, title: "Status mit einem Tipp",
                        detail: "Links neben dem Namen auf die kleine Blase tippen und aussuchen. Er erscheint beim anderen als Sprechblase."),
        WhatsNewFeature(id: "crop", symbol: "crop", tint: LovePalette.blue, title: "Erst zuschneiden, dann senden",
                        detail: "Vor dem Senden auf ein Bild tippen. Währenddessen steht oben „sendet Foto …“."),
        WhatsNewFeature(id: "timeline", symbol: "calendar.day.timeline.left", tint: LovePalette.cyan, title: "Alles Geteilte als Zeitleiste",
                        detail: "Fotos und Videos nach Tag, Monat oder Jahr. Wer mag, gibt Nachrichten ein Thema und findet sie so wieder."),
        WhatsNewFeature(id: "effects", symbol: "snowflake", tint: LovePalette.violet, title: "Neue Effekte",
                        detail: "Schneefall, Seifenblasen, Nordlicht, Schmetterlinge und Sonnenaufgang. Den Senden-Knopf gedrückt halten."),
        WhatsNewFeature(id: "sound", symbol: "bell.badge.fill", tint: LovePalette.coral, title: "Zuverlässig mit Ton",
                        detail: "Normale Nachrichten kommen jetzt so an wie wichtige. Jeder kann das unter „Push & Wecker“ abschalten."),
        WhatsNewFeature(id: "bereal", symbol: "camera.fill", tint: LovePalette.pink, title: "BeReal schöner",
                        detail: "Als große Karte im Chat, und du siehst, wann sie angesehen wurde."),
        WhatsNewFeature(id: "smooth", symbol: "sparkles", tint: LovePalette.blue, title: "Leichter und flüssiger",
                        detail: "Profil, Plus-Menü, Sprachnachrichten und Furzstudio reagieren schneller.")
    ]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 26) {
                hero
                VStack(spacing: 10) {
                    ForEach(Self.features) { featureRow($0) }
                }
                Label("Eure Daten, Anmeldungen, Aufnahmen und Einstellungen bleiben unverändert erhalten.", systemImage: "lock.shield.fill")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 36).padding(.bottom, 24)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { continueButton }
        .background(LoveBackground())
        .interactiveDismissDisabled()
        .accessibilityIdentifier("rj-whats-new")
    }

    private var hero: some View {
        VStack(spacing: 16) {
            Image("LaunchMark").shadow(color: .black.opacity(0.18), radius: 16, y: 8).accessibilityHidden(true)
            Text("Noch mehr\nihr zwei.").font(.loveDisplay(38, weight: .heavy)).multilineTextAlignment(.center)
            Text("RJ Love \(RJVersion.app) bringt euch noch näher zusammen.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func featureRow(_ feature: WhatsNewFeature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            LoveIcon(symbol: feature.symbol, tint: feature.tint, size: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title).font(.headline)
                Text(feature.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .loveCard()
        .accessibilityElement(children: .combine)
    }

    private var continueButton: some View {
        VStack(spacing: 8) {
            Button {
                Haptics.impact(.soft)
                app.didReadChangelog()
                // iOS asks once whether RJ Love may see that a Focus is on.
                Task { await FocusService.shared.request(after: 1); app.queuePresenceUpload(force: true) }
            } label: {
                Text("Los geht’s").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large)
            .accessibilityIdentifier("whats-new-continue")
            Text("Einiges davon braucht Server 13.14.0").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 12).padding(.bottom, 8)
        .frame(maxWidth: 620).frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// The splash content. The mark sits exactly where the system launch screen draws `LaunchMark`
/// on the same `LaunchBackground` color (full screen, ignoring safe areas), so the hand-over is seamless.
struct LoveSplashContent: View {
    var message: String?
    var showsTitle = true
    var beat: CGFloat = 1
    var glow: Double = 0
    var ring: CGFloat = 1
    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Circle()
                .fill(RadialGradient(colors: [LovePalette.blush.opacity(0.55), LovePalette.pink.opacity(0.18), .clear], center: .center, startRadius: 20, endRadius: 190))
                .frame(width: 380, height: 380)
                .opacity(glow)
            Circle()
                .strokeBorder(LovePalette.pink.opacity(0.45), lineWidth: 2)
                .frame(width: 150, height: 150)
                .scaleEffect(ring)
                .opacity(glow * Double(max(0, 2.2 - ring)) / 1.2)
            Image("LaunchMark")
                .shadow(color: LovePalette.plum.opacity(0.28), radius: 22, y: 12)
                .scaleEffect(beat)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("RJ Love").font(.loveDisplay(30, weight: .semibold))
                Text("Nur für euch zwei").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            .offset(y: showsTitle ? 120 : 132)
            .opacity(showsTitle ? 1 : 0)
            VStack {
                Spacer()
                if let message {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                    }.padding(.horizontal, 32).padding(.bottom, 56)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("RJ Love lädt. " + (message ?? ""))
    }
}

/// 7.0 opening: the mark beats once like a heart (with a soft glow and a ring of light), the name
/// rises underneath, then the whole splash opens towards you and reveals the app.
/// Skipped at once for an emergency recording; a plain fade with Reduce Motion.
struct LoveSplashOverlay: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var titleShown = false
    @State private var beat: CGFloat = 1
    @State private var glow = 0.0
    @State private var ring: CGFloat = 1
    @State private var opening = false
    @State private var hearts = 0
    var body: some View {
        ZStack {
            if visible {
                ZStack {
                    LoveSplashContent(message: nil, showsTitle: titleShown, beat: beat, glow: glow, ring: ring)
                    LoveHeartBurst(trigger: hearts, tint: LovePalette.pink).offset(y: -20)
                }
                .scaleEffect(opening ? 1.18 : 1)
                .opacity(opening ? 0 : 1)
                .transition(.identity)
            }
        }
        .allowsHitTesting(visible && !opening)
        .task {
            let start = Date.now
            if app.pendingQuickCapture != nil { visible = false; return }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.3)) { titleShown = true }
            } else {
                try? await Task.sleep(for: .milliseconds(120))
                withAnimation(.easeOut(duration: 0.16)) { beat = 1.08; glow = 1 }
                withAnimation(.easeOut(duration: 0.9)) { ring = 2.2 }
                Haptics.impact(.soft)
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.easeInOut(duration: 0.14)) { beat = 0.97 }
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.easeOut(duration: 0.14)) { beat = 1.045 }
                hearts += 1
                Haptics.impact(.light)
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.spring(duration: 0.45, bounce: 0.25)) { beat = 1; titleShown = true }
            }
            while !Task.isCancelled {
                let elapsed = Date.now.timeIntervalSince(start)
                if app.pendingQuickCapture != nil { break }
                if app.phase != .restoring && elapsed > 0.6 { break }
                // A tapped notification wants its page, not a picture.
                if app.phase != .restoring && (app.pendingNotificationRoute != nil || app.notificationDestination != nil || !app.path.isEmpty) { break }
                if elapsed > 4 { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            if reduceMotion || app.pendingQuickCapture != nil {
                withAnimation(.easeOut(duration: 0.25)) { visible = false }
            } else {
                withAnimation(.easeIn(duration: 0.28)) { opening = true }
                try? await Task.sleep(for: .milliseconds(300))
                visible = false
            }
        }
    }
}

/// Shown while a slow session restore continues after the splash: the same calm picture plus progress.
struct LoveLaunchView: View {
    let message: String
    var body: some View { LoveSplashContent(message: message) }
}
