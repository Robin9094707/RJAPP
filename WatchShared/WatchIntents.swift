import AppIntents
import WidgetKit

/// One tap on the watch face, in the Smart Stack or in Control Center.
struct WatchHeartIntent: AppIntent {
    static let title: LocalizedStringResource = "Herz senden"
    static let description = IntentDescription("Schickt deinem Lieblingsmenschen einen Herzgedanken.")
    func perform() async throws -> some IntentResult {
        guard ChatAccess.load() != nil else { return .result() }
        WatchHearts.add(); await WatchHearts.send()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Opens the recorder, which starts at once.
struct WatchFartIntent: AppIntent {
    static let title: LocalizedStringResource = "Notfallfurz"
    static let description = IntentDescription("Öffnet RJ Love und nimmt sofort auf.")
    static let openAppWhenRun = true
    static let request = "rjlove.watch.fart-request"
    func perform() async throws -> some IntentResult {
        WatchGlance.defaults.set(Date.now.timeIntervalSince1970, forKey: Self.request)
        return .result()
    }
    /// Asked by the app when it becomes active. An old request never starts the microphone.
    static func take() -> Bool {
        let stamp = WatchGlance.defaults.double(forKey: request)
        WatchGlance.defaults.removeObject(forKey: request)
        return stamp > 0 && Date.now.timeIntervalSince1970 - stamp < 20
    }
}
