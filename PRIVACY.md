# RJ Love – Datenschutz und Datenflüsse (App 13.20.0)

**Neu in 13.20.0:** Ohne Verbindung bleiben Wegpunkte und Akkustände geschützt auf dem eigenen iPhone und gehen später nur an euren Server. Widgets und Mitteilungen melden zusätzlich Akku und Stromsparmodus. Das Widget bekommt nur die Entfernung, nie einen Ort. Antwortet euer Server nicht, ruft die App eine kleine Testseite von Apple ab, um fehlendes Internet zu erkennen; dabei gehen keine Angaben über euch mit.

**Neu in 13.11.0:** Wer seinen Standort teilt, teilt auch Höhe, Stockwerk und ob er in einem Gebäude ist. Berechnet wird das auf dem iPhone aus Luftdruck, GPS und gezählten Treppen; gesendet und gespeichert wird nur das letzte Ergebnis. Ohne Standortfreigabe wird nichts davon gemessen. Für gemeinsame Orte merkt sich der Server, wer seit wann dort ist, bis die Person geht oder die Freigabe endet.

**Neu in 13.10.1:** Beim Ansehen geschützter Bilder misst die Face-ID-Kamera zusätzlich Entfernungen. Diese Messwerte bleiben im Arbeitsspeicher, werden sofort verworfen und nie gespeichert oder gesendet. Fragt jemand nach dem Ort, kann auch die Apple Watch antworten, nur wenn der Standort geteilt wird; gespeichert wird immer nur ihr letzter Ort.

**Neu in 13.10.0:** Sprachanrufe laufen über den eigenen Server, der den Ton nur wenige Sekunden im Arbeitsspeicher weiterreicht und nie speichert. Gespeichert wird, wer wann angerufen hat und wie lange. Das Klingeln geht über Apple und enthält den Anzeigenamen. Der Ton ist auf dem Weg nur durch HTTPS geschützt, nicht Ende zu Ende verschlüsselt. Bei geschützten Bildern wertet das iPhone die Frontkamera nur auf dem Gerät aus; kein Kamerabild wird gespeichert oder übertragen. „Einmal ansehen“ löscht der Server nach dem Ansehen.

**Neu in 13.9.0:** Spielt jemand ein Lied aus dem Chat ab, sieht der andere Titel und Stelle, solange es läuft. Das steht nur im Arbeitsspeicher des eigenen Servers und wird nicht gespeichert. Gelöschte Sticker und Favoriten gelten nur für die eigene Sammlung; die Bilder im Chat bleiben.

**Neu in 13.8.0:** Fotos und Videos werden auf dem iPhone verkleinert, bevor sie zum eigenen Server gehen. Für Siri kennt das System den Anzeigenamen des Gegenübers und, wenn erlaubt, die Nachricht, die du diktierst. Die Überraschung liegt nur auf dem eigenen Server; der andere sieht deinen Teil erst, wenn beide fertig sind.

**Neu in 13.7.0:**
- **Ortsmitteilungen:** Euer Server merkt sich Ort, Umkreis und wer Bescheid bekommt. Nach der Mitteilung oder dem Entfernen ist der Eintrag weg. Beide sehen, was aussteht.
- **Wegbegleitung:** Ziel, Verkehrsmittel und geschätzte Ankunft liegen auf eurem Server. Nach der Ankunft endet sie von selbst. Die Fahrzeit rechnet Apple Karten auf dem iPhone aus; Apple bekommt dafür Start und Ziel, keinen Namen.
- **Genaue Strecke:** So dicht wie nötig für die Live-Strecke wird nur während einer erkannten Autofahrt gemessen.
- **Geburtstage** liegen nur auf eurem Server und sind für euch beide sichtbar.
- **Siri:** Was du Siri sagst, verarbeitet Apple. RJ Love merkt sich an der Nachricht, dass sie über Siri kam, und teilt iOS mit, dass du hier schreibst, ohne den Text.

**Neu in 13.6.0:**
- **Bus und Bahn (Versuch, abschaltbar):** Beginnt eine Fahrt, fragt euer Server den offenen Fahrplandienst des Verkehrsverbunds Rhein-Ruhr (openservice.vrr.de). Er schickt einen auf drei Nachkommastellen (etwa 100 Meter) gerundeten Ort, die Uhrzeit und danach nur noch Haltestellen und Linien. Namen, Konto oder Fahrtverlauf gehen nie dorthin; der VRR sieht wie jeder Webdienst die Internetadresse eures Servers. Verglichen wird auf eurem Server. Ist der Ton mit dem Auto verbunden, wird gar nicht gefragt.
- **Fahrten:** Das iPhone sagt zusätzlich, ob du fährst, stehst oder ausgestiegen bist. Zu jeder Fahrt merkt sich der Server das Verkehrsmittel, die Linie und die Halte. Das verschwindet mit der Fahrt.
- **Rennen und Puls:** Dass du rennst, folgt aus dem Bewegungssensor und nur, solange du deinen Standort teilst. Der Puls kommt nur dazu, wenn du Vitalwerte teilst. Es bleibt nur der neueste Wert.
- **Angehört:** Der Server merkt sich je Sprachnachricht den angehörten Anteil und den Zeitpunkt.
- **Schnellantwort:** An der Nachricht steht, dass sie aus einer Mitteilung kam.

**Neu in 13.5.0:** Beide sehen, ob eine Nachricht auf dem iPhone oder der Uhr angekommen ist, ob RJ Love auf der Uhr offen ist und ob sie LTE, WLAN oder das iPhone nutzt. Die Verbindungsart bleibt nur im Arbeitsspeicher des Servers. Aus den vorhandenen Fahrtpunkten wird zusätzlich die Standzeit berechnet; neue Ortsdaten entstehen nicht.

**Neu in 13.4.1:** Ist eine Uhr verbunden, sehen beide davon: wann sie sich zuletzt gemeldet hat, ihren Akku, die Versionen von watchOS und RJ Love und ob Mitteilungen, Standort, Bewegung und Mikrofon dort erlaubt sind. Der Server behält nur den neuesten Stand und löscht ihn beim Abmelden. An Nachrichten von der Uhr merkt er sich, dass sie von dort kamen.

