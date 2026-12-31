# RJ Love 13.5.0

App 13.5.0 (Build 1350), Server 13.5.0. Server stoppen, Daten sichern, `rj_love_server.py` ersetzen, starten. Die Datei enthält auch alles aus [13.4.2](RELEASE-13.4.2.md). Die Datenbank wird nur ergänzt. Ältere Apps laufen mit dem neuen Server weiter, und die neue App läuft auch mit dem alten.

## Neu
- **Offline fällt schneller auf:** Bestätigt das iPhone eine Nachricht nicht, steht nach etwa 40 Sekunden „wohl offline“ und nach 3 Minuten „offline“ da (vorher 5 Minuten). Verstummt die offene App plötzlich, fragt der Server sofort leise nach.
- **Online auf der Uhr:** Im Chat steht „online auf der Uhr“, dazu ihr Akku und LTE, WLAN oder „über iPhone“.
- **Nur die Uhr ist da:** Antwortet das iPhone nicht mehr, die Uhr aber schon, zeigt der Chat das in Blau statt Rot. Nachrichten kommen dann auf der Uhr an.
- **Wo ist es angekommen?** Unter „Zugestellt“ und „Gelesen“ steht ganz klein ein iPhone, eine Uhr oder beides. Genaue Zeiten stehen unter „Info“.
- **Autofahrten:** „… fährt gerade Auto“ kommt früher, aber erst, wenn Sensor und Tempo zusammenpassen, und steht auch im Chat. Nach dem Parken folgt „… hat eine Fahrt abgeschlossen“ mit Strecke, Dauer, Schnitt und Verkehr. Die Fahrt selbst zeigt zusätzlich die Standzeit.

## Behoben
- Auf Uhren mit watchOS 26, zum Beispiel der Ultra 1, saß die Leiste im Chat zu hoch und verdeckte Nachrichten. Lange neue Nachrichten rutschen auch nicht mehr halb darunter, und beim allerersten Öffnen bleibt der Chat nicht mehr leer.
- Eine Anfrage der Uhr galt bisher auch als Lebenszeichen des iPhones.
- Eine Live-Aktivität konnte Nachrichten als zugestellt zeigen, die noch nirgends angekommen waren.

## Gut zu wissen
- Liegt das iPhone still und schreibt niemand, merkt der Server ein ausgeschaltetes iPhone erst nach etwa 15 bis 20 Minuten. iOS erlaubt im Hintergrund kein dauerndes Lebenszeichen. Eine Nachricht klärt es sofort.
- iOS unterscheidet Auto, Bus und Bahn nicht. Auch dort kann „fährt gerade Auto“ stehen.
- Der Verkehr ist aus den Pausen zwischen den Ortspunkten geschätzt.
