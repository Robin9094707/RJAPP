import AppIntents
import Foundation
import WidgetKit

struct SendThoughtIntent: AppIntent {
    static var title: LocalizedStringResource = "An Schatzi denken"
    static var description = IntentDescription("Schickt sofort ein Herz. Ohne Verbindung wartet es und geht später von selbst hinaus.")
    static var openAppWhenRun = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        if WidgetSharedStore.addPendingThought() == 0 { return .result(dialog: "Bitte RJ Love einmal öffnen, dann klappt es.") }
        // The identity of each heart stays the same, so nothing is ever counted twice.
        while let heart = WidgetSharedStore.nextPendingThought() {
            var body = ["id": heart.id]; if let date = heart.occurredAt { body["occurred_at"] = date }
            guard await LoveWidgetLink.post("heart", body) else { break }
            _ = WidgetSharedStore.consumePendingThought(id: heart.id)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "RJLoveThoughtWidget")
        return .result(dialog: WidgetSharedStore.pendingThoughts() == 0 ? "Dein Herz ist unterwegs." : "Dein Herz wartet auf Verbindung.")
    }
}

/// A small sign that appears on the other iPhone, sent without opening RJ Love.
struct SendSignalIntent: AppIntent {
    static var title: LocalizedStringResource = "Zeichen senden"
    static var description = IntentDescription("Schickt ein Herz, einen Kuss oder ein anderes Zeichen an deinen Lieblingsmenschen.")
    static var openAppWhenRun = false
    @Parameter(title: "Zeichen", default: "❤️") var signal: String
    init() {}
    init(signal: String) { self.signal = signal }
    func perform() async throws -> some IntentResult {
        guard await LoveWidgetLink.sendSignal(signal) else { throw SignalError.offline }
        // iOS reloads the tapped widget by itself; a second reload makes the "sent" sign lag behind.
        return .result()
    }
    enum SignalError: Error, CustomLocalizedStringResourceConvertible { case offline; var localizedStringResource: LocalizedStringResource { "Gerade keine Verbindung zu eurem Server." } }
}
/// The small button on the widgets: asks the other one for the newest state, without opening RJ Love.
struct RefreshStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Stand aktualisieren"
    static var description = IntentDescription("Fragt deinen Lieblingsmenschen leise nach dem neuesten Stand und zeigt ihn im Widget.")
    static var openAppWhenRun = false
    func perform() async throws -> some IntentResult {
        await LoveWidgetLink.askPartner()
        for kind in ["RJLoveStatusWidget", "RJPartnerLocation", "RJPartnerPhoneWidget", "RJLoveHealthWidget"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        return .result()
    }
}
/// The words for the chat. In "Kurzbefehle" it can get any name, for example "Schreib" plus the name of the other one: then that alone is enough for Siri.
struct SendLoveMessageIntent: AppIntent {
    static var title: LocalizedStringResource = "Nachricht senden"
    static var description = IntentDescription("Schickt eine Nachricht in euren Chat, ohne RJ Love zu öffnen. Gib dem Kurzbefehl einen eigenen Namen, dann reicht es, diesen zu sagen.")
    static var openAppWhenRun = false
    @Parameter(title: "Nachricht", requestValueDialog: "Was möchtest du schreiben?") var words: String
    /// Set by the app when it starts; widgets never send messages.
    @MainActor static var post: ((String) async -> Bool)?
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let post = Self.post else { return .result(dialog: "Bitte RJ Love einmal öffnen, dann klappt es.") }
        return .result(dialog: await post(text) ? "Gesendet." : "Die Nachricht wartet auf Verbindung und geht dann von selbst hinaus.")
    }
}
struct DrawForPartnerIntent: AppIntent {
    static var title: LocalizedStringResource = "Etwas malen"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult { requestLoveRoute("rjlove://draw"); return .result() }
}

