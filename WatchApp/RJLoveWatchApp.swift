import Intents
import SwiftUI
import UserNotifications
import WatchKit

@main struct RJLoveWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var model = WatchModel.shared
    var body: some Scene {
        WindowGroup {
            WatchRoot().environment(model).tint(LovePalette.pink).environment(\.locale, Locale(identifier: "de_DE"))
                .onOpenURL { model.open($0) }
        }
        .onChange(of: phase) { _, now in
            switch now {
            case .active:
                model.start(); model.markRead(); WatchReach.shared.look(); Task { await WatchPush.start(); await WatchReach.shared.prepare(); await WatchReach.shared.tell() }
                #if DEBUG
                let places: [String: WatchPlace] = ["chat": .chat, "partner": .partner, "care": .care, "farts": .farts, "record": .record, "status": .status, "surprise": .surprise, "info": .info]
                if let lab = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--call=") }) { WatchCall.shared.pretend(String(lab.dropFirst(7))) }
                // Plays one effect over the newest message: --lab-effect=pummel
                if let lab = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-effect=") })?.dropFirst(13), let effect = ChatEffect(rawValue: String(lab)) { model.path = [.chat]; Task { try? await Task.sleep(for: .seconds(4)); model.show = ChatEffectShow(message: model.rows.reversed().lazy.compactMap { if case .message(let message) = $0.kind { message.id } else { nil } }.first ?? "", effect: effect, custom: effect == .custom ? .sample : nil) } }
                if ProcessInfo.processInfo.arguments.contains("--lab-call") { Task { try? await Task.sleep(for: .seconds(4)); WatchCall.shared.call(force: true) } }
                if let lab = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-open=") }), let place = places[String(lab.dropFirst(11))], model.path.isEmpty { model.path = [place] }
                #endif
                #if DEBUG
                if let lab = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--celebrate=") })?.dropFirst(12) {
                    if lab == "new-year" { model.preview(FestivalStage.Moment.newYear(2027)) } else if lab == "arrival" { model.preview(FestivalStage.Moment.arrived(name: model.name, toMe: true)) } else if let feast = Festival(rawValue: String(lab)) { model.preview(feast) }
                }
                #endif
                if WatchFartIntent.take() { model.path = [.record] }
            case .background: model.stop(); WatchMedia.tidy(); WatchReach.shared.plan()
            default: break
            }
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        WatchLink.shared.start(); WatchSleep.shared.begin(); SiriMessageHandler.post = { await WatchPush.siri($0) }
        let center = UNUserNotificationCenter.current(); center.delegate = self
        let reply = UNTextInputNotificationAction(identifier: "RJ_REPLY", title: "Antworten", options: [], textInputButtonTitle: "Senden", textInputPlaceholder: "Nachricht")
        let heart = UNNotificationAction(identifier: "RJ_HEART", title: "❤️", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "RJ_CHAT", actions: [reply, heart], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "RJ_CALL", actions: [UNNotificationAction(identifier: "RJ_ANSWER", title: "Annehmen", options: [.foreground]), UNNotificationAction(identifier: "RJ_DECLINE", title: "Ablehnen", options: [.destructive])], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "RJ_WAKE", actions: [UNNotificationAction(identifier: "RJ_AWAKE", title: "Ich bin wach", options: [])], intentIdentifiers: [], options: [])
        ])
    }
    func handler(for intent: INIntent) -> Any? { intent is INSendMessageIntent ? SiriMessageHandler() : nil }
    func didRegisterForRemoteNotifications(withDeviceToken token: Data) { WatchPush.token = token.map { String(format: "%02x", $0) }.joined(); Task { await WatchPush.register() } }
    func didFailToRegisterForRemoteNotificationsWithError(_ error: Error) {}
    /// Something new came while nobody looked: confirm it and freshen the watch face.
    func didReceiveRemoteNotification(_ info: [AnyHashable: Any], fetchCompletionHandler done: @escaping (WKBackgroundFetchResult) -> Void) { Task { done(await WatchPush.arrived(info)) } }
    func handle(_ tasks: Set<WKRefreshBackgroundTask>) {
        for task in tasks { if let link = task as? WKWatchConnectivityRefreshBackgroundTask { WatchLink.shared.hold(link) }
            else if let refresh = task as? WKApplicationRefreshBackgroundTask { WatchLink.shared.start(); Task { await WatchReach.shared.tick(); await WatchSleep.shared.look(); WatchReach.shared.plan(); refresh.setTaskCompletedWithSnapshot(false) } }
            else { task.setTaskCompletedWithSnapshot(false) } }
    }
    /// A tapped notification opens what it is about. Nothing is ever sent or confirmed by that.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo, url = (info["rj_url"] as? String).flatMap(URL.init(string:))
        if let call = info["rj_call"] as? String, response.notification.request.content.categoryIdentifier == "RJ_CALL" {
            switch response.actionIdentifier {
            case "RJ_DECLINE": await WatchCall.shared.decline(call)
            case "RJ_ANSWER", UNNotificationDefaultActionIdentifier: await WatchCall.shared.open(call, answering: response.actionIdentifier == "RJ_ANSWER")
            default: break
            }
            return
        }
        let words = (response as? UNTextInputNotificationResponse)?.userText, job = info["rj_job_id"] as? String
        switch response.actionIdentifier {
        case "RJ_REPLY": await WatchPush.answer(words ?? ""); return
        case "RJ_HEART": await WatchPush.answer("❤️"); return
        case "RJ_AWAKE": if let job { try? await WatchAPI()?.post("/v1/notifications/\(job)/ack", [:]) }; return
        case UNNotificationDefaultActionIdentifier: break
        default: return
        }
        await MainActor.run { WatchModel.shared.open(url) }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let kind = notification.request.content.userInfo["rj_event_kind"] as? String ?? ""
        await WatchPush.confirm(notification.request.content.userInfo)
        // The call screen rings by itself while RJ Love is open.
        if kind == "call" { if let call = notification.request.content.userInfo["rj_call"] as? String { await WatchCall.shared.open(call) }; return [] }
        return await MainActor.run { WatchModel.shared.chatOpen } && ["record_chat", "chat_reaction"].contains(kind) ? [] : [.banner, .sound, .list]
    }
}

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        @Bindable var model = model
        if model.account == nil { WatchWelcome() }
        else {
            NavigationStack(path: $model.path) {
                WatchHome().navigationDestination(for: WatchPlace.self) { place in
                    switch place {
                    case .chat: WatchChat()
                    case .partner: WatchPartner()
                    case .care: WatchCare()
                    case .farts: WatchFarts()
                    case .record: WatchFartRecorder()
                    case .status: WatchStatus()
                    case .surprise: WatchSurpriseMaker()
                    case .info: WatchInfo()
                    }
                }
            }
            .overlay { if let festival = model.weather, model.moment == nil { FestivalWeather(festival: festival, start: .now, seconds: 8, amount: 14).id(festival).ignoresSafeArea().allowsHitTesting(false).transition(.opacity) } }
            .overlay { if let moment = model.moment { FestivalStage(moment: moment.stage, small: true, faces: [AnyView(WatchFace(size: 54))]) { model.celebrated() }.ignoresSafeArea().transition(.opacity) } }
            .overlay { if WatchCall.shared.phase != .idle { WatchCallScreen().transition(.opacity) } }.animation(.smooth(duration: 0.3), value: WatchCall.shared.phase == .idle)
            .toolbarVisibility(WatchCall.shared.phase == .idle ? .automatic : .hidden, for: .navigationBar)
            .confirmationDialog(WatchCall.shared.quiet ?? "", isPresented: Binding { WatchCall.shared.quiet != nil } set: { if !$0 { WatchCall.shared.quiet = nil } }, titleVisibility: .visible) { Button("Trotzdem anrufen") { WatchCall.shared.call(force: true) } }
            .task(id: model.mine?.napping?.since) { await model.wonder() }
            .confirmationDialog("Bist du wieder wach?", isPresented: $model.waking, titleVisibility: .visible) { Button("Ja, ich bin wach") { Task { await model.nap("end") } }; Button("Nein, noch nicht", role: .cancel) {} }
            .alert("RJ Love", isPresented: Binding { model.notice != nil } set: { if !$0 { model.notice = nil } }) { Button("OK") {} } message: { Text(model.notice ?? "") }
        }
    }
}

/// Until the iPhone handed over the sign-in.
struct WatchWelcome: View {
    @Environment(WatchModel.self) private var model
    @State private var asking = false
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "heart.fill").font(.system(size: 44)).foregroundStyle(LovePalette.heart).symbolEffect(.breathe)
                Text("RJ Love").font(.title3.bold())
                Text(model.phoneMissing ? "Dein iPhone ist gerade nicht erreichbar. Halte es in die Nähe und versuch es noch einmal." : "Öffne RJ Love einmal auf deinem iPhone und melde dich dort an. Die Uhr übernimmt alles von selbst.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { asking = true; WatchLink.shared.ask(); Task { try? await Task.sleep(for: .seconds(4)); asking = false } } label: {
                    if asking { ProgressView().frame(maxWidth: .infinity) } else { Text("Jetzt verbinden").frame(maxWidth: .infinity) }
                }.buttonStyle(.glassProminent).tint(LovePalette.pink).padding(.top, 4)
            }.padding(.horizontal, 6)
        }
    }
}
