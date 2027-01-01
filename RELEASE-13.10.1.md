# RJ Love 13.10.1

App 13.10.1 (Build 1401), Server 13.10.1. Server stoppen, Daten sichern, `rj_love_server.py` ersetzen, starten. Die Datenbank bleibt, wie sie ist. Ältere Apps laufen mit dem neuen Server weiter, und die neue App läuft auch mit dem alten Server.

## Behoben
- **Anruf auf der Apple Watch:** Die Uhr konnte abstürzen, wenn sie ohne iPhone angerufen wurde. Sie klingelt jetzt mit einer Mitteilung („Annehmen“, „Ablehnen“) und einem eigenen Anrufbildschirm.
- **Standort der Uhr:** „Aktualisieren“ fragte immer nur das iPhone. Jetzt wird das Gerät gefragt, das wirklich da ist.

## Neu
- **Automatischer Standort:** Zusammen zählt das iPhone. Getrennt zählt das Gerät, das getragen wird. Ist das iPhone leer, zählt die Uhr, bis das iPhone mit einem neueren Ort zurück ist.
- **Apple Watch direkt fragen:** auf der Karte „Apple Watch“ wählen und aktualisieren.
- **Geschützte Bilder:** Die Face-ID-Kamera misst, ob ein echtes Gesicht nah davor ist. Fotos, Bildschirme, Handys und flache Gegenstände zählen nicht.
- **Ruhezeit und Fokus beim Schreiben:** gut sichtbar im Textfeld, mit kurzer Frage vor dem Senden und einem Schalter „Dringend“. Nach dem Senden fünf Minuten lang keine neue Frage.

## Grenzen
- watchOS weckt eine schlafende Uhr nicht immer sofort. Der Ort kann ein paar Minuten brauchen.
- Die Uhr klingelt bei Anrufen alle paar Sekunden kurz statt durchgehend.
- Eine Kamera außerhalb des Blickfelds der Frontkamera erkennt kein iPhone.