struct RJLoveShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:EmergencyFartIntent(),phrases:["Notfallfurz mit \(.applicationName)"],shortTitle:"Notfallfurz",systemImageName:"cloud.fill")
        AppShortcut(intent: SendLoveMessageIntent(), phrases: ["Nachricht an \(.applicationName)", "Schreib \(.applicationName)", "Nachricht mit \(.applicationName) senden"], shortTitle: "Nachricht senden", systemImageName: "message.fill")
        AppShortcut(intent:LogPoopIntent(),phrases:["Drop-Poop mit \(.applicationName)"],shortTitle:"Drop setzen",systemImageName:"toilet.fill")
        AppShortcut(intent:OpenMomentsIntent(),phrases:["Momente in \(.applicationName) öffnen"],shortTitle:"Unsere Momente",systemImageName:"photo.stack.fill")
        AppShortcut(intent:OpenPartnerMapIntent(),phrases:["Schatzi in \(.applicationName) finden"],shortTitle:"Partnerkarte",systemImageName:"location.fill")
        AppShortcut(intent:SetLoveStatusIntent(),phrases:["Status in \(.applicationName) setzen"],shortTitle:"Status setzen",systemImageName:"face.smiling")
        AppShortcut(
            intent: SendThoughtIntent(),
            phrases: ["Mit \(.applicationName) an Schatzi denken"],
            shortTitle: "An Schatzi denken",
            systemImageName: "heart.fill"
        )
        AppShortcut(intent: SendSignalIntent(), phrases: ["Kuss mit \(.applicationName) senden", "Zeichen mit \(.applicationName) senden"], shortTitle: "Zeichen senden", systemImageName: "sparkles")
        AppShortcut(intent: DrawForPartnerIntent(), phrases: ["Mit \(.applicationName) malen"], shortTitle: "Etwas malen", systemImageName: "paintbrush.pointed.fill")
    }
}

struct EmergencyFartIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Notfallfurz aufnehmen"
    static var supportedModes: IntentModes { .foreground }
    @MainActor func perform() async throws -> some IntentResult {
        QuickCaptureRequests.enqueue()
        return .result()
    }
}

private func requestLoveRoute(_ route:String) {
    WidgetSharedStore.defaults?.set(route,forKey:"rjlove.route-requested")
    NotificationCenter.default.post(name:Notification.Name("rjEmergencyFartRequested"),object:nil)
}
struct OpenMomentsIntent:AppIntent {
    static var title:LocalizedStringResource="Unsere Momente öffnen"
    static var openAppWhenRun=true
    @MainActor func perform() async throws -> some IntentResult {requestLoveRoute("rjlove://moments");return .result()}
}
struct OpenPartnerMapIntent:AppIntent {
    static var title:LocalizedStringResource="Partnerkarte öffnen"
    static var openAppWhenRun=true
    @MainActor func perform() async throws -> some IntentResult {requestLoveRoute("rjlove://map");return .result()}
}
struct SetLoveStatusIntent:AppIntent {
    static var title:LocalizedStringResource="Meinen Status setzen"
    static var description=IntentDescription("Öffnet RJ Love und teilt deinen Status mit Schatzi. Anmeldung und Serververbindung erforderlich.")
    static var openAppWhenRun=true
    @Parameter(title:"Status") var text:String
    @Parameter(title:"Stunden (0 = bis zur Änderung)",default:2) var hours:Int
    @Parameter(title:"Bitte nicht stören",default:false) var quiet:Bool
    @MainActor func perform() async throws -> some IntentResult {
        WidgetSharedStore.defaults?.set(["text":String(text.prefix(120)),"hours":min(8,max(0,hours)),"quiet":quiet],forKey:"rjlove.status-requested")
        NotificationCenter.default.post(name:Notification.Name("rjEmergencyFartRequested"),object:nil)
        return .result()
    }
}

struct LogPoopIntent:AppIntent {
    static var title:LocalizedStringResource="Drop-Poop eintragen"
    static var description=IntentDescription("Öffnet euren privaten Thronbericht. Erst nach deiner Bestätigung wird etwas geteilt.")
    static var openAppWhenRun=true
    @MainActor func perform() async throws -> some IntentResult {requestLoveRoute("rjlove://poop-log");return .result()}
}

