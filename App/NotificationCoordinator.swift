import Foundation
import AppIntents
import Intents
import UIKit
import UserNotifications

extension Notification.Name {
    static let rjDeviceTokenReceived = Notification.Name("de.rj.love.device-token")
    static let rjLoveNoteArrived = Notification.Name("de.rj.love.love-note")
    static let rjNotificationOpened = Notification.Name("de.rj.love.notification-opened")
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Tapped notification; kept until the app is signed in and on screen.
    @MainActor static var openedURL: URL?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Restarted and not unlocked yet: calls and notifications work, everything else waits for a real start.
        let sealed = SealedLaunch.check()
        SiriMessageHandler.post = { await ChatReplies.siri($0) }; SendLoveMessageIntent.post = { await ChatReplies.siri($0) }; SiriPeople.teach()
        UNUserNotificationCenter.current().delegate = self
        PhoneWatchLink.shared.start(); CallCenter.shared.begin()
        BackgroundRefreshCoordinator.shared.handler = { await BackgroundDeliveryService.shared.run(source: "iOS-Hintergrundaktualisierung") }
        BackgroundRefreshCoordinator.shared.register()
        let action = UNNotificationAction(identifier: "RJ_SCHEDULE_WAKE", title: "Weckruf jetzt einplanen", options: [])
        let awake = UNNotificationAction(identifier: "RJ_AWAKE", title: "Ich bin wach", options: [.authenticationRequired])
        let open = UNNotificationAction(identifier: "RJ_OPEN_WAKE", title: "App öffnen & prüfen", options: [.foreground])
        // Small steps with types: the older compiler on GitHub gives up on one long expression.
        let wake = UNNotificationCategory(identifier: "RJ_WAKE", actions: [awake, action, open], intentIdentifiers: [], options: [])
        let rides: [(String, String)] = [("car", "das Auto"), ("bus", "der Bus"), ("tram", "die Bahn"), ("train", "der Zug")]
        var answers: [UNNotificationAction] = rides.map { (ride: (String, String)) -> UNNotificationAction in
            let icon = UNNotificationActionIcon(systemImageName: PresencePayload.Ride.symbol(ride.0))
            return UNNotificationAction(identifier: "RJ_TRIP_" + ride.0, title: "Es war " + ride.1, options: [], icon: icon)
        }
        answers.append(UNNotificationAction(identifier: "RJ_TRIP_none", title: "Ich bin nicht gefahren", options: [.destructive], icon: UNNotificationActionIcon(systemImageName: "trash")))
        let trip = UNNotificationCategory(identifier: "RJ_TRIP", actions: answers, intentIdentifiers: [], options: [])
        let reply = UNTextInputNotificationAction(identifier: "RJ_REPLY", title: "Antworten", options: [], textInputButtonTitle: "Senden", textInputPlaceholder: "Nachricht")
        let chat = UNNotificationCategory(identifier: "RJ_CHAT", actions: [reply], intentIdentifiers: ["INSendMessageIntent"], options: [])
        let categories: Set<UNNotificationCategory> = [wake, trip, chat]
        UNUserNotificationCenter.current().setNotificationCategories(categories)
        application.registerForRemoteNotifications()
        #if DEBUG
        // Quiet delivery needs no question, so notifications can be looked at in the simulator.
        if ProcessInfo.processInfo.arguments.contains("--lab-quiet-push") { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .provisional]) { _, _ in } }
        #endif
        if sealed { return true }
        PhoneReport.noteLaunch()
        // Ask for the next background refresh at every start, also when iOS started the app itself.
        BackgroundRefreshCoordinator.shared.schedule()
        Task { await NotificationCoordinator.shared.refreshStatus() }
        ConnectionState.shared.start(); Pulse.shared.start(); DeviceStatusService.shared.start()
        LocationService.shared.resumeAfterLaunch()
        SleepCenter.shared.start()
        DriveActivityService.shared.start()
        RadioService.shared.launch()
        return true
    }

    /// Swiped away: iOS no longer delivers silent wakes, so the partner should know why the position stands still.
    func applicationWillTerminate(_ application: UIApplication) { LocationService.shared.prepareForTermination() }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(token, forKey: NotificationCoordinator.deviceTokenKey)
        Task { @MainActor in PushRegistrationStatus.shared.error = nil }
        NotificationCenter.default.post(name: .rjDeviceTokenReceived, object: token)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in
            PushRegistrationStatus.shared.failed(error)
            DebugLogger.shared.log("APNs-Registrierung: \(error.localizedDescription)", category: "Push")
        }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        PhoneReport.notePush()
        if userInfo["rj_event_kind"] as? String == "live_location" {
            let until = (userInfo["rj_live_until"] as? String)?.rjDate
            Task { @MainActor in
                LocationService.shared.answerRequest(until: until)
                // Keep running until a first precise position had a chance to go out.
                try? await Task.sleep(for: .seconds(12))
                completionHandler(.newData)
            }
            return
        }
        if userInfo["rj_event_kind"] as? String == "heartbeat" {
            let completion = BackgroundPushCompletion(completionHandler), link = userInfo["rj_alive"] as? String
            Task { @MainActor in async let signs: Void = SleepSigns.send(); await Heartbeat.answer(link); await signs; completion.finish(.noData) }
            return
        }
        if userInfo["rj_event_kind"] as? String == "surroundings_refresh" {
            Task { @MainActor in
                let completion = BackgroundPushCompletion(completionHandler)
                let limit = Task { @MainActor in try? await Task.sleep(for: .seconds(24)); if !Task.isCancelled { completion.finish(.newData) } }
                DeviceStatusService.shared.start()
                await SurroundingsService.shared.answer()
                limit.cancel(); completion.finish(.newData)
            }
            return
        }
        if userInfo["rj_event_kind"] as? String == "server_state" {
            ConnectionState.shared.stopping((userInfo["rj_stopped_at"] as? String)?.rjDate); completionHandler(.newData); return
        }
        if userInfo["rj_event_kind"] as? String == "profile_refresh" {
            let parts = userInfo["rj_parts"] as? [String] ?? ["all"]
            Task { @MainActor in
                let completion = BackgroundPushCompletion(completionHandler)
                let limit = Task { @MainActor in try? await Task.sleep(for: .seconds(24)); if !Task.isCancelled { completion.finish(.newData) } }
                await ProfileRefresh.answer(Set(parts))
                limit.cancel(); completion.finish(.newData)
            }
            return
        }
        Task { @MainActor in
            let completion = BackgroundPushCompletion(completionHandler)
            let timeout = Task { @MainActor in
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled else { return }
                BackgroundDeliveryService.shared.cancel()
                completion.finish(.failed)
            }
            let success = await BackgroundDeliveryService.shared.run(source: "APNs-Hintergrundpush")
            timeout.cancel()
            completion.finish(success ? .newData : .failed)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let url = Self.destination(info), job = info["rj_job_id"] as? String, awake = response.actionIdentifier == "RJ_AWAKE"
        let opened = response.actionIdentifier == UNNotificationDefaultActionIdentifier || response.actionIdentifier == "RJ_OPEN_WAKE"
        // Opening one clears all the others that were already shown. Planned alarms are pending, not delivered, and stay.
        if opened { center.removeAllDeliveredNotifications() }
        if response.actionIdentifier == "RJ_REPLY", let words = (response as? UNTextInputNotificationResponse)?.userText.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty {
            Task { @MainActor in await ChatReplies.send(words); completionHandler() }
            return
        }
        if response.actionIdentifier.hasPrefix("RJ_TRIP_"), let trip = info["rj_trip_id"] as? String {
            let vehicle = String(response.actionIdentifier.dropFirst(8))
            Task { @MainActor in if vehicle == "none" { try? await APIClient.saved()?.finishTrip(trip, keep: false) } else { try? await APIClient.saved()?.correctTrip(trip, vehicle: vehicle) }; completionHandler() }
            return
        }
        Task { @MainActor in
            if awake, let job {
                try? await APIClient.saved()?.acknowledgePushAlarm(id: job)
                completionHandler(); return
            }
            // A reminder of a photo wish leads straight to the camera, also after "Jetzt nicht".
            if opened, info["rj_event_kind"] as? String == "photo_request_nudge" { InstantCamera.warm(); AppState.wishTapped = .now }
            if opened, let url { AppDelegate.openedURL = url; NotificationCenter.default.post(name: .rjNotificationOpened, object: nil) }
            _ = await BackgroundDeliveryService.shared.run(source: response.actionIdentifier == "RJ_SCHEDULE_WAKE" ? "Mitteilungsaktion ohne App-Oberfläche" : "Mitteilung geöffnet")
            completionHandler()
        }
    }

    /// Whoever opens the app and looks at the chat has read what is shown there, also without touching a notification.
    /// Whatever still waits for an answer stays: alarms, reminders, photo wishes, suggested pictures and updates.
    static func clearRead(before opened: Date) async {
        let center = UNUserNotificationCenter.current(), waiting: Set<String> = ["wake_request", "wake", "love_alarm", "reminder_due", "reminder_notice", "record_photo_request", "photo_request_nudge", "avatar_suggested", "app_update"]
        let read = await center.deliveredNotifications().filter { note in
            let content = note.request.content
            guard note.request.trigger is UNPushNotificationTrigger, note.date <= opened, content.categoryIdentifier != "RJ_WAKE", let kind = content.userInfo["rj_event_kind"] as? String else { return false }
            return !waiting.contains(kind)
        }
        if !read.isEmpty { center.removeDeliveredNotifications(withIdentifiers: read.map(\.request.identifier)) }
    }

    /// Newer kinds open their own screen; everything else follows the address the server sent.
    static func destination(_ info: [AnyHashable: Any]) -> URL? {
        switch info["rj_event_kind"] as? String {
        case "drive_started", "drive_ended", "trip_check": return URL(string: "rjlove://timeline" + ((info["rj_trip_id"] as? String).map { "?trip=" + $0 } ?? ""))
        case "love_note": return URL(string: "rjlove://notes")
        case "avatar_suggested": return URL(string: "rjlove://open?target=chat")
        case "sleep_report": return URL(string: "rjlove://sleep")
        case "app_update": return URL(string: "rjlove://update")
        case "radio_pause": return URL(string: "rjlove://funk")
        default: return (info["rj_url"] as? String).flatMap(URL.init(string:))
        }
    }

    func application(_ application: UIApplication, handlerFor intent: INIntent) -> Any? { intent is INShareFocusStatusIntent ? FocusStatusHandler() : intent is INSendMessageIntent ? SiriMessageHandler() : nil }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.trigger is UNPushNotificationTrigger { Task { @MainActor in PhoneReport.notePush() } }
        if notification.request.content.userInfo["rj_event_kind"] as? String == "love_note" { NotificationCenter.default.post(name: .rjLoveNoteArrived, object: nil) }
        let info = notification.request.content.userInfo, chat = ["record_chat", "chat_reaction"].contains(info["rj_event_kind"] as? String ?? "")
        // Whoever is looking at the conversation sees the message itself.
        // A notification sound makes the iPhone vibrate, so it stays silent while the app is open. Alarms always sound.
        let alarm = notification.request.content.categoryIdentifier.hasPrefix("RJ_WAKE") || info["rj_job_id"] != nil
        // A test somebody just asked for is always shown. Everything else only as a banner if that is switched on.
        let test = ["push_test", "external_test"].contains(info["rj_event_kind"] as? String ?? "")
        Task { @MainActor in
            if chat && ChatStore.shared.seen { completionHandler([]); return }
            if info["rj_silent"] as? Bool == true { completionHandler(.list); return }
            var options: UNNotificationPresentationOptions = .list
            if alarm || test || UserDefaults.standard.bool(forKey: NotificationCoordinator.bannerKey) { options.insert(.banner) }
            if alarm || Haptics.enabled && options.contains(.banner) { options.insert(.sound) }
            completionHandler(options)
        }
    }
}

