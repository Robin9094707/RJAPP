# RJ Love 10.0.0

App 10.0.0 (Build 1000) und Server 10.0.0, Protokoll 5. Die App braucht den Server 10.0.0. Apps ab 9.0.0 funktionieren weiter mit dem neuen Server.

## Neu

- **Live-Funk** mit Apples PushToTalk-Framework: Die Stimme wird schon beim Sprechen übertragen und auf dem anderen iPhone sofort abgespielt, auch bei gesperrtem Gerät. Jede Person schaltet den Kanal für sich ein oder aus. Ohne Live-Funk gibt es weiterhin Sprachnachrichten zum Halten und Loslassen.
- **Eigene Mitteilungen** direkt über Apple (APNs), mit Bildvorschau, passendem Ziel beim Antippen und Weckton. Bark und ntfy bleiben wählbar.
- **Live-Standort**: „Live verfolgen“ auf der Karte. Das andere iPhone sendet für bis zu zehn Minuten genauer und öfter.
- **Neues Design** in allen Bereichen.
- Verteilung über TestFlight. Die App hat eine neue Kennung (`de.rj.love`) und wird neben der alten installiert.

## Server aktualisieren

1. Server stoppen.
2. `rjapp_config.json` und den Datenordner sichern.
3. Nur `rj_love_server.py` durch `Backend/rj_love_server.py` ersetzen. Konfiguration und Daten bleiben, wo sie sind. Neue Tabellen werden beim Start ergänzt, bestehende nicht verändert.
4. Neben der Konfiguration einen Ordner `push` anlegen. Hinein kommen der Apple-Push-Schlüssel (`AuthKey_….p8`) und `credentials.json`:

```json
{"team_id": "TEAMID", "key_id": "KEYID", "bundle_id": "de.rj.love", "private_key_file": "push/AuthKey_KEYID.p8"}
```

5. Server starten. Ein Reverse-Proxy muss alle Pfade unter `/v1/` durchreichen und Antworten von bis zu 30 Sekunden erlauben.

Schlüsseldateien gehören nie in dieses Repository.

## Grenzen

- Der Live-Funk braucht ein echtes iPhone, den Push-Schlüssel auf dem Server und Internet auf beiden Seiten. Pro iPhone kann nur eine App einen Funkkanal offen halten.
- Ob Funk nach dem Wegwischen der App im App-Umschalter noch ankommt, ist von Apple nicht zugesichert. Beim nächsten Öffnen verbindet sich der Kanal selbst.
- Mitteilungen sind keine kritischen Hinweise. Weckrufe stellen zusätzlich einen iPhone-Wecker, wenn iOS die App dafür starten kann.
- Einträge, die nur auf dem iPhone lagen (zum Beispiel private Tagebuchseiten), bleiben in der alten App.
