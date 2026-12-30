# Apple Watch – vorbereitet, noch nicht gebaut

Version 12.0.0 enthält **keine** Watch-App. Dieses Blatt hält fest, wie sie später dazukommt, ohne dass sich an der iPhone-App oder am Server etwas ändern muss. Die Watch-App bleibt freiwillig: Ohne Uhr fehlt nichts.

## Was schon passt
- `ChatKit/` (Nachrichten, Versand, Ausgang) kommt ohne UIKit aus und lässt sich in ein Watch-Ziel übernehmen.
- Der Server liefert über `GET /v1/chat` kleine Seiten mit Vorschaubildern und nimmt Texte über `POST /v1/chat/messages` an. Doppelt gesendete Nachrichten erkennt er an ihrer Kennung.
- Mitteilungen mit „Antworten“ erscheinen auf einer gekoppelten Uhr schon jetzt automatisch.

## Erster Umfang
1. Letzte Nachrichten lesen, Antwort diktieren, Reaktion senden.
2. Akku, Ort und Kopfhörer des anderen auf einen Blick.
3. Komplikation „Ich denk an dich“.

Funk im Hintergrund ist nicht eingeplant: PushToTalk gibt es auf der Uhr nicht für andere Apps.

## Schritte
1. In `project.yml` ein Ziel ergänzen und in `RJLove` als Abhängigkeit mit `embed: true` eintragen:

```yaml
  RJLoveWatch:
    type: application
    platform: watchOS
    deploymentTarget: "26.0"
    sources: [WatchApp, ChatKit]
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: de.rj.love.watchkitapp
        INFOPLIST_KEY_WKCompanionAppBundleIdentifier: de.rj.love
```

2. App-ID und Profil bei Apple anlegen.
3. Die Anmeldung per `WCSession.transferUserInfo` vom iPhone übergeben und auf der Uhr im Schlüsselbund ablegen. Schlüsselbund und App-Gruppe werden zwischen iPhone und Uhr nicht geteilt.
4. Auf einer echten Uhr testen: Verbindung ohne iPhone in der Nähe, Diktat, Mitteilungen.
