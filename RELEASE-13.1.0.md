# RJ Love 13.1.0

App 13.1.0 (Build 1310) und Server 13.1.0, Protokoll 5. Auf dem Server nur `rj_love_server.py` ersetzen: Server stoppen, Datenordner sichern, Datei ersetzen, starten. Ältere Apps laufen mit dem neuen Server weiter, und die neue App läuft auch mit dem alten Server. Offline-Anzeige und Vergleich erscheinen erst mit Server 13.1.0.

- Offline-Anzeige: Hat das andere iPhone kein Internet mehr oder ist es aus, stehen ein rotes Zeichen am Bild und „offline seit …“ unter dem Namen. Nachrichten zeigen „Eingereiht“ und kommen später von selbst an.
- So wird es erkannt: Eine Nachricht, deren Empfang das iPhone nicht bestätigt, macht es nach etwa fünf Minuten sicher. Ohne Nachricht fragt der Server leise nach; nach 15 bis 25 Minuten ohne Antwort steht dort „wohl offline“. Jedes Lebenszeichen beendet die Anzeige sofort.
- Vergleich im Profil: Bildschirmzeit von heute und den letzten sieben Tagen als Sprechblasen und Balken. Nur die Summe, nie einzelne Apps. Apple erlaubt das nur in der EU, ab iOS 26.4 und immer nur einer App gleichzeitig. iOS fragt dafür nach dem Gerätecode.
- Nerd-Ecke: Bluetooth-Geräte in der Nähe, WLAN-Name und Geräte im Netzwerk, bei beiden, mit Aktualisieren oder letztem Stand. Nach Bluetooth kann ein iPhone nur suchen, solange RJ Love dort offen ist.
- Alles freiwillig: Nach dem Update fragt zuerst die App, was man teilen möchte, erst danach iOS. Jeder Teil lässt sich einzeln ausschalten und verschwindet dann sofort auch beim anderen.
- Akku: Bei 2 % geht eine letzte, nicht ganz ernste Meldung an den anderen. War der Akku vor der Funkstille fast leer, steht „wohl Akku leer“ statt „offline“.