**Neu in 13.4.0:** Die Uhr-App übernimmt die Anmeldung direkt vom eigenen gekoppelten iPhone und spricht nur mit eurem Server. Der Server merkt sich, ob Uhr und iPhone getrennt sind, den Akku der Uhr und, nur bei eingeschalteter Standortfreigabe, den letzten Ort der Uhr. Er behält davon immer nur den neuesten Stand. Schritte bleiben auf der Uhr; sie verraten ihr nur, ob sie getragen wird. Abmelden oder das Ausschalten der Standortfreigabe löscht den Ort der Uhr.

**Neu in 13.3.0:** Der Server merkt sich zusätzlich, wann ein Furz abgespielt und eine Überraschung angesehen wurde, sowie geplante Nachrichten bis zum Versand. Wer Sprachnachrichten „Auf diesem iPhone“ umwandelt, schickt die Aufnahme dafür nirgendwohin; nur der fertige Text geht an den eigenen Server. Bei „OpenAI“ schickt der eigene Server die Aufnahme zum Umwandeln an OpenAI, und zwar erst beim Antippen oder wenn jemand die Automatik einschaltet.

**Neu in 13.2.1:** Übertragen wird zusätzlich, wie gut der Empfang ist (gut, mittel, schwach).

**Neu in 13.2.0:** Übertragen werden zusätzlich die iOS-Version und die Temperaturstufe des iPhones. Ein Spitzname liegt auf eurem Server und wird nur demjenigen gezeigt, der ihn vergeben hat.

**Neu in 13.1.0:** Der „Vergleich“ ist freiwillig. Vor jeder iOS-Frage wählt man in der App aus, was der andere sehen darf; ohne Auswahl wird nichts erfasst. Bildschirmzeit: nur Sekunden pro Tag, höchstens 14 Tage, nie Apps oder Webseiten (Apple erlaubt das nur in der EU ab iOS 26.4; die iOS-Freigabe ist technisch weiter gefasst, RJ Love wertet auf dem iPhone nur die Tagessummen aus). Bluetooth: Namen, Art und Signalstärke von Geräten in der Nähe, keine Hardware-Adressen; das können auch Geräte fremder Leute sein. Netzwerk: WLAN-Name und Geräte, die sich selbst per Bonjour melden. Gespeichert wird nur der letzte Stand. Ausschalten löscht ihn sofort auf dem Server. Für die Offline-Anzeige merkt sich der Server je Person den Zeitpunkt des letzten Lebenszeichens, der letzten bestätigten Mitteilung und der letzten Antwort auf eine leise Nachfrage.

**Neu in 13.19.0:** HomeKit läuft nur auf den iPhones. Kamerabilder, Ton, HomeKit-Codes und Gerätenamen gehen nie an euren Server. Er speichert je Gerät einen Fingerabdruck (Prüfsumme aus Name, Raum, Hersteller und Modell), die Freigabe dafür, was jemand bei sich ausgeblendet hat und welcher gespeicherte Ort das Zuhause ist. Der andere erfährt daraus nur, ob jemand an diesem Ort ist. Die Freigaben gelten in RJ Love; die Rechte in Apples Home-App regelt Apple Home.

**Neu in 13.18.0:**

- **Gleise und Haltestellen:** Ist „Bus und Bahn erkennen“ an, lädt euer Server während einer Fahrt Kartenausschnitte von OpenStreetMap (overpass-api.de). Gefragt wird nur nach festen Kästchen von etwa drei mal drei Kilometern, ohne Namen, Uhrzeit oder Strecke. Der Dienst sieht die Internetadresse eures Servers. Kästchen bleiben 150 Tage gespeichert, damit selten gefragt wird. Den Vergleich macht euer Server selbst.
- **Akkuverlauf:** Der Server merkt sich die Akkustände, die er ohnehin bekommt, 400 Tage lang, zusätzlich Tageswerte. Beide sehen sie. Die maximale Kapazität steht nur dort, wenn jemand sie einträgt, und lässt sich entfernen.
- **Chat-Zahlen und „Seit dem ersten Tag“:** Gezählt wird nur auf eurem Server, ohne KI und ohne fremde Dienste. Versteckte Stellen und gelöschte Nachrichten zählen nicht mit.
- **Herkunft von Nickerchen und Schlaf:** Gespeichert werden Beginn, Ende und wodurch. Wer seinen Schlaf nicht teilt, teilt auch das nicht.
- **Ortsnamen** für Bahnhöfe und andere große Orte kommen wie bisher von Apple Karten.

**Neu in 13.17.0:** Die Schlaf-Erkennung ist ab Werk an und wird auf jedem iPhone einmal erklärt, mit der Möglichkeit, sie auszuschalten. Gelesen wird erst nach der Freigabe von iOS und watchOS. Auf den eigenen Server kommen Beginn, Ende, Phasen und Schlafindex jeder Nacht sowie Nickerchen, einmalig auch frühere Nächte aus Health bis zu zwei Jahre. Sie bleiben dort dauerhaft gespeichert und sind nur für euch zwei sichtbar. Der Puls wird zum Erkennen nur auf der Uhr ausgewertet. Ohne Uhr sendet das iPhone nachts nur, ob es gesperrt ist, seit wann es still liegt und die Schritte der letzten halben Stunde. Wer das Teilen ausschaltet, dessen Nächte sieht der andere nicht mehr.

**Neu in 13.16.0:** Die Anmeldung liegt im iCloud-Schlüsselbund der jeweiligen Person, Ende-zu-Ende-verschlüsselt durch Apple, nie das Passwort. Abmelden löscht sie dort. Ein Nickerchen sieht nur das Gegenüber. Wer die Schlaf-Erkennung selbst einschaltet, lässt die Apple Watch Schlafdaten aus Health lesen; an den eigenen Server geht nur „schläft seit“ oder „ist wach seit“.

**Neu in 13.15.0:** Für die Vorschau eines Links fragt das iPhone den jeweiligen Dienst nach Titel und Bild und merkt sich beides nur auf dem Gerät. Erst beim Antippen lädt der offizielle Player des Dienstes (zum Beispiel TikTok, YouTube, Instagram oder Facebook). Dabei gelten dessen Datenschutzregeln, er sieht die Internetadresse des iPhones und kann eigene Cookies setzen. Euer Server ist daran nicht beteiligt.

