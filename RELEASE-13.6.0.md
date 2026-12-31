# RJ Love 13.6.0

App 13.6.0 (Build 1360), Server 13.6.0. Server stoppen, Daten sichern, `rj_love_server.py` ersetzen, starten. Die Datenbank wird nur ergänzt. Ältere Apps laufen mit dem neuen Server weiter, und die neue App läuft auch mit dem alten.

## Neu
- **Schlauere Fahrten:** Losfahren wird mit der neuen App nach etwa 200 bis 300 Metern erkannt. An der Ampel und im Stau läuft die Fahrt weiter. Wer aussteigt und wirklich losläuft, beendet sie genau dort, wo das Auto steht.
- **Neustart egal:** Startet der Server neu oder wird die App geschlossen, geht dieselbe Fahrt weiter. Nach dem Start wartet der Server erst auf die nachgereichten Orte. Ein iPhone, das unterwegs verstummt, gilt nicht als angekommen.
- **Im Chat:** „fährt gerade Auto“ mit einem winzigen fahrenden Auto, darunter Dauer, Strecke und Tempo.
- **Live-Aktivität beim Fahren:** startet von selbst, auch wenn RJ Love zu ist. Abschaltbar unter Zeitachse → Einstellungen.
- **Bus und Bahn (Versuch, an):** Der Server vergleicht Weg, Uhrzeit und Halte mit dem Echtzeit-Fahrplan des VRR und zeigt Linie, Richtung, nächsten Halt und Steig oder Gleis. Nach der Fahrt kommt eine stille Mitteilung; gedrückt halten, dann lässt sich Auto, Bus, Bahn oder Zug wählen. Das geht auch in der Zeitachse.
- **Gut angekommen:** eine liebe Mitteilung an den anderen mit Strecke, Dauer, Schnitt und Verkehrsmittel. Umsteigen und kurze Stopps zählen als eine Reise.
- **Rennt gerade:** wird nach gut einer Minute erkannt, auf Wunsch mit dem Puls der Apple Watch.
- **Sprachnachrichten:** „Angehört“ oder zum Beispiel „40 % gehört“, mit Zeitpunkt unter „Info“.
- **Schnellantwort:** Antworten direkt aus der Mitteilung sind markiert, auch die von der Uhr.

## Gut zu wissen
- Bus und Bahn klappen nur im Gebiet des VRR und mit Ortsempfang. In der U-Bahn fehlt er oft; dann hilft die Nachfrage am Ende. Fährt ein Auto genau hinter dem Bus her, bleibt es im Zweifel ein Auto.
- Nach dem Aussteigen an einem unbenannten Ort kommt „gut angekommen“ erst nach gut vier Minuten, denn es könnte ein Umstieg oder eine Tankstelle sein. An benannten Orten kommt es sofort.
- Die Live-Aktivität startet im Hintergrund über Apple. Dafür muss RJ Love nach dem Update einmal geöffnet worden sein.
- iOS verrät nicht, ob eine Antwort auf dem iPhone oder über die gespiegelte Mitteilung auf der Uhr getippt wurde. Ist das iPhone gesperrt und eine Uhr verbunden, gilt sie als von der Uhr.
- Den Puls misst die Uhr außerhalb eines Trainings nur alle paar Minuten. Er braucht die Health-Freigabe auf der Uhr und „Vitalwerte teilen“ auf dem iPhone.
- Fahrplandaten: Verkehrsverbund Rhein-Ruhr (VRR), ohne Gewähr.
