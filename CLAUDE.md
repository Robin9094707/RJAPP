# RJ Love – Hinweise für Claude

Private App für zwei Personen, verteilt nur über internes TestFlight. **Dieses Repository ist öffentlich:** keine Schlüssel, Key-IDs, Adressen, E-Mails oder Serveradressen einchecken. Mit dem Nutzer Deutsch sprechen, einfach und kurz.

## Aufbau
- `project.yml` (XcodeGen) erzeugt `RJLove.xcodeproj`; das Projekt selbst wird nicht eingecheckt. Swift-5-Modus, mindestens iOS 26.1.
- `App/`, `Shared/`: SwiftUI-App `RJLove`. `WidgetExtension/`: Widgets. `NotificationExtension/`: Mitteilungen mit Absenderbild. `ShareExtension/`: „Teilen“ aus anderen Apps. `ChatPreview/`: Chat-Vorschau und Ton beim Halten einer Mitteilung (Kategorie `RJ_CHAT`).
- `App/Chat/`: Messenger. `ChatKit/`: Nachrichten, Versand und Ausgang, gemeinsam mit der Teilen-Erweiterung.
- `WatchApp/`, `WatchWidgets/`, `WatchShared/`: freiwillige Uhr-App ab watchOS 26 mit Zifferblatt-Anzeigen; Überblick in `WATCH.md`. `App/PhoneWatchLink.swift` ist das Gegenstück auf dem iPhone.
- `Backend/rj_love_server.py`: kompletter Server in einer Datei, nur Python-Standardbibliothek, SQLite, APNs.
- `Tests/`: Servertests (`python3 -m unittest Tests.test_server134`) und Swift-Kurztests (`PreferencesSmoke`, `QuickCaptureSmoke`, `CallAudioSmoke`, `GuardDepthSmoke`, `FloorSmoke`, `DriveProofSmoke`, `ChatScrollSmoke`, `DraftEchoSmoke`, `LinkVideoSmoke`, `ChatSpansSmoke`, `NapSenseSmoke`, `SleepScoreSmoke`, `HomeRulesSmoke`), die auch GitHub ausführt. `Scripts/validate_project.py`: Projektprüfung.

## Feste Regeln
- Keine Funktion entfernen. Alle vorhandenen Daten erhalten; Datenbankänderungen nur ergänzend. Ältere Apps müssen mit dem neuen Server weiterlaufen.
- Keine echten Namen in der App. Anzeigenamen kommen aus dem Konto auf dem Server.
- Kein externes Testen, kein öffentlicher Link, keine App-Store-Einreichung.
- Höchstens zwei Simulatoren gleichzeitig.

## Neue Version
1. Version und Build erhöhen: `project.yml`, `APP_VERSION` im Server, README, INSTALLATION, neue `RELEASE-x.y.z.md`, `Scripts/package_release.py`, `Scripts/validate_project.py`, `.github/workflows/build-ios.yml`, `App/Views/WhatsNewView.swift` (nur das wirklich Neue dieser Version). Mit `grep -rn` nach der alten Nummer suchen.
2. Alle Servertests, alle Swift-Kurztests (Befehle in `build-ios.yml`), Projektprüfung und Simulator-Build.
3. TestFlight vom Mac aus, nicht über GitHub (GitHub baut nur eine unsignierte IPA).
4. Bei Serveränderungen dem Nutzer nur `rj_love_server.py` geben: Server stoppen, Daten sichern, Datei ersetzen, starten. Ein Proxy muss `/v1/` und `/widget/` durchreichen.