**Neu in 13.14.0:** Eigene Effekte und Favoriten liegen nur auf eurem Server. Verschickt jemand einen eigenen Effekt, steht eine Kopie davon in der Nachricht, damit er beim anderen läuft. iPhone und Uhr merken sich die Auswahl bis zum Abmelden.

**Neu in 13.13.0:** Die Notiz füreinander liegt nur auf eurem Server. Wer sie schreibt, sieht, ob und wann sie gelesen wurde. Beendet, abgelaufen oder ersetzt, wird ihr Text nicht mehr gezeigt. Bilder aus „Von Herz zu Herz“ liegen im Zwischenspeicher des iPhones und verschwinden beim Löschen und Abmelden.

**Neu in 13.0.3:** Läuft eine Ruhezeit, auch eine feste, sieht der andere, bis wann sie geht. Ob ein iPhone-Fokus an ist, wird nur gezeigt, wenn ihr es in iOS erlaubt habt; das lässt sich unter „Ruhe & Fokus“ abschalten. Welcher Fokus es ist, erfährt niemand.

**Neu in 13.0.1:** Profilbilder, Vorschläge dafür und Themen an Nachrichten liegen nur auf eurem Server und sind nur für euch beide sichtbar. Während des Sendens erfährt der andere, ob es ein Foto, ein Video oder eine Datei ist, aber nicht den Inhalt. Sonne und Mond am Profilbild berechnet das iPhone selbst; dafür wird kein Standort gesendet.

**Neu in 13.0.0:** Die Suche läuft nur auf eurem Server und auf dem iPhone, ohne KI und ohne fremde Dienste. Ereigniskarten im Chat zeigen nur, was ihr ohnehin teilt; private Tagebuchseiten bleiben auf dem iPhone.

**Neu in 12.1.0:** Sprache zu Text ist freiwillig. Tragt ihr dafür einen OpenAI-Schlüssel ein, schickt euer Server Sprachnachrichten aus dem Chat und Diktate an OpenAI und erhält Text zurück. Der Text einer Sprachnachricht wird mit der Nachricht gespeichert und mit ihr gelöscht; Diktate werden auf dem Server nicht gespeichert. Der Schlüssel liegt in einer eigenen, nur für den Server lesbaren Datei, nicht in der Datenbank, und wird nie an eine App gesendet. Ohne Schlüssel verlässt keine Aufnahme den Server. Das Chat-Widget lädt die letzten fünf Nachrichten als Kurztext über die private Widget-Adresse; Geheimtinte bleibt verborgen.

**Neu in 12.0.0:** Der Chat speichert Reaktionen, Anheftungen, Zustell- und Lesezeit, Tippanzeige (nur im Arbeitsspeicher) und das gemeinsame Design auf eurem Server. Gelöschte Nachrichten verlieren dort Text und Anhänge; es bleibt nur der Hinweis „Nachricht wurde gelöscht“. Sicherungen von vorher können sie weiter enthalten. Für „Teilen“ aus anderen Apps liegt die Anmeldung im gemeinsamen Schlüsselbund von App und Erweiterung auf diesem iPhone. Linkvorschauen lädt das iPhone direkt von der verlinkten Seite. Kopfhörerart, Gerätename und Lautstärke werden geteilt, solange „Kopfhörer und Lautstärke“ eingeschaltet ist. Das Lied aus Apple Music wird nur nach eigener Freigabe geteilt.

**Neu in 10.2.0:** Beim Öffnen und bei Standortmeldungen sendet die App eine kurze Diagnose an euren Server: Standortfreigabe, Hintergrundfreigaben, Mitteilungen, Mikrofon, Funkstatus, letzter Start durch iOS, letzter Empfang einer Mitteilung und ob die App beendet wurde. Nur das verbundene Gegenüber sieht sie.

**Neu in 10.1.0:** Zum Status gehört die Netzart (WLAN, 5G, 4G, 3G, 2G). Eine Standortanfrage weckt das andere iPhone für höchstens eine Minute und nur bei eingeschalteter Freigabe. Eigene Funktöne bleiben auf dem iPhone.

**Neu in 10.0.0:** Beim Live-Funk gehen kurze Audioteile während des Sprechens an euren Server und von dort an das andere iPhone. Eine Kopie der Aufnahme bleibt im Funk-Verlauf. Apple erhält für den Start den Anzeigenamen und eine Kennung, keinen Ton. Eigene Mitteilungen laufen über Apple und enthalten den Ereignistext, bei Bildern zusätzlich einen signierten, einen Tag gültigen Link. Beim Live-Standort sendet das iPhone für bis zu zehn Minuten genauer und öfter, sofern die Standortfreigabe eingeschaltet ist.

**Stand:** iOS-App 9.0.1, Python-Server 9.0.0. Die folgenden historischen Ergänzungen gelten im jeweils beschriebenen Kontext.

**Widgets und Hintergrundaktualisierung:** Widget-Daten liegen lokal im von iOS freigegebenen App-Group-Container. Bei einem durch iOS gestarteten Hintergrundlauf kann die App denselben authentifizierten privaten Server-Endpunkt `GET /v1/bootstrap` nutzen, den sie auch beim normalen Synchronisieren verwendet, um die angezeigten Partnerdaten zu aktualisieren. Dabei werden keine neuen Server-Endpunkte eingeführt und es wird kein zusätzlicher Standort ohne die bestehenden Freigaben erhoben. Push, Widget-Aktualisierungen und Standort sind an iOS-Berechtigungen und dessen Hintergrundregeln gebunden.

**Signierung:** Zertifikate, `.p12`-Schlüssel und die Passwörter der Signierung gehören ausschließlich in die lokale Signierungsumgebung, nicht in dieses öffentliche Repository oder in Build-Artefakte.

Details: [9.0.1 – Widgets](RELEASE-9.0.1.md), [9.0.0 – Tagebuch und Gruppenchat](RELEASE-9.0.0.md).

---

# Datenschutz-Ergänzung 4.2.0

