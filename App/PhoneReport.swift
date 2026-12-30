import AVFoundation
import CoreLocation
import SwiftUI
import UIKit
import UserNotifications

/// What this iPhone currently allows RJ Love. It is sent on every opening, so both of you see why something may not arrive.
@MainActor enum PhoneReport {
    static var becameActive = false
    static let pushReceivedKey = "rjlove.last-push-received-at"
    static func notePush(_ date: Date = .now) {
        if let known = UserDefaults.standard.string(forKey: pushReceivedKey)?.rjDate, known >= date { return }
        UserDefaults.standard.set(date.rjISO8601, forKey: pushReceivedKey)
    }
    /// Notifications that arrived while the app was closed are still in the notification centre.
    static func collectPushes() async {
        let dates = await UNUserNotificationCenter.current().deliveredNotifications().filter { $0.request.trigger is UNPushNotificationTrigger }.map(\.date)
        if let newest = dates.max() { notePush(newest) }
    }
    static let backgroundStartKey = "rjlove.last-background-start-at"

    static func current(closed: Bool = false) -> PhonePermissions {
        let location = LocationService.shared
        var report = PhonePermissions()
        switch location.authorizationStatus {
        case .authorizedAlways: report.location = "always"
        case .authorizedWhenInUse: report.location = "when_in_use"
        case .notDetermined: report.location = "not_determined"
        default: report.location = "denied"
        }
        if location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse { report.precise = location.accuracyAuthorization == .fullAccuracy }
        report.backgroundLocation = location.backgroundSharingEnabled
        if let allowed = NotificationCoordinator.shared.allowed { report.notifications = allowed }
        report.microphone = AVAudioApplication.shared.recordPermission == .granted
        report.backgroundRefresh = UIApplication.shared.backgroundRefreshStatus == .available
        report.radio = RadioService.shared.enabled
        report.radioReady = RadioService.shared.joined
        report.backgroundStartAt = UserDefaults.standard.string(forKey: backgroundStartKey)
        report.pushReceivedAt = UserDefaults.standard.string(forKey: pushReceivedKey)
        report.outputVolume = Double(AVAudioSession.sharedInstance().outputVolume)
        report.focusAllowed = FocusService.shared.sharing && FocusService.shared.allowed
        if closed { report.closed = true }
        return report
    }
    /// iOS started RJ Love by itself: the proof that it works without being open.
    static func noteLaunch() {
        let started = Date.now.rjISO8601
        Task {
            // At this point every launch still counts as "background", so look again once a normal opening is on screen.
            try? await Task.sleep(for: .seconds(4))
            guard UIApplication.shared.applicationState == .background, !becameActive else { return }
            UserDefaults.standard.set(started, forKey: backgroundStartKey)
            DebugLogger.shared.log("Von iOS im Hintergrund gestartet", category: "Hintergrund")
        }
    }
}

struct PhoneCheck: Identifiable {
    enum Fix { case location, backgroundSharing, sharing, notifications, microphone, settings, radio, focus }
    let id: String
    let symbol: String
    let good: Bool
    let title: String
    let detail: String
    var fix: Fix?
    /// Worth asking about again on the next opening; the rest may be a deliberate choice.
    var important = false

