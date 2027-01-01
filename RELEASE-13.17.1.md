# RJ Love 13.17.1 · Build 1471

## Behoben: Autofahrt, obwohl niemand fährt

Springt die Ortung zwischen WLAN und Funkmasten hin und her, rechnete der Server daraus ein Tempo (einmal über 1000 km/h) und hielt es für eine Fahrt, die nicht endete.

- **iPhone:** Eine Fahrt beginnt erst, wenn das von Satelliten gemessene Tempo zum zurückgelegten Weg passt. Je weniger der Bewegungssensor zustimmt, desto länger muss der Beweis sein. Liegt das iPhone laut Beschleunigungssensor reglos, wird noch strenger geprüft. Das geht auch im Hintergrund, solange die Ortung läuft.
- **Server:** Ein ausgerechnetes Tempo zählt nicht mehr als Beweis und nie als Höchsttempo. Wer nur zwischen denselben Stellen springt, fährt nicht. Solche Wege verschwinden nach fünf Minuten, der Aufenthalt läuft weiter. Das hilft auch älteren Apps.

## Von Hand

In der Zeitachse auf die eigene Fahrt tippen: „Beenden und speichern“ oder „War ein Fehler, verwerfen“. Auch beendete Fahrten lassen sich entfernen, ebenso über die Mitteilung nach der Fahrt. Danach wird eine Viertelstunde lang nur eine eindeutige Fahrt geglaubt.

## Kompatibilität

Protokoll 5 bleibt, die Datenbank ändert sich nicht. Die Knöpfe erscheinen ab Server 13.17.1.