/// The number on the icon of the app: how many messages wait. The server sends it with every notification, the open app keeps it right.
@MainActor enum AppBadge {
    static func set(_ count: Int) {
        UserDefaults(suiteName: ChatAccess.group)?.set(count, forKey: "rjlove.badge")
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
    }
}

/// An answer typed into the notification itself. It goes through the outbox, so it survives a missing connection.
@MainActor enum ChatReplies {
    /// Spoken to Siri or sent by a shortcut: the same safe way, marked as such. False: it still waits for a connection.
    static func siri(_ words: String) async -> Bool {
        var payload = ChatPayload(); payload.text = String(words.prefix(4000))
        guard let item = try? ChatOutbox.add(payload: payload, drafts: [], reply: "siri") else { return false }
        ChatOutbox.claim(item.id)
        var left = false
        if let transport = ChatTransport() { left = (try? await ChatOutbox.deliver(item, over: transport, claiming: true) { _ in }) != nil }
        if left { ChatOutbox.remove(item.id) } else { try? FileManager.default.removeItem(at: ChatOutbox.home(item.id).appendingPathComponent("claimed")) }
        ChatSender.shared.reload(); ChatSender.shared.kick()
        return left
    }
    /// The same with pictures or a recording, and with the identity of what was sent.
    static func siri(_ words: String, files: [IntentFile]) async throws -> String {
        var payload = ChatPayload(); payload.text = words.isEmpty ? nil : String(words.prefix(4000))
        var drafts: [ChatDraft] = []
        for file in files.prefix(10) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), place = folder.appendingPathComponent((file.filename as NSString).lastPathComponent)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
            try file.data.write(to: place)
            if let draft = await ChatDrafts.file(place) { drafts.append(draft) }
        }
        let item = try ChatOutbox.add(payload: payload, drafts: drafts, reply: "siri", shrink: ChatShrink.on)
        for draft in drafts { try? FileManager.default.removeItem(at: draft.file) }
        ChatOutbox.claim(item.id)
        if let transport = ChatTransport(), (try? await ChatOutbox.deliver(item, over: transport, claiming: true) { _ in }) != nil { ChatOutbox.remove(item.id) }
        else { try? FileManager.default.removeItem(at: ChatOutbox.home(item.id).appendingPathComponent("claimed")) }
        ChatSender.shared.reload(); ChatSender.shared.kick()
        return item.id
    }
    /// Begun by voice, finished by hand: the words wait in the input field. What already stood there stays.
    static func draft(_ words: String) {
        DraftText.shared.append(words, by: "\n")
        AppDelegate.openedURL = URL(string: "rjlove://open?target=chat"); NotificationCenter.default.post(name: .rjNotificationOpened, object: nil)
    }
    static func send(_ words: String) async {
        guard let transport = ChatTransport() else { return }
        var payload = ChatPayload(); payload.text = String(words.prefix(4000))
        // iOS never says where somebody typed. With a paired watch and a locked iPhone it was the wrist, because the iPhone unlocks itself for whoever looks at it.
        var wrist = UIApplication.shared.applicationState != .active && !UIApplication.shared.isProtectedDataAvailable
        // Just woken up, the app needs a moment to know its watch.
        if wrist { for _ in 0..<8 where PhoneWatchLink.shared.stage == .none { try? await Task.sleep(for: .milliseconds(100)) }; wrist = PhoneWatchLink.shared.stage == .installed }
        guard let item = try? ChatOutbox.add(payload: payload, drafts: [], reply: wrist ? "wrist" : "notification") else { return }
        ChatOutbox.claim(item.id)
        if (try? await ChatOutbox.deliver(item, over: transport, claiming: true) { _ in }) != nil { ChatOutbox.remove(item.id) }
        else { try? FileManager.default.removeItem(at: ChatOutbox.home(item.id).appendingPathComponent("claimed")) }
        ChatSender.shared.reload(); ChatSender.shared.kick()
    }
}