    /// `name` is nil for the own iPhone.
    static func list(_ report: PhonePermissions, sharing: Bool, lowPower: Bool, name: String?) -> [PhoneCheck] {
        let own = name == nil, who = name ?? "Du"
        func text(_ mine: String, _ theirs: String) -> String { own ? mine : who + " " + theirs }
        var checks: [PhoneCheck] = []
        if !sharing {
            checks.append(.init(id: "location", symbol: "location.slash.fill", good: false, title: text("Du teilst deinen Standort nicht", "teilt den Standort nicht"), detail: "Der Schalter „Live-Standort“ in RJ Love ist aus.", fix: .sharing))
        } else {
            switch report.location {
            case "always":
                checks.append(.init(id: "location", symbol: "location.fill", good: true, title: "Standort: Immer", detail: "Positionen kommen auch, wenn RJ Love nicht offen ist."))
            case "when_in_use":
                checks.append(.init(id: "location", symbol: "location.fill", good: false, title: text("Dein Standort steht nicht auf „Immer“", "hat den Standort nicht auf „Immer“ gestellt"), detail: "Erlaubt ist nur „Beim Verwenden der App“. Ist RJ Love geschlossen, kommt keine neue Position.", fix: .location, important: true))
            case "denied", "not_determined":
                checks.append(.init(id: "location", symbol: "location.slash.fill", good: false, title: text("Dein Standort ist nicht erlaubt", "hat den Standort nicht erlaubt"), detail: "Ohne diese Freigabe gibt es keine Position auf der Karte.", fix: .location, important: true))
            default: break
            }
            if report.backgroundLocation == false, report.location == "always" || report.location == "when_in_use" {
                checks.append(.init(id: "background-location", symbol: "location.circle", good: false, title: text("Du teilst im Hintergrund nicht", "teilt den Standort nicht im Hintergrund"), detail: "Der Schalter „Auch im Hintergrund teilen“ ist aus.", fix: .backgroundSharing, important: true))
            }
            if report.precise == false {
                checks.append(.init(id: "precise", symbol: "scope", good: false, title: text("Dein genauer Standort ist aus", "teilt nur den ungefähren Standort"), detail: "Die Position kann mehrere Kilometer abweichen.", fix: .settings))
            }
        }
        if let on = report.notifications {
            checks.append(.init(id: "notifications", symbol: on ? "bell.fill" : "bell.slash.fill", good: on, title: on ? "Mitteilungen: An" : text("Deine Mitteilungen sind aus", "hat Mitteilungen ausgeschaltet"), detail: on ? own ? "iOS erlaubt sie. Ob sie wirklich ankommen, zeigt der Push-Test unten." : "iOS erlaubt sie dort." : "Verpasste Funksprüche und Nachrichten werden nicht gemeldet.", fix: on ? nil : .notifications, important: !on))
        }
        if let on = report.microphone {
            checks.append(.init(id: "microphone", symbol: on ? "mic.fill" : "mic.slash.fill", good: on, title: on ? "Mikrofon: An" : text("Dein Mikrofon ist nicht erlaubt", "hat das Mikrofon nicht erlaubt"), detail: on ? "Funken ist möglich." : "Sprechen über Funk geht so nicht.", fix: on ? nil : .microphone, important: !on))
        }
        if let on = report.radio {
            let ready = on && report.radioReady != false
            checks.append(.init(id: "radio", symbol: "antenna.radiowaves.left.and.right", good: ready, title: ready ? "Funk: Auf Empfang" : on ? text("Dein Funkkanal ist nicht verbunden", "ist gerade nicht mit dem Funkkanal verbunden") : text("Dein Live-Funk ist aus", "hat den Live-Funk ausgeschaltet"), detail: ready ? "Funksprüche laufen auch bei gesperrtem iPhone." : on ? "Einmal RJ Love öffnen verbindet den Kanal neu." : "Funksprüche kommen als Mitteilung an.", fix: on ? nil : .radio))
        }
        if let on = report.backgroundRefresh {
            checks.append(.init(id: "refresh", symbol: "arrow.clockwise", good: on, title: on ? "Hintergrundaktualisierung: An" : text("Deine Hintergrundaktualisierung ist aus", "hat die Hintergrundaktualisierung ausgeschaltet"), detail: on ? "iOS darf RJ Love zwischendurch wecken." : "iOS weckt RJ Love nicht von selbst, auch nicht für den Standort.", fix: on ? nil : .settings, important: !on))
        }
        if let on = report.focusAllowed {
            checks.append(.init(id: "focus", symbol: "moon.fill", good: on, title: on ? "Fokus-Status: Wird geteilt" : text("Du teilst deinen Fokus-Status nicht", "teilt den Fokus-Status nicht"), detail: on ? "Man sieht, ob ein Fokus an ist, aber nicht welcher." : "Freiwillig. Damit sieht man, wann gerade Ruhe gewünscht ist.", fix: on ? nil : .focus))
        }
        if lowPower { checks.append(.init(id: "power", symbol: "battery.25percent", good: false, title: "Stromsparmodus ist an", detail: "iOS aktualisiert im Hintergrund dann seltener.")) }
        if report.closed == true {
            checks.insert(.init(id: "closed", symbol: "xmark.app.fill", good: false, title: own ? "RJ Love wurde beendet" : "Bei " + who + " wurde RJ Love beendet", detail: "„Standort aktualisieren“ erreicht das iPhone erst wieder, wenn iOS die App startet oder sie geöffnet wird."), at: 0)
        }
        return checks
    }
}