Die Plex-Automatik übermittelt nach Verbindung Profil-Zugangstoken an euren eigenen HTTPS-Server. Er prüft die Serverberechtigung und beobachtet nur passende Sitzungen. Tokens werden ausschließlich befristet im Arbeitsspeicher gehalten, nicht in Datenbank oder Konfiguration. Titel, Filmdetails, Kinozeiten und bestätigte Anwesenheit am selben Bildschirm liegen in eurer eigenen Datenbank. Die Anwesenheitsbestätigung gilt pro Film höchstens vier Stunden; mindestens eine frische Wiedergabequelle ist erforderlich. Beide können Kino-Statistiken mit Bestätigung zurücksetzen.

Die native YouTube-Suche verwendet YouTubeKit und kommuniziert direkt mit YouTube. Google erhält dabei die üblichen Verbindungs- und Suchinformationen. Anmeldungscookies werden in einem getrennten WebKit-Speicher pro RJ-Zugang auf diesem iPhone gehalten und nicht zum RJ-Server übertragen. Die Abmeldung entfernt diesen WebKit-Speicher. Ein gemeinsamer Kino-Raum teilt Videoauswahl und Wiedergabestand mit dem Partner, aber keine Google-Anmeldedaten.

Apple Home ist optional. Erst die Aktivierung fordert die iOS-Freigabe an. Die App zeigt ausschließlich Häuser und Kameras an, die das Apple-Konto bereits nutzen darf. Kameravorschauen und Live-Ansichten gehen nicht an euren RJ-Server. Live-Kameras stoppen beim Verlassen oder Sperren. Die Auswahl des Hauses wird lokal gespeichert.

## Ergänzung 3.9 · Bark und ntfy

Der je Konto gewählte externe Push-Dienst und Apple APNs erhalten auf ausdrücklichen Wunsch vollständige Benachrichtigungsinhalte. Bark-Symbole sind öffentlich; Bildvorschauen verwenden HMAC-signierte, auf genau einen Datensatz begrenzte Links mit einem Tag Gültigkeit. Ein Zurückrufen sperrt weitere Abrufe auf eurem Server, löscht aber keine bereits heruntergeladenen Bark-Kopien. Jeder sieht nur seine eigenen Geräteschlüssel, Topic-/Zugangsdaten und privaten Automations-Webhook. Partner sehen den gewählten Dienst und den aktiven Ruhetext/-zeitraum, keine Zugangsschlüssel. Ruhezeiten werden serverseitig durchgesetzt, auch für direkte Bark-Aufrufe. Details: [RELEASE-3.9.md](RELEASE-3.9.md).

## Ergänzung 3.8

Momentvideos werden über zeitlich begrenzte, auf Datei und aktuelle Anmeldung gebundene Wiedergabelinks in Bytebereichen geladen. Die App legt dabei keine dauerhaften Videodateien an; iOS kann puffern. Die Linkschlüssel stehen nicht in den normalen Serverlogs. Abmeldung, Ablauf oder eine aufgehobene Medienfreigabe verhindern weitere Abrufe. Die Serverdatenbank speichert nur Hashes der Linkschlüssel. Vollständige Momentfotos werden erst beim Öffnen geladen; temporäre Originaldateien werden beim Verlassen entfernt. Vorschaubilder bleiben begrenzt im Arbeitsspeicher. Alte eingebettete Originalfotos werden nicht mehr in lokalen Offline-Snapshots gespeichert und bleiben auf dem Server erhalten.

Optionale Komprimierung verändert nur die hochgeladene Kopie, nicht die Originale in Apple Fotos. Der Karten-Schalter entfernt die separat geteilten Koordinaten, bereinigt unveränderte Originaldateien jedoch nicht von allen eingebetteten Metadaten. Karten verwenden Apple MapKit. Drop-Poop speichert freiwillige Texte, Zeit, Minuten, Spaßbewertung und optional einen bewusst übernommenen Standort im gemeinsamen privaten Datenbestand. Keine automatische Erfassung und kein Toilettenhintergrundtracking. Kontrollzentrum, Widget und Kurzbefehl öffnen einen zu bestätigenden Eintrag. Diese Daten werden nicht für den KI-Rückblick verwendet. Beziehungsmonate werden aus dem bereits hinterlegten Beziehungsbeginn berechnet.

## Ergänzung 3.6

Es kann pro Konto nur ein unbeantworteter ausgehender Fotowunsch gespeichert werden. Zurückrufen markiert diesen Wunsch serverseitig als gelöscht und beendet seine weitere Beantwortbarkeit. Alte überzählige offene Wünsche werden beim Upgrade auf den neuesten je Absender begrenzt; fertige Fotos bleiben erhalten. Vor einer Kameraaufnahme prüft die App den noch offenen Auftrag. Die Oberfläche ändert keine vorhandenen Freigaben und erfasst keine zusätzlichen Daten.

## Ergänzung 3.5.1

Bei aktiver Kamera-Unterstützung der Nahsuche verwaltet Nearby Interaction die AR-Kamera intern. Es gibt keine zusätzliche Kameraaufzeichnung oder SceneKit-Vorschau. Nur der Mess- und Kalibrierzustand erscheint in der Suchansicht; keine Kamerabilder werden gespeichert oder auf den Server geladen. Beim Verlassen der Suchansicht wird die kameraaktive Sitzung beendet; eine ausdrücklich erlaubte Suche im Hintergrund wird ohne Kamera neu aufgebaut.

## Ergänzung 3.5

Tagesrückblick und Feed verwenden ausschließlich eure bereits gespeicherten Inhalte. Der Tagesabruf sendet die UTC-Grenzen des auf dem iPhone gewählten Kalendertags an den privaten Server. Neue Bewegungs-, Aufenthalts- oder Health-Verläufe werden dafür nicht aufgezeichnet. Der Abendrückblick erscheint optional beim Öffnen ab 19 Uhr; kein dauerhafter Hintergrundprozess und keine zusätzliche tägliche Push-Mitteilung.

