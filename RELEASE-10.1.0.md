# RJ Love 10.1.0

App 10.1.0 (Build 1010) und Server 10.1.0, Protokoll 5. Die App läuft auch mit Server 10.0.0; Netzart in 4G/5G und der Sofort-Standort brauchen 10.1.0.

## Neu

- **Funkgerät:** Antenne, Display, Lautsprecher und Sprechtaste, vier Gehäusefarben. Das Display zeigt Zustand, Netzart und Akku.
- **Eigene Töne** für Drücken, Loslassen, Funkbeginn und Funkende: eingebaut, selbst aufgenommen oder aus einer Audiodatei.
- **Zurück zum Funk:** Nach einem Funkspruch, oder wenn das Funkgerät zuletzt offen war, erscheint es beim Öffnen der App. Auf Wunsch immer.
- **Standort aktualisieren:** Das andere iPhone wird sofort nach seiner Position gefragt. „Live verfolgen“ fragt erneut, wenn nichts mehr ankommt.
- **Kein dauerndes Standortsymbol** in der Dynamic Island, wenn der Standort auf „Immer“ steht.
- **Eine Live-Aktivität** für alles: Funkzustand, Netzart, Akku. Überzählige werden beendet.
- **Server:** Abgebrochene Verbindungen sind keine Fehler mehr. Nach einer abgelehnten Anfrage wird die Verbindung geschlossen, damit deren Inhalt nicht als neue Anfrage gelesen wird.

## Server aktualisieren

Server stoppen, `rj_love_server.py` ersetzen, Server starten. Konfiguration, Daten und Ordner `push` bleiben unverändert.

## Grenzen

- iOS meldet nicht, dass die App über die System-Funkanzeige geöffnet wurde. Ohne kürzlichen Funkspruch hilft „Immer mit Funk öffnen“.
- Die System-Funkanzeige spielt zusätzlich eigene Töne, die keine App abschalten kann.
- iOS gibt Apps keine Signalstärke, nur die Netzart.
