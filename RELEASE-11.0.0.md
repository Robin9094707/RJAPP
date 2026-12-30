# RJ Love 11.0.0

App 11.0.0 (Build 1101) und Server 11.0.0, Protokoll 5. Auf dem Server nur `rj_love_server.py` ersetzen und neu starten. Die Datenbank wird beim ersten Start ergänzt, vorhandene Daten bleiben erhalten. Ältere Apps laufen mit dem neuen Server weiter.

## Neu

- Zeitachse für beide: Orte, Wege und Fahrten, Tag bis 3 Monate, Karte mit Genauigkeitskreisen.
- Fahrterkennung mit Mitteilung beim Losfahren und Ankommen; während der Fahrt wird feiner gemessen, in Ruhe nur grob.
- Widgets „Von Herz zu Herz“ und „Das andere iPhone“, Kuss im Kontrollzentrum.
- Profile mit beiden iPhones, Stromsparmodus, Verbindung, Fokus, Ruhe und „Live aktualisieren“.
- Funk: Töne, Furzstudio-Aufnahmen, Pause bis 8 Stunden, automatische und gegenseitige Lautstärke.
- Hinweis auf niedrigen Akku, gebündelte Herzen, wichtige Nachrichten auch in der Ruhezeit.
- Hinweis mit Weg zu TestFlight, sobald das andere iPhone eine neuere Version nutzt.

## Behoben

- Absturz im Funk beim Start des Mikrofons aus dem Hintergrund.
- Ein empfangener Weckruf wurde beim nächsten Hintergrundabgleich wieder gelöscht.

## Grenzen von iOS

- Nach dem Wegwischen der App liefert iOS keine stillen Pushes. Sichtbare Mitteilungen und Funk kommen weiter an.
- iOS verrät nur, ob ein Fokus an ist, nicht welcher.
- Widgets aktualisiert iOS nach eigenem Ermessen, meist innerhalb weniger Sekunden bis Minuten.
