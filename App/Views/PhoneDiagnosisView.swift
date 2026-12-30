import SwiftUI

private struct PhoneCheckRow: View {
    @Environment(AppState.self) private var app
    let check: PhoneCheck
    @State private var working = false
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: check.symbol).font(.body.weight(.semibold)).foregroundStyle(check.good ? Color.green : Color.orange).frame(width: 26).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(check.title).font(.subheadline.weight(.semibold))
                Text(check.detail).font(.caption).foregroundStyle(.secondary)
                if let fix = check.fix {
                    Button(fix == .settings ? "In den Einstellungen ändern" : "Jetzt einschalten") { working = true; Task { await PhoneFix.run(fix, app: app); working = false } }
                        .font(.caption.weight(.semibold)).buttonStyle(.bordered).tint(LovePalette.pink).disabled(working).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: check.good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(check.good ? Color.green : Color.orange).padding(.top, 3).accessibilityLabel(check.good ? "In Ordnung" : "Achtung")
        }.accessibilityElement(children: .contain)
    }
}

/// Both iPhones next to each other: what is allowed, and whether RJ Love really works in the background.
struct PhoneDiagnosisView: View {
    @Environment(AppState.self) private var app
    @ObservedObject private var location = LocationService.shared
    @ObservedObject private var notifications = NotificationCoordinator.shared
    @State private var radio = RadioService.shared
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                card("Mein iPhone", checks: app.ownChecks.isEmpty ? nil : app.ownChecks, sent: app.lastPresenceUpload == .distantPast ? nil : app.lastPresenceUpload,
                     background: UserDefaults.standard.string(forKey: "rjlove.last-background-location-at"), start: UserDefaults.standard.string(forKey: PhoneReport.backgroundStartKey), version: RJVersion.app, push: UserDefaults.standard.string(forKey: PhoneReport.pushReceivedKey))
                PushPathCard()
                card(name, checks: app.partnerChecks?.map { var check = $0; check.fix = nil; return check }, sent: app.partner?.presence?.updatedAt?.rjDate,
                     background: app.partner.flatMap { app.activity[$0.id]?.backgroundSyncAt }, start: app.partner?.presence?.permissions?.backgroundStartAt, version: app.partner?.presence?.appVersion, push: app.partner?.presence?.permissions?.pushReceivedAt)
                Text("Nach einem Update über TestFlight öffnet RJ Love bitte beide einmal. Erst dann verbindet iOS Funk und Standort wieder im Hintergrund. Wegwischen ist nicht nötig, es macht die App nicht schneller.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(20).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Diagnose").navigationBarTitleDisplayMode(.inline)
        .task { await notifications.refreshStatus(); await PhoneReport.collectPushes(); await app.refreshPush(); app.queuePresenceUpload(force: true) }
        .refreshable { await notifications.refreshStatus(); await PhoneReport.collectPushes(); await app.refreshPush(); app.queuePresenceUpload(force: true); _ = await app.syncNow(showErrors: false) }
        .accessibilityIdentifier("phone-diagnosis")
    }
    private func card(_ title: String, checks: [PhoneCheck]?, sent: Date?, background: String?, start: String?, version: String?, push: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.title3.bold())
                Spacer()
                if let checks {
                    let open = checks.filter { !$0.good }.count
                    Text(open == 0 ? "Alles bereit" : open == 1 ? "1 Hinweis" : "\(open) Hinweise").font(.caption.weight(.bold)).foregroundStyle(open == 0 ? .green : .orange)
                }
            }
            if let checks { ForEach(checks) { PhoneCheckRow(check: $0) } }
            else { Text("Noch keine Diagnose. Sie kommt, sobald dort die neue App-Version geöffnet wurde und der Server aktuell ist.").font(.subheadline).foregroundStyle(.secondary) }
            Divider()
            line("Zuletzt gemeldet", sent)
            line("Zuletzt im Hintergrund aktiv", background?.rjDate)
            line("Zuletzt von iOS selbst gestartet", start?.rjDate)
            line("Zuletzt Push von Apple empfangen", push?.rjDate)
            if let version { HStack { Text("App-Version"); Spacer(); Text(version).foregroundStyle(.secondary) }.font(.caption) }
        }.loveCard()
    }
    private func line(_ title: String, _ date: Date?) -> some View {
        HStack { Text(title); Spacer(); Text(date.map { $0.formatted(.relative(presentation: .named)) } ?? "Noch nicht").foregroundStyle(.secondary) }.font(.caption)
    }
}