Abendrituale speichern pro Konto und Kalendertag drei freiwillige Texte auf eurem privaten Server. Beiträge sind sofort für beide sichtbar; nur der Verfasser kann seinen Beitrag ändern oder löschen. Nicht gesendete Entwürfe liegen lokal, getrennt nach Server, Konto und Tag. Die Nahsuche-Diagnose enthält Funktionszustände, iOS-/App-Version und Systemfehler, aber keine UWB-Tokens oder Positionen. Diagnose wird nur auf ausdrückliches Teilen über das iOS-Teilen-Menü weitergegeben.

## Ergänzung 3.4

Health-Leserechte werden auf jedem iPhone separat über iOS angefragt. Die bestehenden Weitergabe-Schalter bleiben beim Update erhalten. Aktivität, Schlaf und Vitalwerte sind weiterhin getrennt abschaltbar. Die Vitalwerte-Kategorie umfasst jetzt auch Körpergewicht, Blutdruck, Körper-/Handgelenktemperatur und Cardiofitness; vor dem Erweitern der Leserechte erklärt die App diese zusätzlichen Kategorien. Nur in Health tatsächlich vorhandene und freigegebene Daten können erscheinen. Die App schreibt keine Health-Daten.

Bei aktivierter Schlaffreigabe wird eine Zusammenfassung der letzten Hauptnacht inklusive aufgezeichneter Phasenintervalle, Quellenname und bis zu 13 vorherigen Nächten auf eurem privaten Server gespeichert und mit dem Partner geteilt. Der RJ-Schlafindex ist eine eigene Schätzung, kein medizinischer Wert und kein Originalwert von Apple. Einzelne Vitalwerte behalten ihr Messdatum (bis zu 30 Tage alt). Heute summierte Aktivität und der Zeitpunkt des Abgleichs werden getrennt benannt. Ausschalten der Weitergabe entfernt die Kategorie beim nächsten erfolgreichen Status-Upload.

Bewegung kann Erkennungssicherheit und den Beginn der erkannten Aktivität teilen. Die optionale Kamera-Unterstützung der Nahsuche läuft sichtbar in der geöffneten Suchansicht; sie speichert oder überträgt keine Kamerabilder. Beim Verlassen der Ansicht wird die Kamera pausiert. Ein fehlender Kamerafortschritt führt zur normalen UWB-Messung. Die Auswahl einer IPA liest nur die ausdrücklich gewählte Datei und erstellt eine temporäre Uploadkopie, die anschließend entfernt wird.

## Ergänzung 3.3

Kommentare zur Duftpost werden mit Verfasser und Serverzeit im privaten Datenbestand gespeichert. Ein getrenntes Aktivitätsprotokoll enthält zuletzt bestätigte App-Öffnung, Vordergrundkontakt und erfolgreichen Hintergrundabgleich. Diese Zeiten sind innerhalb eures verbundenen Paars sichtbar. Ein Hintergrundabruf wird nicht als App-Öffnung ausgewiesen. Jahrestag und Countdowns bleiben im gemeinsamen privaten Datenbestand; die freiwillig gewählten Widget-Inhalte werden über die bestehende App Group lokal bereitgestellt.

## Ergänzung 3.2

Neue Momente und BeReals können freiwillig Aufnahmeorte speichern. Bei importierten Medien wird ein verfügbarer Original-Aufnahmeort verwendet; eine Geräteposition wird nicht als historischer Aufnahmeort ausgegeben. Status und Ruhezeiten werden auf dem privaten Server gespeichert. Optional aktivierte Hintergrund-Ortung arbeitet unabhängig von Live-Aktivitäten und zeigt die iOS-Standortanzeige. Keine stille Kameraaufnahme im Hintergrund.

> Version 3.1: Persönliche Startseiten werden je Konto gespeichert. Fotowünsche verwenden eine sichtbare sofortige Kameraaufnahme. Eine aktiv gestartete UWB-Suche kann mit Live-Aktivität höchstens 15 Minuten im Hintergrund fortgesetzt werden; keine Suche auf einem geschlossenen Partnergerät starten.

# Aktuelle Änderungen 3.0

Walkie-Talkie, Push-to-Talk und die eigene Face-ID-Sperre sind entfernt. Süße Sprachnachrichten werden beim Öffnen auf Wunsch mit der eingestellten Medienlautstärke abgespielt; die automatische Wiedergabe ist zunächst eingeschaltet und abschaltbar. App-Öffnung und erste Nachrichtenöffnung werden gespeichert. Fotowünsche sind zunächst eingeschaltet und abschaltbar; die Kamera ist sichtbar, benötigt iOS-Zustimmung und nimmt im sichtbaren Vordergrund nach Freigabe ohne Countdown ein Foto auf. Keine Hintergrundkamera. Das aufgenommene Foto wird automatisch geteilt und lässt sich vom Aufnehmenden zurückrufen.

Neue Furze teilen einen verfügbaren frischen Aufnahmeort standardmäßig. Der Aufnahmeort-Schalter ist abschaltbar; fehlende Systemfreigaben werden nicht umgangen. Lokale Kopien von Furzen bleiben unabhängig von späteren Serverlöschungen erhalten. Fotos, Videos und Live-Photo-Bestandteile liegen als authentifiziert abrufbare Dateien auf dem eigenen Server; Backups enthalten diese Dateien. Kein Cloud-Analyse- oder Transkriptionsdienst und keine Ende-zu-Ende-Verschlüsselung.

Nur verknüpfte RJ-Love-Termine und Aufgaben werden mit Apple Kalender/Erinnerungen abgeglichen. Exakte Herzzeitpunkte werden ab 3.0 gespeichert; alte Tageszähler werden nicht in erfundene Einzelereignisse umgewandelt. Private Feather-Quelladressen erlauben ausschließlich Abruf der freigegebenen App-IPA und ihres Icons; bei Bedarf neu erzeugen und dadurch widerrufen.

Die nachfolgenden Abschnitte beschreiben die bisherigen Datenformate und Aufbewahrung. Angaben zu Walkie-Talkie und eigener App-Sperre gelten ausschließlich für Versionen bis 2.4; sie sind in 3.0 entfernt.

# Datenschutz — RJ Love 3.0

RJ Love ist für RJ und Partner vorgesehen. Kein Tracking-SDK, keine Werbung und keine Analyseplattform. Inhalte sind nicht Ende-zu-Ende-verschlüsselt; der Betreiber eures eigenen Servers kann sie lesen. HTTPS schützt die Übertragung.