extension AppState {
    var ownChecks: [PhoneCheck] { PhoneCheck.list(PhoneReport.current(), sharing: location.sharingEnabled, lowPower: deviceStatus.lowPowerMode, name: nil) }
    /// nil while the other iPhone has not sent a report yet.
    var partnerChecks: [PhoneCheck]? {
        guard let partner, let presence = partner.presence, let report = presence.permissions else { return nil }
        return PhoneCheck.list(report, sharing: presence.locationSharing == true, lowPower: presence.lowPowerMode == true, name: partner.displayName)
    }
    /// Sent on every opening, and once more after the radio channel had time to connect.
    func reportPhone() async {
        PhoneReport.becameActive = true
        await PhoneReport.collectPushes()
        await refreshPush()
        await NotificationCoordinator.shared.refreshStatus()
        queuePresenceUpload(force: true)
        try? await Task.sleep(for: .seconds(5))
        if UIApplication.shared.applicationState == .active { queuePresenceUpload(force: true) }
    }
    /// Asks the server whether notifications can reach this iPhone at all.
    func refreshPush() async {
        guard phase == .authenticated, let value = try? await api.externalPushStatus() else { return }
        push = value
    }
    /// The reason notifications cannot arrive while RJ Love is closed; nil when nothing is known to be wrong.
    var pushProblem: String? {
        guard let push else { return nil }
        if let first = push.issues.first { return first }
        if push.settings.provider == "apns", let last = push.attempts.first(where: { $0.kind == "alert" }), last.status == "failed" || last.status == "blocked" { return last.reason }
        return nil
    }
    static let permissionAskedKey = "rjlove.permission-reminder-at"
    /// Asks again on the next opening, but not more than once in twelve hours.
    var permissionReminderDue: Bool {
        guard ownChecks.contains(where: { $0.important && !$0.good }) else { return false }
        let last = UserDefaults.standard.object(forKey: Self.permissionAskedKey) as? Date ?? .distantPast
        return Date.now.timeIntervalSince(last) > 12 * 3600
    }
}

@MainActor enum PhoneFix {
    static func run(_ fix: PhoneCheck.Fix, app: AppState) async {
        switch fix {
        case .sharing: app.location.sharingEnabled = true
        case .backgroundSharing: app.location.backgroundSharingEnabled = true; if app.location.authorizationStatus == .authorizedWhenInUse { await always(app) }
        case .location: await always(app)
        case .notifications: if await !NotificationCoordinator.shared.requestAuthorization() { settings() }
        case .microphone: if await !AVAudioApplication.requestRecordPermission() { settings() }
        case .radio: await RadioService.shared.setEnabled(true)
        case .settings: settings()
        case .focus: FocusService.shared.sharing = true; if FocusService.shared.status == .notDetermined { await FocusService.shared.request() } else if !FocusService.shared.allowed { settings() }
        }
        app.queuePresenceUpload(force: true)
    }
    /// iOS shows its own question only once. When nothing appears, the switch is only in the iPhone settings.
    private static func always(_ app: AppState) async {
        let location = app.location
        if location.authorizationStatus == .notDetermined { await location.requestSetupAccess(); return }
        guard location.authorizationStatus == .authorizedWhenInUse else { settings(); return }
        location.requestAlways()
        try? await Task.sleep(for: .seconds(1))
        if UIApplication.shared.applicationState == .active, location.authorizationStatus != .authorizedAlways { settings() }
    }
    static func settings() { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
}