@MainActor
final class NotificationCoordinator: ObservableObject {
    var deviceTokenAvailable: Bool { UserDefaults.standard.string(forKey: Self.deviceTokenKey) != nil }
    static let shared = NotificationCoordinator()
    static let deviceTokenKey = "rjlove.apns-device-token"
    /// Banners while RJ Love itself is open. Off unless somebody wants them.
    nonisolated static let bannerKey = "rjlove.banner-in-app"

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private init() {}
    /// nil until iOS answered once.
    private(set) var allowed: Bool?

    /// iOS lets everybody switch these off one by one; then the display stays dark although notifications are allowed.
    @Published private(set) var hiddenOnLockScreen = false
    /// What iOS allows, for the short check in the push settings.
    @Published private(set) var checks: [NotificationCheck] = []
    private static func word(_ setting: UNNotificationSetting) -> String { setting == .enabled ? "An" : setting == .disabled ? "Aus" : "Nicht möglich" }
    func refreshStatus() async {
        defer { allowed = authorizationStatus == .authorized || authorizationStatus == .provisional || authorizationStatus == .ephemeral }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
        checks = settings.authorizationStatus == .notDetermined ? [] : [
            NotificationCheck(name: "Erlaubt", detail: settings.authorizationStatus == .authorized ? "Ja" : settings.authorizationStatus == .provisional ? "Nur leise" : "Nein", good: settings.authorizationStatus == .authorized, symbol: "bell.badge.fill"),
            NotificationCheck(name: "Sperrbildschirm", detail: Self.word(settings.lockScreenSetting), good: settings.lockScreenSetting == .enabled, symbol: "lock.iphone"),
            NotificationCheck(name: "Banner", detail: settings.alertSetting != .enabled || settings.alertStyle == .none ? "Aus" : settings.alertStyle == .alert ? "Bleibt stehen" : "Kurz", good: settings.alertSetting == .enabled && settings.alertStyle != .none, symbol: "rectangle.topthird.inset.filled"),
            NotificationCheck(name: "Zahl am App-Symbol", detail: Self.word(settings.badgeSetting), good: settings.badgeSetting == .enabled, symbol: "app.badge.fill"),
            NotificationCheck(name: "Ton", detail: Self.word(settings.soundSetting), good: settings.soundSetting == .enabled, symbol: "speaker.wave.2.fill"),
            NotificationCheck(name: "Zustellung", detail: settings.scheduledDeliverySetting == .enabled ? "Gesammelt" : "Sofort", good: settings.scheduledDeliverySetting != .enabled, symbol: "bolt.fill"),
            NotificationCheck(name: "Trotz Fokus", detail: Self.word(settings.timeSensitiveSetting), good: settings.timeSensitiveSetting == .enabled, symbol: "moon.fill")]
        hiddenOnLockScreen = settings.authorizationStatus == .authorized && settings.lockScreenSetting == .disabled
    }

    func requestAuthorization() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
            await refreshStatus()
            if granted { UIApplication.shared.registerForRemoteNotifications() }
            return granted
        } catch {
            DebugLogger.shared.log("Mitteilungen: \(error.localizedDescription)", category: "Push")
            return false
        }
    }

    func scheduleLocal(event: RemoteEvent) async {
        guard event.kind != "record_photo_request" else { return }
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.body
        if event.silent { content.interruptionLevel = .passive } else { content.sound = .default }
        content.userInfo = ["rj_event_id": event.id, "rj_event_kind": event.kind, "rj_silent": event.silent]
        let request = UNNotificationRequest(identifier: event.id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// APNs fetch completion must be called exactly once, within the iOS time budget.
@MainActor private final class BackgroundPushCompletion {
    private var handler: ((UIBackgroundFetchResult) -> Void)?
    init(_ handler: @escaping (UIBackgroundFetchResult) -> Void) { self.handler = handler }
    func finish(_ result: UIBackgroundFetchResult) {
        let completion = handler
        handler = nil
        completion?(result)
    }
}


struct NotificationCheck: Identifiable, Equatable { let name: String, detail: String, good: Bool, symbol: String; var id: String { name } }
