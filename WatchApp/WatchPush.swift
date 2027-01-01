import SwiftUI
import UserNotifications
import WatchKit
import WidgetKit

/// Notifications straight to the watch, so they also arrive over LTE or Wi-Fi while the iPhone is off or far away.
/// When both are there, the system shows only one of the two.
@MainActor enum WatchPush {
    static var token: String? { get { UserDefaults.standard.string(forKey: "rjlove.watch.push") } set { UserDefaults.standard.set(newValue, forKey: "rjlove.watch.push") } }
    private static var told: String?

    static func start() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--celebrate=") }) { return }
        #endif
        guard WatchModel.shared.account != nil else { return }
        let center = UNUserNotificationCenter.current()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--lab-open=") }) { return }
        #endif
        if await center.notificationSettings().authorizationStatus == .notDetermined { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
        WKApplication.shared().registerForRemoteNotifications()
    }
    /// Servers before 13.4 do not know the watch and refuse; then the iPhone passes everything on as before.
    static func register() async {
        guard let token, let account = WatchModel.shared.account, let api = WatchAPI(account), told != account.token + token else { return }
        #if DEBUG
        let place = "sandbox"
        #else
        let place = "production"
        #endif
        do { try await api.post("/v1/devices", ["device_token": token, "environment": place, "bundle_id": Bundle.main.bundleIdentifier ?? "", "device_id": "watch"]); told = account.token + token } catch {}
    }
    static func arrived(_ info: [AnyHashable: Any]) async -> WKBackgroundFetchResult {
        if info["rj_call_over"] != nil || info["rj_event_kind"] as? String == "missed_call" { WatchCall.tidy() }
        async let told: Void = confirm(info)
        let value = try? await WatchAPI()?.glance(); await told
        if info["rj_locate"] != nil || info["rj_event_kind"] as? String == "location_nudge" { await WatchReach.shared.asked() }
        if info["rj_run"] != nil { await WatchReach.shared.tellRun() }
        await WatchReach.shared.tick()
        guard let value else { return .failed }
        if value.save() { WidgetCenter.shared.reloadAllTimelines() }
        return .newData
    }
    /// The message really is on the watch now, so the other one sees "Zugestellt".
    static func confirm(_ info: [AnyHashable: Any]) async {
        guard let link = info["rj_delivered"] as? String, let url = URL(string: link), url.scheme == "https" else { return }
        var call = URLRequest(url: url, timeoutInterval: 8); call.httpMethod = "POST"; call.httpBody = Data("{}".utf8); call.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try? await URLSession.shared.data(for: call)
    }
    /// Spoken to Siri on the watch.
    static func siri(_ words: String) async -> Bool {
        var item = WatchOutgoing(); item.payload.text = String(words.prefix(4000)); item.reply = "siri"
        let id = item.id; WatchOutbox.shared.add(item)
        for _ in 0..<40 where WatchOutbox.shared.items.contains(where: { $0.id == id && $0.failure == nil }) { try? await Task.sleep(for: .milliseconds(200)) }
        return !WatchOutbox.shared.items.contains { $0.id == id }
    }
    /// An answer from the notification. It waits in the outbox when there is no connection.
    static func answer(_ words: String) async {
        WatchModel.shared.send(words, quick: true)
        for _ in 0..<100 where WatchOutbox.shared.items.contains(where: { $0.failure == nil }) { try? await Task.sleep(for: .milliseconds(200)) }
    }
}