/// The whole way of a notification: server, Apple, this iPhone. The test says where it stops.
private struct PushPathCard: View {
    @Environment(AppState.self) private var app
    @State private var testing = false
    @State private var result: (good: Bool, text: String)?
    @State private var switching = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Push-Test").font(.title3.bold())
            if let push = app.push {
                step(push.settings.provider == "apns", push.settings.provider == "apns" ? "Empfangsweg: RJ Love" : "Empfangsweg: " + (push.settings.provider == "bark" ? "Bark" : "ntfy"),
                     push.settings.provider == "apns" ? "Mitteilungen kommen direkt in diese App." : "Mitteilungen gehen an die andere App, nicht an RJ Love.")
                if push.settings.provider != "apns" {
                    Button("Auf RJ Love umstellen") { switching = true; Task {
                        var settings = push.settings; settings.provider = "apns"
                        do { app.push = try await app.api.saveExternalPush(settings) } catch { result = (false, error.localizedDescription) }
                        switching = false } }.buttonStyle(.bordered).tint(LovePalette.pink).disabled(switching)
                }
                if let apple = push.apple { step(apple.ok, apple.ok ? "Server erreicht Apple" : "Server und Apple", apple.text) }
                ForEach(push.issues.filter { $0 != push.apple?.text }, id: \.self) { step(false, "Noch nicht bereit", $0) }
                if push.quiet.active { step(false, "Ruhezeit: " + push.quiet.label, "Mitteilungen kommen gerade leise oder gar nicht.") }
                if let last = push.attempts.first(where: { $0.kind == "alert" }) { step(last.status == "accepted", last.status == "accepted" ? "Letzte Mitteilung: von Apple angenommen" : "Letzte Mitteilung: nicht gesendet", last.status == "accepted" ? "" : last.reason) }
            } else { Text("Der Server hat den Push-Status noch nicht gemeldet.").font(.subheadline).foregroundStyle(.secondary) }
            if let result { step(result.good, result.good ? "Angekommen" : "Nicht angekommen", result.text) }
            Button { Task { await test() } } label: {
                HStack { if testing { ProgressView() }; Text(testing ? "Warte auf die Mitteilung …" : "Mitteilung testen") }.frame(maxWidth: .infinity)
            }.buttonStyle(.borderedProminent).tint(LovePalette.pink).disabled(testing).accessibilityIdentifier("push-path-test")
        }.loveCard()
    }
    private func step(_ good: Bool, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(good ? Color.green : Color.orange).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }
    private func test() async {
        testing = true; result = nil; defer { testing = false }
        let start = Date.now
        do { try await app.api.testExternalPush() } catch { await app.refreshPush(); result = (false, error.localizedDescription); return }
        while Date.now.timeIntervalSince(start) < 25 {
            try? await Task.sleep(for: .milliseconds(500))
            if let received = UserDefaults.standard.string(forKey: PhoneReport.pushReceivedKey)?.rjDate, received >= start.addingTimeInterval(-1) {
                await app.refreshPush(); app.queuePresenceUpload(force: true); Haptics.success()
                result = (true, "Apple hat die Mitteilung auf dieses iPhone gebracht. Das klappt auch bei geschlossener App."); return
            }
        }
        await app.refreshPush()
        let last = app.push?.attempts.first { ($0.createdAt.rjDate ?? .distantPast) >= start.addingTimeInterval(-5) }
        if app.push?.settings.provider != "apns" { result = (false, "Der Test ging an die andere App. Stelle den Empfangsweg auf RJ Love um.") }
        else if last?.status == "accepted" { result = (false, "Apple hat sie angenommen, das iPhone hat sie aber nicht bekommen. Prüfe VPN oder Werbeblocker, wechsle kurz zwischen WLAN und Mobilfunk und versuche es erneut.") }
        else if let last { result = (false, last.reason) }
        else { result = (false, "Der Server hat noch keinen Versand gemeldet. Versuche es in einer Minute erneut.") }
    }
}

/// Own iPhone: notifications cannot arrive while RJ Love is closed.
struct PushNotice: View {
    @Environment(AppState.self) private var app
    var body: some View {
        if let problem = app.pushProblem {
            Button { app.showingDiagnosis = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "bell.slash.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mitteilungen erreichen dich gerade nicht").font(.footnote.weight(.semibold))
                        Text(problem).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }.padding(12).background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.lovePress)
        }
    }
}

/// One line per problem on the other iPhone; opens the diagnosis.
struct PartnerNotice: View {
    @Environment(AppState.self) private var app
    /// Only these checks, or all that matter when empty.
    var only: Set<String> = []
    @State private var showing = false
    private var checks: [PhoneCheck] { (app.partnerChecks ?? []).filter { !$0.good && (only.isEmpty ? $0.important || $0.id == "closed" : only.contains($0.id)) } }
    var body: some View {
        if let first = checks.first {
            Button { showing = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: first.symbol).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.title).font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                        if checks.count > 1 { Text(checks.count == 2 ? "und 1 weiterer Hinweis" : "und \(checks.count - 1) weitere Hinweise").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(12).background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.lovePress).accessibilityIdentifier("partner-notice")
                .sheet(isPresented: $showing) { NavigationStack { PhoneDiagnosisView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { showing = false } } } } }
        }
    }
}

/// Shown on opening while something important is switched off on this iPhone.
struct PermissionReminderView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var location = LocationService.shared
    @ObservedObject private var notifications = NotificationCoordinator.shared
    @Environment(\.scenePhase) private var phase
    @State private var refresh = 0
    private var open: [PhoneCheck] { _ = refresh; return app.ownChecks.filter { $0.important && !$0.good } }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(open.isEmpty ? "Alles bereit." : "Damit nichts verloren geht").font(.loveDisplay(30, weight: .heavy))
                    Text(open.isEmpty ? "RJ Love kann jetzt auch im Hintergrund arbeiten." : "Das ist auf diesem iPhone noch nicht erlaubt. \(app.partner?.displayName ?? "Dein Lieblingsmensch") sieht denselben Hinweis.").foregroundStyle(.secondary)
                    ForEach(open) { PhoneCheckRow(check: $0) }
                    if open.contains(where: { $0.id == "location" }) {
                        Text("Öffnen sich die Einstellungen: „Standort“ antippen und „Immer“ wählen.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(LoveBackground())
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(open.isEmpty ? "Fertig" : "Später") { dismiss() } } }
        }
        .onChange(of: phase) { _, value in if value == .active { Task { await notifications.refreshStatus(); refresh += 1; app.queuePresenceUpload(force: true) } } }
        .accessibilityIdentifier("permission-reminder")
    }
}
