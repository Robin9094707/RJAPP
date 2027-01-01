# RJ Love 13.18.0 · Build 1480

## Fahrten

- **Geschlossen unterwegs:** Wird RJ Love während einer Fahrt weggewischt, macht die Fahrt Pause. Sobald iOS die App wieder weckt oder jemand sie öffnet, geht sie als dieselbe Fahrt weiter. Die Zeit dazwischen liest die App aus dem Bewegungsverlauf nach. Kommt nach zwanzig Minuten nichts, endet die Fahrt am letzten bekannten Ort. Sie bleibt nie dauerhaft stehen.
- **Ende:** Etwa zwei Minuten echtes Gehen beenden eine Fahrt. Die Nutzung des iPhones oder der App tut das nie. An gespeicherten Orten ist schneller Schluss, und die Ortung fährt herunter.
- **Bus und Bahn:** Der Server vergleicht den Weg mit Gleisen und Haltestellen aus OpenStreetMap. Gleise belegen einen Zug oder eine U-Bahn. Straßenbahn und Bus bleiben ein Hinweis, den man bestätigen kann.
- **Tunnel:** Grobe Funkmast-Orte zeichnen nichts mehr. Eine Lücke gehört zur Fahrt.
- **Alte Fahrten** mit unmöglichem Tempo werden einmalig berichtigt oder entfernt.

## Karte und Zeitleiste

- „Live verfolgen“ steht direkt oben: Tempo, Fortbewegung und Verlauf der letzten fünf Minuten. Bei einer laufenden Fahrt startet Live von selbst.
- Die Zeitleiste lässt sich ziehen. Sie zeigt Orte, Fahrten, Tempo mit Stau und den Akku. Die Karte wandert mit.
- Bahnhöfe, Flughäfen und andere große Orte werden beim Namen genannt, zum Beispiel „Hauptbahnhof“ statt der Straße.

## Akku, Chat und Erinnerungen

- **Unser Akku** auf der Seite „Vergleich“: Laufzeit, Verbrauch in Ruhe, zu Fuß und unterwegs, Ladetempo, Verlauf. Die maximale Kapazität trägt man freiwillig ein.
- **Unser Chat in Zahlen:** Wörter, Schreibzeiten, Stoßtage, Emojis und Rekorde. Die letzten sieben Tage zählt der Server von selbst, den ganzen Verlauf nur auf Wunsch. Das lässt sich abbrechen und fortsetzen.
- **Seit dem ersten Tag:** Monatssummen seit Beginn, einmal am Tag vom Server zusammengestellt.

## Schlaf

Bei Nickerchen und Schlaf steht, wer oder was sie gestartet und beendet hat: selbst am iPhone, selbst auf der Uhr, die Apple Watch, das iPhone, das Öffnen der App, Health oder die abgelaufene Zeit. Auch auf der Uhr.

## Außerdem

Ändert sich nur der Empfang, meldet RJ Love das jetzt auch im Hintergrund, höchstens einmal in der Minute.

## Kompatibilität

Protokoll 5 bleibt, die Datenbank wird nur ergänzt. Ältere Apps laufen weiter. Akku, Zahlen und „Seit dem ersten Tag“ brauchen Server 13.18.0.
