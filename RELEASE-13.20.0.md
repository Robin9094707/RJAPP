# RJ Love 13.20.0 · Build 1500

App und Server.

## Immer auf dem Stand

- **Nach einem Neustart:** Startete iOS die App vor dem ersten Entsperren, blieb der Standort danach stehen. Das ist behoben: Die App beginnt nach dem Entsperren von selbst neu.
- **Leises Wecken:** Meldet sich ein iPhone länger nicht, fragt der Server unsichtbar nach, mit wachsenden Pausen. War es aus, wartet die Frage bei Apple.
- **Akku ohne offene App:** Widgets und Mitteilungen melden den Akkustand mit.
- **Alter der Daten:** Akku, Standort und Gesundheit zeigen ihren Stand und lassen sich einzeln aktualisieren. Was alt ist, steht orange im Profil.

## Ohne Verbindung

- Deutliche Anzeige auf jeder Seite: Du bist offline, der Server ist aus oder er antwortet nicht, mit Uhrzeit und allem, was wartet.
- Der Server meldet sich beim Herunterfahren ab. Wann er zuletzt weg war, steht unter Verbindung.
- Wege und Akkustände werden weiter gesammelt und später der Reihe nach gesendet. Nichts zählt doppelt, die Zeitachse füllt sich rückwirkend.

## Widgets und Wege

- Knopf „Stand aktualisieren“ direkt auf vier Widgets. Sie laden ihren Stand jetzt selbst.
- „Unsere Wege“ öffnet immer mit heute und zeigt genau einen Tag. Zurück geht es über Pfeile, Tagesreihe oder Kalender.

## Grenzen und Kompatibilität

Wer RJ Love wegwischt, verhindert das leise Wecken; das bestimmt iOS. Dann melden nur Widgets und sichtbare Mitteilungen den Akku. Protokoll 5 bleibt, die Datenbank wird nur ergänzt, ältere Apps laufen weiter.
