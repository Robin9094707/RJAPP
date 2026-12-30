# RJ Love 12.1.0

App 12.1.0 (Build 1210) und Server 12.1.0, Protokoll 5. Auf dem Server nur `rj_love_server.py` ersetzen: Server stoppen, Datenordner sichern, Datei ersetzen, starten. Ein Proxy muss `/v1/` und `/widget/` durchreichen. Ältere Apps laufen weiter. Wer noch vor 12.0.0 steht, liest zuerst [RELEASE-12.0.0.md](RELEASE-12.0.0.md); die automatische Sicherung gilt auch hier.

## Neu
- Der Chat hat unten einen eigenen Tab und nutzt den ganzen Bildschirm. Der Tab kommt von selbst dazu, wenn unten noch Platz ist (höchstens fünf), und lässt sich unter „Meine Startseite“ verschieben oder entfernen.
- Sprachnachrichten: Mikrofon halten, loslassen sendet. Nach oben wischen stellt die Aufnahme fest, danach anhören, senden oder verwerfen. Nach links wischen bricht ab.
- Sprache zu Text: ein OpenAI-Schlüssel für beide, eingetragen in der App unter Profil › Sprache zu Text. Verwendet wird `gpt-transcribe`, weil OpenAI `whisper-1` am 26. Februar 2027 abschaltet.
- Diktieren direkt ins Textfeld.
- Chat-Widget (klein, mittel, groß und Sperrbildschirm) mit den letzten Nachrichten und Aufnahmeknopf.
- „Mit Effekt antworten“ im Menü einer Nachricht.

## Behoben
- Sticker aus einem einzelnen Bild waren unsichtbar. Auch bereits gesendete erscheinen jetzt.
- Lange drücken wirkt auf jede Nachricht, auch auf Fotos, Videos, GIFs, Sticker, Links und Sprachnachrichten.
- Texte verschwinden beim Schreiben nicht mehr kurz; neue Nachrichten kommen ruhiger herein.
- Neue Nachrichten gelten im offenen Chat auch dann als gelesen, wenn eine eigene noch nicht gesendet ist.