## Stolperfallen
- Texte von App Intents (Titel, Beschreibung, Phrasen) dürfen Wörter wie „iPhone“ oder „Siri“ nicht enthalten, sonst lehnt Apple den Build nach dem Upload ab (ITMS-90626). Apples lokale Prüfung meldet das nicht, `Scripts/validate_project.py` schon. Hinweise zu fehlenden Beispielphrasen für INSendMessageIntent und INShareFocusStatusIntent blockieren nicht.
- Der Simulator liefert keine stillen Pushes und kein PushToTalk. Hintergrundfunk, Ortung und Fahrterkennung nur auf echten iPhones prüfen.
- Aus der App-Übersicht weggewischte Apps bekommen keine stillen Pushes; sichtbare Mitteilungen und Funk schon.
- Widget-Häkchen erscheinen im Simulator verspätet, obwohl die Daten stimmen.
- `CGAnimateImageAtURLWithBlock` zeigt Dateien mit nur einem Bild nicht an; vorher immer das Standbild setzen.
- Lange drücken auf Chatblasen läuft über `ChatHold` (UIKit). `onLongPressGesture` verliert gegen Knöpfe in der Blase.
- Der OpenAI-Schlüssel für Sprache zu Text liegt in `openai.key` im Datenordner des Servers und darf in keine Antwort, kein Log und kein Backup.
- `installTap` und ähnliche Audioaufrufe werfen Objective-C-Ausnahmen; dafür gibt es `App/ObjC/RJTry`.
- Die App kann vor dem Server aktualisiert werden. Ohne `messenger_enabled` läuft der Chat im Altmodus und schaltet nach dem Serverupdate von selbst um. Neue Serverfunktionen immer so prüfen.
- Die App hat keine untere Leiste mehr: ein `NavigationStack` mit `AppPlace`, der Chat ist die Wurzel. Wo jede Funktion liegt, steht in `FUNKTIONSLISTE-13.0.0.md`.
- iOS-Uploads im Hintergrund (`BGContinuedProcessingTask`) vibrieren von selbst und lassen sich nicht stumm schalten; deshalb nur beim Verlassen der App anfordern.
- Mitteilungen mit `passive` schalten das Display nicht ein. In der Ruhezeit deshalb `active` ohne Ton.
- `allowsHitTesting(false)` auf dem Textfeld schließt die Tastatur. Lieber eine durchsichtige Fläche darüberlegen.
- `rjlove://chat` öffnet den KI-Chat, `rjlove://open?target=chat` den Messenger.
- Neue Effekte in `ChatEffect.fresh` (App) und `EFFECTS` (Server) eintragen; ältere Server lehnen unbekannte Effekte ab.
- Neue gesicherte Einstellungen gehören in `BACKUP_KEYS` (Server) und in `newestKeys` (`SettingsBackup.swift`, an eine neue Serverfunktion gebunden), sonst lehnen ältere Server die Sicherung ab.
- `ForEach($liste)` mit Schaltern stürzt ab, wenn ein Eintrag verschwindet oder die Liste neu geladen wird. Stattdessen `ForEach(liste)` und `$liste.element(eintrag)` (`DesignSystem.swift`).
- „Offline“ (`LifeSigns` im Server) braucht immer einen Beleg: eine sichtbare Nachricht ohne Zustellbestätigung. Leise Fragen beweisen nichts (iOS stellt sie weggewischten Apps nicht zu), sie stützen nur. Sicher ist es erst nach zwei Nachrichten, und nur dann geht eine Mitteilung raus. Reines Schweigen ist bei iOS normal und darf nie als offline gelten.
- Bildschirmzeit: Das Recht `…family-controls.app-and-website-usage` allein reicht auf echten iPhones nicht. Die Sandbox sperrt `com.apple.FamilyControlsAgent` (Fehler 4099/159), im Simulator fällt das nicht auf. Vermutlich braucht es zusätzlich `com.apple.developer.family-controls` für den Vertrieb, das Apple auf Antrag freigibt; vorher scheitert damit das Signieren. Nach der Freigabe: Recht in `RJLove.entitlements` eintragen und `ScreenTimeReader.unlocked = true`, dann fragt die App alle noch einmal.
- Anrufe: `CallShared/` (iPhone und Uhr), `App/Calls/`, `WatchApp/WatchCall.swift`, `CallService` im Server. Der Ton läuft in kleinen Paketen über `/v1/call/audio`. Auf der Uhr gibt es bewusst kein CallKit und keinen Anruf-Push: Damit stürzte eine echte Uhr samt Zifferblatt ab. Sie klingelt über `ring_watch` (Mitteilung `RJ_CALL`, alle sechs Sekunden) und `WatchCallScreen`. Auf dem iPhone: Jeder Anruf-Push muss sofort einen CallKit-Anruf melden, sonst beendet iOS die App und stellt keine mehr zu. Im Simulator gibt es kein CallKit; zum Prüfen `--lab-call`, `--lab-answer`, `--lab-call-tone` (misst die Verzögerung).
- `CallLine`: Die `URLSession` erst in `deinit` beenden, sonst stürzt die App beim Auflegen ab.
- Geschützte Bilder (`guarded`) stehen nie in `attachments`; die Bytes gibt nur `/guarded` mit Freigabe heraus, nie an die Uhr oder Apps vor 13.10.0. Neue Wege, Nachrichten zu zeigen, müssen `summary` nehmen.
- Neue Bonjour-Typen in `NetworkScan` müssen auch in `NSBonjourServices` stehen, sonst findet iOS nichts.
- Eine leere `Group` erscheint nie, ihr `.task` läuft also nicht. Zum Nachladen einen `VStack` nehmen.
- Der Chat bleibt auch im Hintergrund „sichtbar“ (`isVisible`). Was jemand wirklich sehen soll, zusätzlich an `applicationState == .active` knüpfen.
- Super-Reaktionen warten auf dem Server (`chat_super`), bis der Chat wirklich frei ist; liegt ein Blatt oder eine Seite darüber, spielt `playSupers` erst danach. Spitznamen (`nicknames`) gelten nur für den Betrachter: Namen in Antworten, Mitteilungen und Widgets immer über `name_for` holen.
- Die Uhr von `AVAudioRecorder` läuft weiter, auch wenn der Ton abgeschaltet wurde. Aufnahmen immer an der Datei prüfen (`afinfo`). Neue Aufnahmearten gehören in `AudioSessionGate.recording`, sonst schaltet ein anderer Teil ihnen das Mikrofon ab.
- Einstellungen erst abgleichen, wenn die Fähigkeiten des Servers bekannt sind (`features`). Sonst gelten neuere Einstellungen als gelöscht und verschwinden auch auf dem Server.
- Live-Teile (`live` in `GET /v1/chat`): neue Dinge im Chat oder Chatprofil dort eintragen statt eigene Abfragen zu bauen. Ändert sich ein Original, die Karte mit `happenings.refresh` erneuern.
- `NearbyInteraction` stürzt ab, wenn zwei Simulatoren gleichzeitig laufen; die Nahsuche ist im Simulator deshalb aus.
- Die Fokus-Abfrage von iOS macht die App nicht inaktiv. Was ungestört spielen soll, zusätzlich an `FocusService.shared.asking` knüpfen.
- Die Uhr nutzt den Schlüssel des iPhones und darf sich nie selbst am Server anmelden: Eine Anmeldung beendet alle anderen. Übergeben wird er nur als Antwort auf ihre Frage, nie in `applicationContext`.
- `WCSession.isReachable` kann veraltet sein. „Getrennt“ gilt erst, wenn das iPhone nicht antwortet und ein kleiner Probebrief liegen bleibt (`WatchReach`).
- Im iPhone-Simulator fehlt `appconduitd`, deshalb verbindet sich die iPhone-App dort nie mit der Uhr. Zum Prüfen gibt es `--lab-wire=` und `--lab-account=`.
- Modelle, die auch die Uhr braucht, gehören in eigene Dateien ohne UIKit und ActivityKit. Beim Bauen kein `-sdk iphoneos` angeben, sonst baut das Uhr-Ziel falsch.
- Welcher Ort gilt (Uhr oder iPhone), entscheidet nur `add_watch` im Server; die Angaben des iPhones werden dabei nie überschrieben.
- Marker in einer SwiftUI-`Map` bekommen auf der Uhr keine `@Environment`-Objekte, die App stürzt sonst ab. `WatchFace` nutzt deshalb `WatchModel.shared`.
- Ort auf Wunsch von der Uhr: `ask_watch` (Push `rj_locate`), `WatchReach.asked`. Nur solche Orte (`asked_at`) gelten auch, wenn Uhr und iPhone zusammen sind. Die Marke zum Warten (`presence_mark`) ändert sich bei beiden Geräten.
- Geschützte Bilder: `GuardDepth` urteilt über die Entfernungen der Face-ID-Kamera (Test `GuardDepthSmoke`). Fehlen sie dort, bleibt das Bild zu; nur iPhones ohne Face ID prüfen ohne Tiefe.
- Was der andere gerade still bekommt, sagt `hush` im Server (Ruhezeit oder Fokus). Neue Wege, im Chat zu senden, durch `ChatDraftModel.gate` führen.
- Orte sind Einträge der Art `geofence`. Wer wann Bescheid bekommt, steht in `place_rules` (`CareService.place_rule`), wer wo ist in `place_state`; nur der Server meldet. Neue Orte immer mit `notify_on_enter/exit: false` anlegen, sonst melden ältere Apps sie. `presence.place` ist der Name statt der Straße.
- Stockwerk: `FloorGauge` rechnet (Test `FloorSmoke`), `FloorSense` misst. Nur schnelle Druckänderungen zählen, langsame sind Wetter. Ohne Ortung draußen vor dem Eingang gibt es kein Stockwerk, im Zweifel nur Meter.
- Was ins Chatfenster gelegt wird (Plus-Menü), nie nach fester Bildschirmhöhe auslegen: `ScrollView` mit gemessener Höhe, sonst liegt es bei manchen iPhones unter der Kopfzeile.
- „Per Apple Watch gesendet“ (`sent_from`) setzt der Server anhand von `X-RJ-Device: watch`, nie die App im Inhalt.
- Auf watchOS 26 (Ultra 1, dafür den Simulator 26.5 nehmen) verhält sich die Chatliste anders als auf 27: Leiste erst überlagern, dann `ignoresSafeArea` für beide; beim ersten Füllen nicht nachscrollen, sonst bleibt der Chat leer.
- `LifeSigns` trennt iPhone und Uhr (`seen` und `watch_seen`): Eine Anfrage der Uhr ist nie ein Lebenszeichen des iPhones. Zustellung je Gerät steht in `chat_delivered_on`.
- Apple stimmt eigene Mitteilungen von iPhone und Uhr nicht zuverlässig ab. Wer sie bekommt, entscheidet deshalb `reach_watch` im Server; nie wieder einfach an beide senden.
- Fahrten: `RideSense` (App) sagt `moving`, `waiting` oder `left`; danach richtet sich `JourneyService` im Server. Eine Ampel ist nie ein Ende, `left` braucht echte Schritte. Ältere Apps ohne `ride` laufen auf dem alten Weg weiter. Nach dem Serverstart ruht `tick` vier Minuten (`rest_until`), damit nachgereichte Orte zuerst ankommen.
- Zusätze zu Fahrten stehen in `trip_details`, nie in `trips`. `driving` bekommen ältere Apps nur bei einem Auto, Bus und Bahn nur in `ride`.
- `TransitService` fragt den VRR nur im laufenden Server (`live`), nur gerundet und nie mit Namen. Im Zweifel bleibt es ein Auto, und am Ende wird gefragt.
- Eine Live-Aktivität darf iOS-Apps nur im Vordergrund starten. Aus dem Hintergrund startet sie der Server über `pushToStartToken` (`drive_activities`, eigene Tabelle, weil `live_activities` je Person nur eine kennt). `attributes` im Push: Daten als Sekunden seit 2001.
- iOS sagt nicht, ob eine Schnellantwort auf iPhone oder Uhr getippt wurde. `X-RJ-Reply: wrist` ist deshalb eine Vermutung (iPhone gesperrt, Uhr verbunden).
- Mitteilungen füreinander, Wegbegleitung und Geburtstage laufen über `CareService` (Server), Live-Teil `care`, `CareCenter` (App) und `WatchCare`. Einmalige Ortsmitteilungen verfallen nach dem ersten Mal; „kurz daneben“ zählt erst nach einer zweiten Bestätigung.
- Festtage zeichnet `Shared/Festival.swift` für iPhone und Uhr gemeinsam. Zum Ansehen `--celebrate=new-year` und andere (Debug).
- Die Karte des Partners hat ein eigenes Blatt (`MapPanel`), kein `.sheet`: Sonst könnte sich kein weiteres Blatt öffnen.
- Ein gehaltenes Chatmenü erst schließen, dann das nächste Blatt öffnen (`leave` in `ChatFocus`), sonst rutscht die Nachricht nach unten.
- Siri: „Per Siri gesendet“ (`sent_via: siri`) setzt der Server nach `X-RJ-Reply: siri`. Ein fremder Name wird nie einfach übernommen, Siri fragt nach. Das Recht `com.apple.developer.siri` haben App und Uhr.
- `ChatStore.messages` ist alles Geladene, `rows` nur das Ende davon (`from`). Beim Hochscrollen kommt erst das Vorhandene, dann der Server. `hasOlder` gilt für die Anzeige, `olderOnServer` für den Server.
- Die Chat-Vorschau zeigt bei gesperrtem iPhone nur ungelesene Nachrichten; ob gesperrt ist, verrät `ChatAccess.unlockedMark`. Mitteilungen im Simulator ansehen: `--lab-quiet-push` (Debug), dann `simctl push` mit Kategorie `RJ_CHAT`.
- `ChatPreview` braucht `-needed_framework,UserNotificationsUI` in `project.yml`: Der Code nutzt nichts daraus, ohne den Eintrag fehlt es im Programm und die Vorschau stürzt beim Öffnen ab.
- Die Zahl am App-Symbol kommt vom Server (`ChatService.unread`), in der App setzt sie nur `AppBadge`. Nirgends sonst `setBadgeCount` aufrufen.
- Siri als Nachrichten-App: `SiriExtension/` (INSendMessageIntent, deshalb nicht in `App/Info.plist`) und `App/SiriMessaging.swift` (iOS 27, nur mit `#if compiler(>=6.4)`). `sendMessage` und `draftMessage` gehören zusammen, Namen von `EntityQuery`-Typen müssen eindeutig sein.
- Verkleinert wird erst im Ausgang (`ChatShrink` in `ChatOutbox.deliver`), nie beim Auswählen.
- Unter der Navigationsleiste kommen keine Berührungen an: Das Profilbild im Chatkopf öffnet ein unsichtbarer Knopf in der Leiste (`principal`).
- Profil und Karte wachsen aus ihrer Vorlage (`GrowPlace`, `GrowSource`). `GrowGestures` schaltet dabei das Schließen durch Ziehen nach unten ab, sonst gehen Aktualisieren und Karte verschieben nicht.
- Lieder erkennt `isSong` (App) genau wie `ChatService.song` (Server). `ChatAudio` spielt im Hintergrund weiter; wer selbst Ton braucht, geht über `AudioSessionGate.settle` oder `activate`, dann macht es Platz.
- Das Diktat von iOS setzt nach dem Senden manchmal den alten Text wieder ins Feld. `ChatInput.sent()` leert das Feld sofort, `DraftEcho` erkennt das Echo (Test `DraftEchoSmoke`).
- Neue Live-Teile in `ChatLiveParts` an drei Stellen eintragen: Feld, `CodingKeys` und `init`. Fehlt eine, kommt still nichts an.
- Notiz füreinander: `NoticeService` (Server, Live-Teil `notice`), `NoticeCenter` und `ChatNotice.swift` (App). Sie wartet wie die Überraschungen auf `SurpriseStage.free` und gilt für `uncovered` als Blatt über dem Chat.
- Leistung messen mit `--perf=<Seite>` (`PerfMeter`). Ohne den Merker `PerfMeter.touching` kämpft das Messen gegen die Endführung und zeigt Arbeit, die es mit dem Finger nicht gibt.
- Die Verteiler der Seiten (`QuickActionDestination`, `AppPlaceView`, `SettingsPageView`) geben je Seite `AnyView` zurück. Als ein Typ mit vierzig Zweigen öffnet jede Seite spürbar langsamer.
- `TimelineView(.animation(paused:))` prüft `paused` nur, wenn die Ansicht neu berechnet wird. Einmalige Animationen danach wirklich entfernen, sonst laufen sie unsichtbar weiter.
- Effekte: `EffectKit/` gehört iPhone und Uhr (`ChatEffect`, `EffectPainter`, `EffectScenes`, `EffectStage`). Neue Effekte in `ChatEffect.groups` und `since1314` (oder eine neuere Liste) eintragen und in `EFFECTS` im Server. Gezeichnet wird nur aus der vergangenen Zeit. Jeden einzeln ansehen: `--preview --chat-show=pummel`.
- Die Nachricht zu einem Effekt hebt `EffectSpot` hervor: `EffectDance` an der Blase meldet, wo sie ist, und bewegt sie nur als Bild. Sie darf die Chatliste nie neu berechnen.
- Eigene Effekte (`custom`) reisen als geprüfte Kopie in der Nachricht (`custom_effect`). Gespeicherte und Favoriten: Live-Teil `effects`, `EffectCenter`, Name eines eigenen `own:<ID>`.
- Chatliste: `App/Chat/ChatList.swift` ist ein eigenes `UIScrollView`, kein `LazyVStack`. Jede Änderung geht durch `change(...)`; die Plätze rechnet `ChatPlaces` immer von einer festen Zeile aus (Test `ChatScrollSmoke`). Sichtbare Bewegung ist nur eine Ebenen-Animation je Zeile. Keinen zweiten Weg bauen, der `contentOffset` setzt.
- In den Zeilen melden SwiftUI-Helfer wie `onScrollVisibilityChange` nichts. Ob eine Karte zu sehen ist, sagt `ChatRowBox.seen`, ihren Platz `box.onScreen`. Prüfen: `--preview --chat-show=flow`, `sendfar`, `voice`, `stress`, mit `--list-log`.
- Nichts darf mit der Geschichte wachsen. Im Server halten Auslöser (`upgrade_registers`, Tabellen `record_media`, `chat_shelf`, `tallies`) Verzeichnisse und Summen aktuell; neue Zählungen dort eintragen, nie alle Nachrichten durchgehen. In der App zeigen Archive zuerst die erste Seite, `ChatStore.lighten` legt weit Entferntes ab.
- SQLite wählt bei großen Beständen manchmal den falschen Weg. Wo `CROSS JOIN` steht, legt es die Reihenfolge fest und muss bleiben.
- Links: `LinkVideo` (ohne UIKit, Test `LinkVideoSmoke`) erkennt den Dienst, `LinkDoor` öffnet alles in der App. Nur offizielle Player, immer im Rahmen (`iframe`): TikTok zeigt direkt geladen nur Werbung für die eigene App. Nur geprüfte Zeichen dürfen in eine Player-Adresse.
- Ein Fotowunsch läuft nach 12 Stunden ab; `expire_photo_requests` nimmt auch die Karte aus dem Chat. Je Person ist nur einer offen, `wishPhoto` ersetzt den alten.
- Entwurf: `DraftText` ist die einzige Stelle für Text und Formate. Das Diktat der App fügt nur an der Schreibmarke ein. In Closures kein `@AppStorage` lesen, das liefert alten Text.
- Formate (`formats`, `ChatSpans`) zählen in UTF-16. Was nicht in der geöffneten Blase steht (Mitteilung, Suche, Antwort, Widget), nimmt `shownWords` (App) oder `rj_shown` (Server), sonst verrät es Verstecktes.
- `CloudLogin` hält die Anmeldung im iCloud-Schlüsselbund, zusätzlich zum alten Eintrag. Nur `logout` und eine vom Server abgelehnte Sitzung löschen sie.
- Nickerchen: `NapService` (Server), `NapCenter` (App). `quiet` umschließt `plain_quiet` und zählt es als Ruhe, damit ältere Apps es auch sehen. Schlaf der Uhr (`sense`) schaltet nie stumm.
- Schlaf: `SleepService` (Server, Live-Teil `sleep`), `SleepCenter` und `SleepPage` (App), `WatchSleep` (Uhr). Apple schreibt Phasen erst nach dem Aufstehen: Sie heißen für `NapSense` immer „wieder wach“, live zählen nur Puls und Schritte. Ein gesperrtes iPhone gibt keine Health-Daten heraus.
- Apples Schlafindex hat keine API. `SleepScore` (App) und `length_points`/`bedtime_points` (Server) rechnen gleich; Änderungen immer an beiden Stellen (Test `SleepScoreSmoke`). Gemessene Nächte ersetzen geschätzte, nie umgekehrt.
- Ohne Uhr fragt der Server das iPhone nachts leise (`SleepService.look`, `SleepSigns`). Ein iPhone beendet nur seine eigene Vermutung, nie ein Nickerchen von Hand oder den Schlaf der Uhr.
- Was sich in Blasen bewegt (`formats`), läuft erst, wenn `watchCards` in `ChatList` die Zeile als sichtbar meldet. Neue bewegte Inhalte dort eintragen.
- Linkkarten: `ChatLinkStack` macht Karte und Text gleich breit, Bilder laufen immer durch `whole`, nie beschneiden.
- Eine Fahrt braucht Beweise: `DriveProof` (App, Test `DriveProofSmoke`) verlangt gemessenes Tempo passend zum Weg, der Bewegungssensor allein ist nur ein Verdacht (`suspectDrive`, `ShakeSense`). Im Server zählen `gps`, `reach` und `back` in `votes`; aus zwei Orten errechnetes Tempo ist nie ein Beweis. Von Hand: `/v1/journey/finish`.
- Geschlossen während der Fahrt: `interrupt` (Server) setzt `paused_at`, nach 20 Minuten endet die Fahrt. `RideSense.catchUp` liest den Bewegungsverlauf nach (`RideStory`, Test in `DriveProofSmoke`) und meldet `ride.resumed`; `_resume` führt dieselbe Fahrt fort. `left` wird nie fortgesetzt.
- `WayMap` (Server) fragt OpenStreetMap nur nach festen Kästchen, höchstens 80 am Tag, und nur im laufenden Server (`live`). Gleise sind ein Beweis, Straßenbahn und Bus nur ein Hinweis.
- Akku: `BatteryService` schreibt über `_after_presence` mit, Tageswerte in `battery_days`. Chat-Zahlen: `ChatNumbers.work` rechnet in kleinen Stücken; sieben Tage von selbst, alles nur nach `start`. `write_book` zählt die Monate höchstens einmal am Tag.
- Wer ein Nickerchen begann oder beendete (`hand`, `wrist`, `watch`, `phone`, `app`, `health`, `time`), steht in `nap_log`. Neue Wege, es zu beenden, geben `by` an.
- `DayStrip`: Gezeichnet wird der Tag einmal (`StripDrawing`, `Equatable`), beim Ziehen wird nur nachgeschlagen.
- GitHub baut mit Xcode 26, dessen Compiler gibt bei langen Ausdrücken auf („unable to type-check“), auch wenn es auf dem Mac klappt. Lange Ketten in Schritte mit Typen teilen.
- Zuhause: `App/Home/` und `App/HomeKitDashboard.swift`, Server `HomeShareService` (Live-Teil `homes`). HomeKit gibt jedem iPhone andere Gerätenummern; verglichen wird nur der Fingerabdruck `HomePrint` (Test `HomeRulesSmoke`). Im Zweifel gilt immer weniger. Bilder, Ton, Codes und Gerätenamen gehen nie an den Server.
- Was vom Zuhause des anderen gezeigt oder geschaltet wird, entscheidet nur `HomeShareCenter` (`sees`, `may`, `shown`), auch für Kamera, Szenen und AirPlay. Nie direkt `HMAccessory` aus `homes` nehmen.
- Schlösser, Tore und Alarmanlagen öffnet im Server nur `mode`, nie die Geräteliste (`devices`). Eine leere Geräteliste nie senden, Apple Home lädt dann noch.
- HomeKit-Kameras geben keine Einzelbilder heraus, deshalb kein System-Bild-in-Bild, sondern `HomeFloat` in der App. Ansehen mit `--preview --chat-show=home-panel` (auch `home-strip`, `home-float`, `home-settings`, `home-page`, `home-intro`, `icons`).
- App-Symbole zeichnet `Scripts/draw_app_icons.swift`. Neue an drei Stellen eintragen: dort, in `AppIcon.groups` und in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (`project.yml`).
- TestFlight und Simulator enthalten kein `embedded.mobileprovision`. Fehlt es, sagt das nichts über Rechte aus: `SigningProfile` darf deshalb nie etwas sperren, nur weil es kein Profil findet.
- Nach einem Neustart kann iOS die App vor dem ersten Entsperren starten; Einstellungen und Schlüsselbund wirken dann leer. `SealedLaunch` (`App/Pulse.swift`) erkennt das und beendet die App nach dem Entsperren im Hintergrund, damit sie sauber neu beginnt. In `didFinishLaunching` alles, was Einstellungen liest, hinter `if sealed` setzen.
- `PulseService` (Server) fragt still gewordene iPhones leise, mit wachsenden Pausen; Apple erlaubt nur wenige stille Pushes je Stunde. Keine eigenen Weckpushes daneben bauen. Abmeldung und Läufe des Servers: `server_log`, Live-Teil `server`, `stopping_at`.
- Nachreichen: `TrackLog` und `BatteryLog` sammeln, `Pulse.handIn` sendet über `/v1/presence/history`. Der Server erkennt Doppeltes an der Uhrzeit. Späte Punkte fügt `_fill_hole` ein; das Ergebnis muss dasselbe sein wie bei rechtzeitigen (`test_torn_days_tell_the_same_story`).
- Ob die Verbindung steht, sagt nur `ConnectionState`; `ConnectionBar` zeigt es auf jeder Seite (`ChatReturn`) und im Chat. Alter der Daten: `DataPart` und `StandLine`. Ansehen: `--preview-connection=offline|stopped|silent`, `--stale`.
- „Unsere Wege“ zeigt immer genau einen Tag und öffnet mit heute, nie mehrere Tage auf einmal. Tagessummen: `/v1/journey/days`.
