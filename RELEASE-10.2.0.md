# RJ Love 10.2.0

App 10.2.0 (Build 1020) und Server 10.2.0, Protokoll 5. Die App läuft auch mit Server 10.0.0 und 10.1.0. Diagnose, Mitteilung bei verpasstem Funk und erneutes Wecken brauchen Server 10.2.0.

## Neu

- **Funk ohne geöffnete App:** Startet iOS die App nur für den Funk, ist das Mikrofon jetzt richtig vorbereitet, und die App schaltet den Ton nicht mehr selbst ab. Das betrifft Empfangen und Sprechen über die Dynamic Island.
- **Verpasster Funk:** Wer einen Funkspruch nicht live gehört hat, bekommt genau eine Mitteilung. Meldet sich das andere iPhone nicht, weckt der Server es bis zu zweimal erneut.
- **Diagnose für beide iPhones:** Freigaben, Funkstatus und letzte Hintergrundaktivität. Wird bei jedem Öffnen gesendet.
- **Hinweise** auf Startseite, Karte und Partnerprofil, wenn auf dem anderen iPhone etwas Wichtiges fehlt, zum Beispiel Standort nur „Beim Verwenden der App“.
- **Erneute Nachfrage** beim Öffnen, höchstens alle zwölf Stunden.
- **Standort:** Verlässt das iPhone einen Umkreis von 150 Metern, kann iOS die App dafür starten. Antwortet das andere iPhone nicht, lässt sich eine sichtbare Mitteilung schicken.

## Server aktualisieren

Server stoppen, `rj_love_server.py` ersetzen, Server starten. Konfiguration, Daten und Ordner `push` bleiben unverändert.

## Grenzen

- Wird die App weggewischt, stellt iOS stille Standortanfragen nicht mehr zu, bis sie wieder läuft.
- Ob iOS die App nach dem Wegwischen für Funk oder Ortswechsel startet, entscheidet iOS. Apple sichert es nicht zu.
- Nach einem Update über TestFlight die App einmal öffnen.