## Einrichtung und Freigaben

Die geführte Einrichtung fragt die benötigten Systemberechtigungen einzeln ab. Danach sind Standort, Health-Kategorien und WLAN-Name als App-Freigaben eingeschaltet. iOS entscheidet weiterhin, welche Daten tatsächlich zugänglich sind; eine Ablehnung wird nicht umgangen. Einstellungen lassen sich jederzeit einzeln ausschalten und werden bei späteren Starts beibehalten. Health erlaubt getrennte Weitergabe von Aktivität, Schlaf und Vitalwerten. Kalender werden nicht vollständig ausgelesen oder hochgeladen. Fotos werden über Apples geschützten Systembildwähler ausgewählt. Die Nahbereichssuche fragt erst bei der tatsächlichen Verbindung beider Geräte nach ihrer Freigabe. Fokus-Status wird weder angefragt noch geteilt.

Ein neuer vollständiger Status ersetzt den alten. Abschalten einer Kategorie entfernt deren zuvor geteilte Werte beim nächsten erfolgreichen Upload. Bereits offline gespeicherte Kopien verschwinden beim nächsten Abgleich; ein ausgeschaltetes Gerät kann nicht aus der Ferne bereinigt werden.

## Zugang und private Daten

Passwörter liegen serverseitig als gesalzene scrypt-Hashes, Sitzungstokens als Hashes vor. Auf dem iPhone liegt das Token im Schlüsselbund, für Hintergrundempfang nach dem ersten Entsperren zugänglich, seit 13.16.0 zusätzlich im iCloud-Schlüsselbund. Offline-Snapshots nutzen iOS-Dateischutz. Eine eigene Face-ID-/Gerätecode-Sperre gibt es in 3.0 nicht mehr; eine von iOS angebotene App-Sperre kann unabhängig davon genutzt werden.

Eine neue Anmeldung widerruft die alte Sitzung desselben Kontos und entfernt deren Push- und Nahbereichsregistrierungen. Beim nächsten Kontakt erhält das alte Gerät HTTP 401 und löscht seine lokale Sitzung sowie den Widget-Snapshot. Bis dahin können vorhandene Offlinedaten noch sichtbar sein.

Geteilte Texte und Positionen liegen in SQLite auf eurem Server; Audio, Fotos und Videos im separaten Medienverzeichnis. APNs nutzt Apple für Benachrichtigungen und zulässige Hintergrundhinweise. Ab 3.9 enthalten Bark-/ntfy-Hinweise die vollständigen jeweiligen Ereignistexte, einschließlich geteilter Nachrichtentexte. Bark erhält außerdem passende Symbole und gegebenenfalls signierte Bildvorschau-URLs. Es wird kein gesamter Health-/Positionsverlauf übertragen. Diese Push-Integration nutzt keine Ende-zu-Ende-Verschlüsselung. Geheime Topics, APNs-Schlüssel, Konfiguration, Logs und Backups vertraulich behandeln.

UWB-Tokens werden dem Gegenüber bis zu 20 Sekunden vermittelt und beim Beenden der Suche oder Sitzungswechsel entfernt. Normale gemeinsame Einträge verwenden serverseitig eine Löschmarkierung. Frühere SQLite-Seiten und externe Sicherungen können gelöschte Bytes weiter enthalten.

## Duftpost und Schnittarchiv

Das Mikrofon wird in der Einrichtung oder beim ersten Aufnehmen angefragt. Die sichtbare Aufnahme startet nur durch deine Aktion; iOS zeigt den Mikrofonindikator. Das Widget öffnet die App und startet nach Freigabe eine Aufnahme. Clips sind auf 60 Sekunden begrenzt, beim Wechsel in den Hintergrund wird gestoppt. Ein Entwurf bleibt mit Dateischutz lokal. Erst „Duftpost senden“ lädt ihn hoch. Ein Upload-Fehler behält den Entwurf.

Audio wird authentifiziert geladen; es gibt keine öffentlichen Audio-Links. Geteilte Duftpost wird nicht automatisch abgespielt. Nur der Eigentümer darf schneiden, umbenennen und löschen; nur das Gegenüber darf bewerten. Das Original und jede spätere Schnittversion bleiben bewusst im Serverarchiv erhalten. „Löschen“ entfernt das gesamte aktive Aufnahmeverzeichnis einschließlich aller Fassungen sowie Bewertungen und Reaktionen aus den Tabellen. Bestehende Backups bleiben erhalten. Schnittvorschauen verwenden vorübergehende lokale Dateien, die beim Schließen entfernt werden. Abmeldung entfernt lokale Recorder-Entwürfe.

Sterne sind Spaßbewertungen; die Wellenform zeigt Aufnahmepegel, keinen objektiven Geruch oder Qualitätswert. Die Aufnahme-Live-Aktivität zeigt nur den Recorderstatus.

## Backups

Der integrierte Backup-Befehl erstellt ein Archiv aus konsistentem Datenbank-Snapshot, Mediendateien und Konfiguration. Es ist nicht zusätzlich verschlüsselt und kann sensible Inhalte und Zugangskonfiguration enthalten. Der Betreiber bestimmt Speicherort, Aufbewahrung und externe Verschlüsselung. Extern abgelegte APNs-Privatschlüssel separat sichern. Details: [RELEASE-2.2.md](RELEASE-2.2.md).

## Zustellungsdiagnose ab 2.3

Geräteregistrierung speichert zusätzlich die Bundle-ID und, falls auslesbar, die Signing-Team-ID zur Prüfung der APNs-Zuordnung. APNs-Zustellungsdiagnosen enthalten Status, Fehlergrund und Zeitpunkt, keine Provider-Schlüssel oder Gerätetokens; sie werden nach sieben Tagen gelöscht. Weckrufbestätigungen speichern AlarmKit-Planungsstatus und Fehlergrund. Der eigenständige Hintergrundabruf lädt nur Weckaufträge und Erinnerungen. Das Profil wird ausschließlich aus dem eigenen installierten App-Bundle gelesen.

## Duftstudio 2.4

