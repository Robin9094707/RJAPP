# Apple Watch

Seit 13.4.0 dabei und freiwillig. Bedienung und Grenzen stehen in [RELEASE-13.4.0.md](RELEASE-13.4.0.md), Diagnose und „Per Apple Watch gesendet“ in [RELEASE-13.4.1.md](RELEASE-13.4.1.md), Online-Anzeige mit LTE oder WLAN in [RELEASE-13.5.0.md](RELEASE-13.5.0.md).

- Effekte (ab 13.14.0) zeichnet `EffectKit/` für iPhone und Uhr gemeinsam, auf der Uhr halb so groß (`scale: 0.5`). Senden mit Effekt: `WatchQuick` und `WatchEffects`. Ansehen: `--lab-effect=pummel` (Debug).
- `WatchCare` (ab 13.7.0) zeigt Mitteilungen, Regeln und Wegbegleitung. Die Daten kommen im Live-Teil `care`; geändert wird über `POST /v1/care/…`. Festtage und große Momente zeichnet `Shared/Festival.swift` für iPhone und Uhr.
- `WatchRun` (ab 13.6.0) schaut nur zurück, wenn die Uhr ohnehin wach ist: viele Schritte in drei Minuten heißt Rennen, dazu der neueste Puls aus Health. Kein Training, kein eigener Sensor. Bemerkt das iPhone das Rennen, weckt der Server die Uhr höchstens alle fünf Minuten (`wake_for_run`). Ob der Puls gezeigt werden darf, entscheidet allein das iPhone.

- `WatchApp/`: die Uhr-App. `WatchWidgets/`: Zifferblatt und Kontrollzentrum. `WatchShared/`: was beide brauchen.
- `App/PhoneWatchLink.swift` gibt der eigenen Uhr die Anmeldung, und nur auf ihre Frage. Die Uhr meldet sich nie selbst an, denn eine Anmeldung beendet die des iPhones.
- `WatchPush` meldet die Uhr zusätzlich für Mitteilungen an (`watch_devices`). Das System zeigt nur eine von beiden.
- `WatchReach` erkennt, ob Uhr und iPhone getrennt sind und ob die Uhr getragen wird. Der Server entscheidet in `add_watch`, welcher Ort gilt.

## Anrufe (ab 13.10.0)
Die Uhr ruft an und nimmt an, auch ohne iPhone. Zuerst klingelt immer das iPhone; meldet es sich fünf Sekunden lang nicht oder ist die Uhr allein unterwegs, klingelt die Uhr selbst: mit einer Mitteilung (`RJ_CALL`, „Annehmen“ und „Ablehnen“) und dem eigenen `WatchCallScreen`, ohne CallKit. Geschützte Fotos und Videos zeigt sie nur als Hinweis.
- Die Schlafseite und die Seite des Partners zeigen seit 13.18.0, wer oder was ein Nickerchen gestartet und beendet hat (`WatchTrace`, Daten aus `last_nap`).
- `WatchSleep` (ab 13.17.0) erkennt Schlaf und Aufwachen aus Puls und Schritten, die watchOS ohnehin aufzeichnet, und schickt die Nacht, sobald Apple die Phasen geschrieben hat. Der Puls bleibt dafür auf der Uhr. `WatchNight` zeigt die Nacht bei Partner und Status.
