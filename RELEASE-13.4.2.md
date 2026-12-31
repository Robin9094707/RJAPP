# RJ Love Server 13.4.2

Nur der Server; die App bleibt auf 13.4.1 (Build 1341). Server stoppen, Daten sichern, `rj_love_server.py` ersetzen, starten. Die Datei enthält auch alles aus [13.4.1](RELEASE-13.4.1.md).

## Behoben: doppelte Mitteilungen auf iPhone und Apple Watch
- **Uhr und iPhone zusammen:** Nur das iPhone bekommt die Mitteilung. iOS reicht sie wie gewohnt ans Handgelenk weiter, wenn das iPhone gesperrt ist.
- **Uhr allein unterwegs:** Die Uhr bekommt ihre eigene Mitteilung.
- **iPhone aus oder ohne Netz:** Bestätigt es eine Nachricht oder einen Furz nicht innerhalb von 25 Sekunden, bekommt ihn die Uhr.
- **Wecker** gehen weiterhin an beide.

## Gut zu wissen
Liegt das iPhone mit Internet zu Hause und hat die Uhr die Trennung noch nicht bemerkt, bleibt die Mitteilung so lange auf dem iPhone. RJ Love unterwegs einmal auf der Uhr zu öffnen, beschleunigt das.