Aufnahmezeit, selbst gewählte Situation und optional ausdrücklich mitgesendeter Aufnahmeort werden als Metadaten gespeichert. Orte lassen sich später vom eigenen Eintrag entfernen; bereits externe Backups bleiben unverändert. Die Karte ruft Kartendaten über Apple MapKit ab. Sprüche werden lokal ausgewählt. Die Versionsprüfung übermittelt App-Version und Protokollgeneration an euren eigenen Server. Die automatische APNs-Erkennung liest ausschließlich konfigurierte Schlüsselpfade, definierte Umgebungsvariablen und die beschriebenen Schlüsseldateien im Konfigurations-/Push-Ordner. Private Schlüssel werden niemals an die App übertragen.

## Optionaler KI-Rückblick (3.7)

Ohne eingerichteten OpenAI-Zugang am privaten Server und Freigabe beider Personen wird kein Moment an OpenAI übertragen. Eine Zusammenfassung wird ausschließlich auf ausdrücklichen Tipp für einen gewählten Tag erstellt. Übertragen werden bis zu 60 begrenzte Momenttexte mit Anzeigenamen, Medienart, Aufnahmezeiten und Quellen-IDs. Keine Mediendateien, Chatnachrichten, Kommentare, Health-Werte oder GPS-Koordinaten. Selbst eingegebene Beschreibungen können persönliche Angaben enthalten. Schlüssel bleiben auf dem Server und werden weder an die App geliefert noch protokolliert. Antworten werden mit store:false angefordert; darüber hinaus gelten die API-Datenbedingungen des verwendeten OpenAI-Kontos. Die KI kann sich irren und bewertet keine Beziehung.

Gespeicherte Rückblicke liegen im privaten Servercache, werden bei Freigabeentzug gelöscht und nach 90 Tagen bei der nächsten Erstellung bereinigt. Originalmomente bleiben erhalten. Die Erstellung ist begrenzt und unveränderte Tage werden wiederverwendet. Temporäre Playlist-Dateien liegen auf dem iPhone; abgespielte Dateien und die restlichen Dateien einer beendeten Playersitzung werden entfernt. Eigene Schnellzugriffe liegen unter den bereits vorhandenen, personenbezogenen Startseiten-Einstellungen am Server.



## Optionale Medienfunktionen ab 4.0.0

