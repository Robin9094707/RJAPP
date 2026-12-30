# RJ Love 10.2.1

App 10.2.1 (Build 1021) und Server 10.2.1, Protokoll 5. Die App läuft auch mit Server 10.0.0 bis 10.2.0; der ausführliche Push-Status braucht 10.2.1.

- **Push-Test in der Diagnose:** zeigt, ob eine Mitteilung wirklich auf dem iPhone ankommt, und sonst die Stelle und den Grund.
- **Server fragt Apple beim Start selbst**, ob Schlüssel, Team und App zusammenpassen, und schreibt das Ergebnis ins Protokoll („Apple-Push: …“). Solange es nicht klappt, prüft er jede Minute erneut.
- **Mehrere Schlüssel im Ordner `push`:** Der Server behält den, den Apple annimmt.
- **Blockierte Verbindung:** Der Server versucht zusätzlich IPv4 und Apples zweiten Port 2197.
- **Falsche Apple-Umgebung eines iPhones** wird korrigiert, statt das iPhone zu vergessen.
- **Hinweis auf der Startseite**, wenn Mitteilungen dieses iPhone nicht erreichen können.

## Server aktualisieren

Server stoppen, `rj_love_server.py` ersetzen, Server starten. Konfiguration, Daten und Ordner `push` bleiben unverändert.
