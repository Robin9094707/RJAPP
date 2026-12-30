# RJ Love 12.0.0

App 12.0.0 (Build 1200) und Server 12.0.0, Protokoll 5. Auf dem Server nur `rj_love_server.py` ersetzen und neu starten. Ältere Apps laufen mit dem neuen Server weiter. Die neue App läuft auch mit einem älteren Server; bis zum Serverupdate gehen dort nur Texte.

## Umstellung des Servers

1. Server stoppen und den Datenordner sichern.
2. `rj_love_server.py` ersetzen und starten.
3. Beim ersten Start legt der Server zusätzlich selbst eine geprüfte Kopie der Datenbank an: `backups/vor-12.0.0-….sqlite3` im Datenordner. Gelingt sie nicht, wird nichts verändert und der Server meldet den Grund.

Die Umstellung ergänzt nur. Wird sie unterbrochen, beginnt sie beim nächsten Start neu. Ein Proxy muss `/v1/` und `/widget/` durchreichen und Anfragen von mindestens 30 Sekunden Dauer zulassen.

## Neu

- Messenger: neue Oberfläche, Reaktionen mit jedem Emoji, Antworten, Tippanzeige, zugestellt und gelesen, Suche, Anheften, Weiterleiten, Linkvorschau, Sprachnachrichten, Sticker und GIFs.
- Effekte für Blasen und den ganzen Bildschirm, gemeinsames Design mit Farben und Hintergrundbild.
- Eigene Nachrichten bis eine Stunde nach dem Senden bearbeiten oder für beide löschen. Der Server prüft die Zeit und entfernt Inhalt und Anhänge.
- Fotos, Videos, Dateien, Kamera und Orte, mehrere auf einmal, auch über „Teilen“ aus anderen Apps. Uploads laufen nach einem Abbruch weiter.
- Verlauf und Medien liegen auf dem Server. Videos werden gestreamt, das iPhone räumt seine Kopien automatisch auf.
- Geschriebenes ohne Verbindung wird später genau einmal gesendet.
- Status: Kopfhörerart, Lautstärke und auf Wunsch das Lied aus Apple Music. Funk bei Bluetooth höchstens 40 %, einstellbar.
- Icon und Widgets für dunkle, transparente und eingefärbte Home-Bildschirme.

## Grenzen von iOS

- iOS nennt Apps nur Art und Namen des Audiogeräts. „AirPods“ erkennt RJ Love am Namen; ein umbenanntes Gerät erscheint mit seinem eigenen Namen. Der Ladestand der Kopfhörer ist nicht lesbar.
- Ein Lied ist nur aus Apple Music sichtbar, nicht aus Spotify oder YouTube.
- Wie schnell große Uploads im Hintergrund weiterlaufen, entscheidet iOS.

Eine Apple-Watch-App ist noch nicht enthalten. Der Plan steht in [WATCH.md](WATCH.md).