YouTube wird erst nach Bestätigung in der App geladen. RJ Love verwendet YouTube API Services (IFrame Player und optional YouTube Data API v3). Die Nutzung bindet an die [YouTube-Nutzungsbedingungen](https://www.youtube.com/t/terms). Es gilt auch [Googles Datenschutzerklärung](https://policies.google.com/privacy). Google erhält beim Laden/Abspielen unter anderem IP-Adresse, Geräte-/Browserinformationen und Videoauswahl und kann eigene Cookies verwenden. YouTube lässt sich im Kino deaktivieren. Eine Google-Anmeldung ist optional und öffnet den Systembrowser; RJ Love fragt kein Google-Passwort ab. Sie gibt nur Lesezugriff auf den eigenen YouTube-Kanal und Playlists.

Plex wird freiwillig über den offiziellen Plex-PIN-Login verbunden. Plex-Passwörter werden nicht verarbeitet. Tokens für beide Dienste liegen getrennt je privatem RJ-Server und RJ-Benutzer im iOS-Schlüsselbund; es gibt keine automatische Weitergabe an den Partner. Google-OAuth-Code/State und gerade erhaltene Tokens liegen vor der Abholung durch das berechtigte iPhone kurzzeitig im Server-Arbeitsspeicher. Langfristige Google-/Plex-Kontotokens werden nicht in der gemeinsamen Datenbank gespeichert. Konto trennen löscht die lokalen Kontotokens; Google-Widerruf wird online versucht. Die Berechtigung kann zusätzlich bei [Google](https://myaccount.google.com/permissions) oder in den autorisierten Geräten bei Plex entzogen werden.

Gemeinsames Schauen ist ausdrücklich auswählbar. Gespeichert werden zusätzliche Medienräume (Dienst, gewählte Video-ID/Titel, Eigentümer, Wiedergabezustand, Timer), Beitritte/Heartbeats und die Summe gemeldeter gemeinsamer Wiedergabezeit. Der Partner sieht den ausgewählten Inhalt und den gemeinsamen Raum, nicht private Playlists, Kontotokens oder die gesamte Plex-Bibliothek. YouTube-Titel/Video-IDs abgelaufener Räume werden beim nächsten Raumabruf nach 30 Tagen entfernt. Statistikwerte sind appinterne Näherungswerte. Die bisherige Datenspeicherung bleibt unverändert.

Eine zeitweise Plex-Filmfreigabe vermittelt nur die ausgewählte Datei über euren eigenen RJ-Server. Der benötigte Plex-Zugang wird für höchstens vier Stunden im Arbeitsspeicher gehalten und nach Widerruf, Raumende bzw. Serverneustart unbrauchbar. Der Partner bekommt nur ein sitzungsgebundenes Ticket. Bereits gepufferte Daten können nach Widerruf noch kurz abspielen. Zugriffslogs enthalten weder diese Medien-Tickets noch OAuth-Callback-Parameter.

Der AirPlay-Fernseher kann die von euch gewählten Partnerinformationen und Momente für Anwesende sichtbar machen. Es werden nur bereits freigegebene Statusinformationen verwendet. Die TV-Ansicht beim Abmelden schließen; keine automatische Wiedergabe sensibler privater Bibliotheken. Weitere Details und Einrichtung: [Release 4.0.0](RELEASE-4.0.0.md).


## Ergänzungen in 4.1.0

Die Standardsuche zeigt die echte YouTube-Webseite in Apples SFSafariViewController. Google verarbeitet die Webanmeldung und Abos selbst. RJ Love kann diese Browserdaten, Cookies und Kennwörter nicht lesen. Erst die ausdrücklich gewählte native Teilen-Aktion übergibt die aktuelle Video-URL und deren Seitentitel an den gemeinsamen Player. Auf unterschiedlichen iPhones sind die Browser-Anmeldungen getrennt; auf demselben iPhone folgt die YouTube-Webanmeldung nicht automatisch einem Wechsel des RJ-Love-Benutzers. Native optionale API-Playlists bleiben getrennt im bisherigen Schlüsselbundverfahren. Die Webanmeldung/Premium-Rechte werden nicht automatisch in den eingebetteten Player übertragen.

YouTube-Räume verbinden beide Partner automatisch, wenn die Funktion aktiviert wurde. Geteilt werden weiterhin nur ausgewähltes Video, Titel und Wiedergabestatus, nicht private Abos oder Anmeldedaten. Die automatische lokale Verbindung lässt sich ausschalten. Die Aufnahme in einen Raum zählt allein noch keine Schauzeit.

AirPlay-Layouts werden lokal je RJ-Server und RJ-Benutzer gespeichert. Eigene Akkuinformationen werden direkt am Gerät beobachtet. Standort-Widgets verwenden vorhandene Freigaben und zeigen den letzten Datenzeitpunkt; sie fordern keinen zusätzlichen Standortzugriff an. Die gemeinsam gespeicherte Bühne enthält Modus, Zeichnungen, Spielstand und Signale in zusätzlichen Tabellen, keine neuen Standortkopien. Zeichnungen bleiben bis zum Leeren bzw. innerhalb der Grenze von 250 jüngsten Strichabschnitten erhalten. Aktions-IDs werden nach 24 Stunden, Signale bei weiteren Signalen nach fünf Minuten bzw. 15 Einträgen bereinigt.

Plex-Home-PINs werden ausschließlich zur Online-Prüfung an Plex übermittelt und nicht gespeichert. Die aktuelle Profilberechtigung wird nur im Arbeitsspeicher verwendet; Bibliothekszugriff und Filmfreigaben richten sich nach diesem Profil. Beim gemeinsamen Transcoding vermittelt der private RJ-Server auch Playlists und Videosegmente. Konto-/Profil-Tokens bleiben vom Partner getrennt. Details: [Release 4.1.0](RELEASE-4.1.0.md).



## Version 4.3.0: gemeinsame Dokumente und Einstellungssicherung

Gemeinsam hochgeladene Dateien und Ordner liegen auf eurem konfigurierten RJ-Server und sind für beide angemeldeten Konten zugänglich. Ordnerfavoriten und portable App-Einstellungen werden pro Konto gespeichert. Nur der Ersteller kann Dokumente bzw. leere eigene Ordner entfernen. Bark erhält beim Upload den Dateinamen und einen kontogebunden geprüften App-Link. Kamera-Livebilder bleiben bei Apple Home; RJ-Server und Bark erhalten keine Kamera-Streams. Das Mikrofon wird erst nach ausdrücklichem Aktivieren von Sprechen mit unterstützter Kamera verwendet. HomeKit-Freigaben, Betriebssystem-Berechtigungen, Anmeldetokens und iOS-Widget-Platzierungen werden nicht als App-Einstellungssicherung kopiert.

## Tagebuch und KI-Begleiter mit ChatGPT (8.0)

Die ChatGPT-Anmeldung ist freiwillig und gilt nur für das jeweilige iPhone. Zugangsdaten werden ausschließlich auf der Seite von OpenAI eingegeben; die App speichert nur die ausgestellten Tokens im iOS-Schlüsselbund dieses Geräts. Anfragen gehen direkt vom iPhone an OpenAI (`store: false`) und laufen über das ChatGPT-Abo der angemeldeten Person; es gelten deren OpenAI-Bedingungen und Einstellungen.

Text wird nur übertragen, wenn du etwas fragst oder ein KI-Werkzeug antippst. Mit eingeschaltetem App-Wissen gehen begrenzte Texte der gewählten Tage mit: Momentbeschreibungen, Tagebuchseiten, Notizen, Wünsche, Gefühle, Nachrichten, Abendrituale, Termine, Herzgedanken-Zähler, Drop-Poop-Titel und -Stufen sowie Titel, Kategorie, Länge und Jury-Wertung von Duftstudio-Aufnahmen. Nachrichten, Duftstudio und Schritte/Schlaf lassen sich einzeln abschalten. Inhalte deines Lieblingsmenschen werden nur einbezogen, solange er oder sie das unter „Eure gegenseitige Freigabe“ erlaubt. Fotos, Videos, Audiodateien, GPS-Koordinaten, Passwörter und Server-Tokens werden nie übertragen.

Private Tagebuchseiten liegen nur auf dem iPhone (Dateischutz „vollständig“) und werden nie zum Server übertragen; die KI liest sie nur für deine eigenen Anfragen. KI-Gespräche werden nur auf dem iPhone gespeichert und lassen sich jederzeit löschen. Die KI kann sich irren und bewertet keine Beziehung.

## Tagebuch 2.0, Gruppenchat und Sprache (9.0)

Spracheingaben (Sprach-Tagebuch, Sprachnachrichten im Gruppenchat) werden mit Apples Spracherkennung auf dem iPhone in Text umgewandelt, wenn das Gerät es unterstützt; sonst nutzt iOS Apples Spracherkennungsdienst. Diese Aufnahmen werden nicht an OpenAI gesendet; für Sprachnachrichten im Chat gilt der Abschnitt zu 12.1.0 oben. Sprachnachrichten im Gruppenchat werden wie Funk-Aufnahmen auf eurem eigenen Server gespeichert.

Tagebuchseiten können Kontext speichern: einen ungefähren Ortsnamen und auf etwa 100 m gerundete Koordinaten (abschaltbar), Tageszeit, Schritte, Herzgedanken und Momente des Tages. Bei privaten Seiten bleibt das auf dem iPhone. Rückfragen, Stimmungs- und Themenvorschläge senden den aktuellen Entwurf an dein ChatGPT, wenn du angemeldet bist und die Funktionen eingeschaltet sind (KI & ChatGPT → Fähigkeiten).

Im Gruppenchat entsteht eine ChatGPT-Antwort auf dem iPhone der Person, die fragt, mit deren Abo. Dafür gehen die letzten 40 Textnachrichten und das App-Wissen dieser Person an OpenAI; die Freigabe-Regeln für Inhalte des Gegenübers gelten unverändert. Mit eingeschalteter Internetsuche kann ChatGPT Webseiten aufrufen; die Quellen werden angezeigt.
