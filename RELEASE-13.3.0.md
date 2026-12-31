# RJ Love 13.3.0

App 13.3.0 (Build 1330), Server 13.3.0. Server stoppen, Daten sichern, `rj_love_server.py` ersetzen, starten. Die Datei enthält auch alles aus [13.2.1](RELEASE-13.2.1.md). Die Datenbank wird nur ergänzt. App 13.2.1 läuft mit dem neuen Server weiter, und die neue App läuft auch mit dem alten Server; die neuen Knöpfe erscheinen dann nach dem Serverupdate von selbst.

## Neu
- **Sprachnachrichten als Text:** Ein Symbol neben jeder Sprachnachricht wandelt sie erst beim Antippen um. Der Text lässt sich auf- und zuklappen, darunter steht, womit er entstanden ist. „Neue Sprachnachrichten automatisch“ ist mit diesem Update einmalig aus und lässt sich wieder einschalten. Vorhandene Abschriften bleiben.
- **Auf diesem iPhone:** Wer mag, lädt Apples Spracherkennung (`SpeechTranscriber`) auf das iPhone. Dann verlässt keine Aufnahme das iPhone zum Umwandeln, und die App wechselt nie von selbst zu OpenAI.
- **Überraschungen:** Eigener Text und eine von zwölf Vollbild-Szenen mit Vorschau. Sie spielt genau einmal, sobald der andere die App öffnet und der Bildschirm frei ist. Vorher verrät nichts davon etwas.
- **Still senden:** Kein Ton, keine Vibration, kein Aufleuchten.
- **Planen:** Einmal, täglich, an Wochentagen, wöchentlich, monatlich oder jährlich, mit optionalem Ende. Der Server sendet auch, wenn das iPhone aus ist. Ansehen, ändern, pausieren, einen Termin auslassen, sofort senden.
- **Furz: angekommen und angehört:** wartet noch, gesendet, zugestellt, angehört mit Uhrzeit.
- **Serverspeicher:** Wer belegt wie viel und womit, freier Platz, größte Medien, mehrere auswählen und für beide löschen. Nie von selbst, immer mit mehreren Hinweisen.
- **Videos:** Große Videos starten sofort und werden gestreamt, auch ältere; die Originale bleiben unverändert. Neuer Player mit Bild im Bild. Bis zu welcher Größe eine Kopie auf dem iPhone bleibt, ist einstellbar (Standard 30 MB).
- **Alles live:** Was im Chat und im Chatprofil steht, aktualisiert sich innerhalb von etwa einer Sekunde über eine einzige wartende Verbindung.

## Verbessert und behoben
- Linkvorschauen zeigen das ganze Bild.
- Beim langen Drücken erscheint eine Nachricht nicht mehr doppelt, und „Für beide löschen“ fragt direkt an der Nachricht nach.
- Kommt ein Bild an oder erscheint oben ein Hinweis, bleibt der Chat genau am Ende stehen.
- Nach einer Neuinstallation kommen alle Einstellungen zurück. Bisher konnten neuere, zum Beispiel Startseite und Vibration, dabei verloren gehen. Neu gesichert sind auch KI-Einstellungen, Funktöne, Zeitleiste und Tagebuch-Schalter.

## Kommt nach einer Neuinstallation nicht zurück
iOS-Berechtigungen, das geladene Sprachmodell, noch nicht gesendete Entwürfe und Nachrichten, selbst aufgenommene Funktöne und die Kopien auf dem iPhone. Die Kopien lädt die App bei Bedarf neu.
