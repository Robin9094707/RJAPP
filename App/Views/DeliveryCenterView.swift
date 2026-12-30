import SwiftUI
import UIKit

struct DeliveryCenterView: View {
    @Environment(AppState.self) private var app
    @ObservedObject private var notifications = NotificationCoordinator.shared
    @AppStorage(NotificationCoordinator.bannerKey) private var bannerInApp = false
    @State private var status: ExternalPushStatus?
    @State private var settings = ExternalPushSettings()
    @State private var deliveries: [CommandDelivery] = []
    @State private var loading = false
    @State private var error: String?
    @State private var message: String?
    private var dirty: Bool { status.map { $0.settings != settings } ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                shortCheck(status)
                if status != nil { soundHelp(status) }
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $bannerInApp) { Label("Banner auch bei offener App", systemImage: "rectangle.topthird.inset.filled").font(.headline) }.accessibilityIdentifier("push-banner-in-app")
                    Text(bannerInApp ? "Neues erscheint oben, auch wenn du gerade in RJ Love bist. Im offenen Chat siehst du es direkt." : "Bist du in RJ Love, bleibt es oben ruhig. Weckrufe erscheinen immer.").font(.footnote).foregroundStyle(.secondary)
                }.loveCard()
                if let status {
                    focusSettings
                    alertSettings
                    recipientStatus(status)
                    introduction
                    providerSettings(status)
                    quietSettings
                    integrations(status)
                    activeAlarms(status)
                    deliveryHistory(status)
                } else if loading { ProgressView("Push-Einstellungen laden …") }
                if let error { Label(error, systemImage: "exclamationmark.bubble.fill").font(.footnote).foregroundStyle(.orange).loveCard() }
                if let message { Text(message).font(.footnote).foregroundStyle(LovePalette.cyan).loveCard() }
                Button("Status aktualisieren", systemImage: "arrow.clockwise") { Task { await load() } }
                    .buttonStyle(.bordered).disabled(loading || dirty)
            }.padding(20)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Push & Wecker").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Speichern") { Task { await save() } }.disabled(loading || !dirty)
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 12) {
            LoveEyebrow(text: "Auch wenn RJ Love geschlossen ist")
            Text("Ein Zeichen von dir.").font(.system(size: 31, weight: .bold, design: .rounded))
                .accessibilityIdentifier("rj-delivery-title")
            Text("Nachrichten, Bilder und Weckrufe kommen direkt von RJ Love. Bark und ntfy kannst du weiterhin wählen. Jeder entscheidet für sich.")
                .font(.subheadline).foregroundStyle(.secondary)
        }.loveCard()
    }

    private func recipientStatus(_ status: ExternalPushStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(status.quiet.active ? status.quiet.label : "Du bist erreichbar", systemImage: status.quiet.active ? "moon.zzz.fill" : "bell.badge.fill").font(.headline)
            if let until = status.quiet.until?.rjDate { Text("Ruhe bis \(until.formatted(date: .abbreviated, time: .shortened))").font(.caption) }
            ForEach(status.partners) { partner in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(partner.displayName): \(partner.quiet.active ? partner.quiet.label : "Erreichbar")")
                    if let until = partner.quiet.until?.rjDate { Text("Bis \(until.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(.secondary) }
                }.font(.footnote)
            }
            Label(status.ready ? "Empfang eingerichtet" : "Einrichtung noch offen", systemImage: status.ready ? "checkmark.circle.fill" : "wrench.adjustable.fill")
                .font(.footnote).foregroundStyle(status.ready ? .green : .orange)
            ForEach(status.issues, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
        }.loveCard()
    }

    private func providerSettings(_ status: ExternalPushStatus) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Dein Empfangsweg").font(.headline)
            Picker("Push-App", selection: $settings.provider) {
                Text("RJ Love").tag("apns"); Text("Bark").tag("bark"); Text("ntfy").tag("ntfy")
            }.pickerStyle(.segmented).accessibilityIdentifier("push-provider")
            if settings.provider == "apns" {
                Label("Mitteilungen kommen direkt von RJ Love. Keine zweite App nötig.", systemImage: "checkmark.seal.fill").font(.footnote)
                Text("Weckrufe stellen einen iPhone-Wecker und kommen zusätzlich als Mitteilung mit eigenem Weckton. Eine Mitteilung allein klingelt nicht, wenn das iPhone stumm geschaltet ist.").font(.caption).foregroundStyle(.secondary)
                Toggle("Weckrufe wiederholen erlauben", isOn: $settings.allowCritical)
                repeatLimit
                Toggle("Bei Sendefehler über ntfy versuchen", isOn: $settings.fallbackNtfy)
            }
            if settings.provider == "bark" {
                Link("Bark im App Store öffnen", destination: URL(string: "https://apps.apple.com/app/id1403753865")!)
                Text("1. In Bark einen eigenen Server hinzufügen und diese Adresse einfügen:").font(.footnote)
                copyRow("Dein Bark-Server", status.barkServerURL)
                Text("2. In Bark den Geräteschlüssel oder die Test-URL kopieren und hier einfügen:").font(.footnote)
                TextField("Bark-Geräteschlüssel / Test-URL", text: $settings.barkDeviceKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("bark-device-key")
                Text("3. Speichern. In Bark und in den iOS-Einstellungen Mitteilungen und kritische Hinweise erlauben.").font(.footnote)
                Toggle("Kritische Weckrufe erlauben", isOn: $settings.allowCritical)
                TextField("Bark-Sound (z. B. alarm)", text: $settings.sound).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Stepper("Wecklautstärke: \(settings.volume)/10", value: $settings.volume, in: 0...10)
                repeatLimit
                Text("Ruhezeiten stoppen Wiederholungen immer, auch ohne Zeitlimit.").font(.caption).foregroundStyle(.secondary)
                Text("Eigene Töne zuerst in Bark importieren: CAF, höchstens 30 Sekunden. Hier den Namen eintragen.").font(.caption).foregroundStyle(.secondary)
                Toggle("Bei Bark-Sendefehler über ntfy versuchen", isOn: $settings.fallbackNtfy)
                Text("Der Ersatzversand erfolgt nur bei einem erkannten Sendefehler. Eine von Apple angenommene Nachricht bestätigt den Empfang noch nicht.").font(.caption).foregroundStyle(.secondary)
            }
            if settings.provider == "ntfy" || settings.fallbackNtfy { ntfySettings }
            Button("Einstellungen speichern", systemImage: "checkmark.circle.fill") { Task { await save() } }
                .buttonStyle(.borderedProminent).disabled(loading || !dirty)
            Button("Testnachricht an mich", systemImage: "bell.badge.fill") {
                Task {
                    do { try await app.api.testExternalPush(); message = "Test angefordert. Er kommt über den gewählten Weg."; await refreshStatus() }
                    catch { self.error = error.localizedDescription }
                }
            }.buttonStyle(.bordered).disabled(loading || dirty || !status.ready)
        }.font(.subheadline).loveCard()
    }

    private var repeatLimit: some View {
        Picker("Wiederholungen beenden", selection: $settings.repeatLimitMinutes) {
            Text("Erst wenn ich bestätige").tag(0)
            Text("Nach 15 Minuten").tag(15)
            Text("Nach 30 Minuten").tag(30)
            Text("Nach einer Stunde").tag(60)
            Text("Nach drei Stunden").tag(180)
            Text("Nach acht Stunden").tag(480)
        }
    }
    private var ntfySettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ntfy einrichten").font(.headline)
            TextField("Server", text: $settings.ntfyServerURL).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder)
            TextField("Privates Topic", text: $settings.ntfyTopic).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            SecureField("Zugriffstoken (optional)", text: $settings.ntfyAccessToken).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            copyRow("Server kopieren", settings.ntfyServerURL)
            copyRow("Topic kopieren", settings.ntfyTopic)
            if !settings.ntfyAccessToken.isEmpty { Button("Zugriffstoken kopieren") { copy(settings.ntfyAccessToken) } }
            Text("In der ntfy-App diesen Server und dieses Topic abonnieren. Vollständige Texte werden als normale Mitteilungen versendet. Bei eigenem ntfy-Server hängt die schnelle iOS-Zustellung von dessen APNs-/Upstream-Konfiguration ab.").font(.caption).foregroundStyle(.secondary)
        }
    }

    /// The whole way of a notification at a glance: what iOS allows here and whether the server reaches this phone.
    private func shortCheck(_ status: ExternalPushStatus?) -> some View {
        let checks = notifications.checks + (status.map { [NotificationCheck(name: "Server", detail: $0.ready ? "Verbunden" : "Offen", good: $0.ready, symbol: "server.rack"), NotificationCheck(name: "Ruhezeit", detail: $0.quiet.active ? "Läuft gerade" : "Aus", good: !$0.quiet.active, symbol: "moon.zzz.fill")] } ?? [])
        let open = checks.filter { !$0.good }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: open.isEmpty && !checks.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 34)).foregroundStyle(.white, open.isEmpty && !checks.isEmpty ? Color.green : .orange).contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(notifications.checks.isEmpty ? "Noch nicht erlaubt" : open.isEmpty ? "Alles bereit" : open.count == 1 ? "Eine Sache prüfen" : "\(open.count) Sachen prüfen").font(.headline)
                    Text(open.isEmpty ? "Mitteilungen kommen auf diesem iPhone an." : "Nicht optimal: " + open.map(\.name).joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary)
                }
            }.accessibilityElement(children: .combine)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 10)], alignment: .leading, spacing: 12) {
                ForEach(checks) { check in
                    HStack(spacing: 9) {
                        Image(systemName: check.symbol).font(.footnote.weight(.semibold)).foregroundStyle(check.good ? .green : .orange).frame(width: 28, height: 28).background((check.good ? Color.green : .orange).opacity(0.14), in: Circle())
                        VStack(alignment: .leading, spacing: 0) { Text(check.name).font(.caption).foregroundStyle(.secondary); Text(check.detail).font(.subheadline.weight(.medium)) }.lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                }
            }
            if notifications.checks.isEmpty { Button("Mitteilungen erlauben") { Task { _ = await notifications.requestAuthorization() } }.buttonStyle(.glassProminent) }
            else if !open.isEmpty { Button("In iOS öffnen", systemImage: "gear") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }.buttonStyle(.glass) }
        }.loveCard().task { await notifications.refreshStatus() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in Task { await notifications.refreshStatus() } }
            .accessibilityIdentifier("push-short-check")
    }
    /// Everything that can keep a notification quiet although the iPhone is loud, each with its remedy.
    private func soundHelp(_ status: ExternalPushStatus?) -> some View {
        struct Reason: Identifiable { let id: String, detail: String, button: String; let act: () -> Void }
        func off(_ name: String) -> Bool { notifications.checks.contains { $0.name == name && !$0.good } }
        let phone = { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }
        var reasons: [Reason] = []
        if off("Ton") { reasons.append(Reason(id: "Töne sind in iOS aus", detail: "Schalte dort bei RJ Love „Töne“ ein.", button: "In iOS öffnen", act: phone)) }
        if off("Zustellung") { reasons.append(Reason(id: "Mitteilungen werden gesammelt", detail: "Stelle dort „Sofort zustellen“ ein.", button: "In iOS öffnen", act: phone)) }
        if let style = settings.messageAlert, style != "sound" { reasons.append(Reason(id: style == "silent" ? "Hier ist „Still“ gewählt" : "Hier ist „Nur Vibration“ gewählt", detail: "Deshalb klingt nichts.", button: "Ton einschalten") { settings.messageAlert = "sound" }) }
        if settings.breakFocus == false { reasons.append(Reason(id: "Ein Fokus kann den Ton schlucken", detail: "Dann klingen nur wichtige Nachrichten.", button: "Immer mit Ton") { settings.breakFocus = true }) }
        else if settings.breakFocus == true, off("Trotz Fokus") { reasons.append(Reason(id: "„Dringliche Mitteilungen“ sind in iOS aus", detail: "Ohne sie bleibt es bei einem Fokus still.", button: "In iOS öffnen", act: phone)) }
        if let quiet = status?.quiet, quiet.active { reasons.append(Reason(id: "Deine Ruhezeit läuft gerade", detail: quiet.label + (quiet.until?.rjDate.map { ", bis " + $0.formatted(date: .omitted, time: .shortened) } ?? "") + ". Solange kommt alles ohne Ton.", button: "") {}) }
        else if settings.quietSchedules.contains(where: \.enabled) { reasons.append(Reason(id: "Du hast eine Ruhezeit eingetragen", detail: "In dieser Zeit kommt alles ohne Ton. Ändern kannst du sie weiter unten.", button: "") {}) }
        return VStack(alignment: .leading, spacing: 14) {
            Label(reasons.isEmpty ? "Ton ist bereit" : "Kein Ton? Das kann der Grund sein", systemImage: reasons.isEmpty ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.headline)
            ForEach(reasons) { reason in
                VStack(alignment: .leading, spacing: 6) {
                    Text(reason.id).font(.subheadline.weight(.semibold)); Text(reason.detail).font(.footnote).foregroundStyle(.secondary)
                    if !reason.button.isEmpty { Button(reason.button, action: reason.act).buttonStyle(.glass).controlSize(.small) }
                }
            }
            Text("Ist RJ Love gerade offen, klingt nichts. Zum Ausprobieren tippe auf „Ton testen“ und sperre dein iPhone sofort.").font(.footnote).foregroundStyle(.secondary)
            Button("Ton testen", systemImage: "bell.and.waves.left.and.right") { Task { do { try await app.api.testExternalPush(); message = "Test angefordert. Er kommt über den gewählten Weg." } catch { self.error = error.localizedDescription } } }.buttonStyle(.glass).disabled(dirty || loading).accessibilityIdentifier("push-sound-test")
            if dirty { Text("Deine Änderung gilt nach „Speichern“ oben.").font(.footnote.weight(.medium)).foregroundStyle(.orange) }
        }.loveCard().accessibilityIdentifier("push-sound-help")
    }
    @ViewBuilder private var focusSettings: some View {
        if let breaks = settings.breakFocus, settings.provider == "apns" {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(get: { breaks }, set: { settings.breakFocus = $0 })) { Label("Immer mit Ton, auch bei Fokus", systemImage: "bell.and.waves.left.and.right.fill").font(.headline) }.accessibilityIdentifier("push-break-focus")
                Text(breaks ? "Jede Nachricht kommt so an wie eine wichtige, auch bei „Nicht stören“. In iOS muss dafür „Dringliche Mitteilungen“ an sein. Deine eigenen Ruhezeiten unten bleiben still." : "Bei Fokus bleibt es ruhig. Nur Weckrufe und als wichtig markierte Nachrichten kommen durch.").font(.footnote).foregroundStyle(.secondary)
                Text("Gilt nur für dein iPhone.").font(.footnote).foregroundStyle(.secondary)
            }.loveCard()
        }
    }
    @ViewBuilder private var alertSettings: some View {
        if let style = settings.messageAlert, settings.provider == "apns" {
            VStack(alignment: .leading, spacing: 14) {
                Label("Ton & Vibration", systemImage: "iphone.radiowaves.left.and.right").font(.headline)
                Picker("Mitteilungen", selection: Binding(get: { style }, set: { settings.messageAlert = $0 })) {
                    Text("Ton").tag("sound"); Text("Nur Vibration").tag("vibrate"); Text("Still").tag("silent")
                }.pickerStyle(.segmented).accessibilityIdentifier("push-alert-style")
                Text(style == "silent" ? "Das Display geht an, aber nichts klingt oder vibriert." : style == "vibrate" ? "Das iPhone vibriert, bleibt aber leise." : "Mit dem normalen Mitteilungston und Vibration.").font(.footnote)
                Text("Ob dein iPhone immer, nur im Stummmodus oder nur im Lautmodus vibriert, legst du in den iPhone-Einstellungen unter „Töne & Haptik“ fest. Das gilt für alle Apps. Weckrufe klingen immer.").font(.footnote).foregroundStyle(.secondary)
            }.loveCard()
        }
    }
    private var quietSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Deine Ruhezeiten", systemImage: "moon.zzz.fill").font(.headline)
            Toggle("Wichtige Nachrichten trotzdem zustellen", isOn: Binding(get: { settings.urgentBreaksQuiet ?? true }, set: { settings.urgentBreaksQuiet = $0 }))
            if let wakes = settings.quietWakesScreen { Toggle("Display trotzdem kurz einschalten", isOn: Binding(get: { wakes }, set: { settings.quietWakesScreen = $0 })) }
            Text("Während deiner Ruhezeit gehen keine kritischen Hinweise oder Weckrufe raus. Laufende Wiederholungen enden. Normale Nachrichten kommen ohne Ton. Der manuelle Nicht-stören-Status sperrt zusätzlich normale Hinweise.").font(.footnote).foregroundStyle(.secondary)
            ForEach($settings.quietSchedules) { $schedule in
                QuietScheduleEditor(schedule: $schedule)
                Button("Ruheplan entfernen", role: .destructive) { settings.quietSchedules.removeAll { $0.id == schedule.id } }.font(.caption)
                Divider()
            }
            Button("Ruheplan hinzufügen", systemImage: "plus.circle") { settings.quietSchedules.append(QuietSchedule()) }
                .disabled(settings.quietSchedules.count >= 20)
            Text("Die Wochentage beziehen sich auf den Beginn der Ruhezeit. 20:00–06:00 läuft bis zum nächsten Morgen; gleiche Start- und Endzeit bedeutet 24 Stunden. Jeder verwaltet seine eigenen Grenzen.").font(.caption).foregroundStyle(.secondary)
        }.loveCard()
    }

    private func integrations(_ status: ExternalPushStatus) -> some View {
        DisclosureGroup("Dein Zugang für Automationen") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Diese private URL kann Nachrichten oder geplante Weckrufe an dein Konto senden. Nur für eigene Automationen kopieren.").font(.caption)
                Button("Private Webhook-URL kopieren") { copy(status.integrationURL) }
                Text("POST mit JSON, z. B.:").font(.caption)
                Text(#"{"title":"Guten Morgen","body":"Zeit aufzustehen 💗","alarm":true,"repeat_until_ack":true}"#)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Text("Optional: due_at als ISO-8601-Zeit mit Zeitzone. Auch diese Aufträge beachten deine Ruhezeiten. ChatGPT-Aufgaben müssen die URL tatsächlich aufrufen können; allein das Kopieren verbindet sie noch nicht.").font(.caption).foregroundStyle(.secondary)
            }.padding(.top, 12)
        }.loveCard()
    }

    @ViewBuilder private func activeAlarms(_ status: ExternalPushStatus) -> some View {
        if !status.activeAlarms.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Label("Deine Weckrufe", systemImage: "alarm.waves.left.and.right.fill").font(.headline)
                ForEach(status.activeAlarms) { alarm in
                    Text(alarm.message).font(.subheadline)
                    Text("Alle 45 Sekunden · endet nach Bestätigung, bei Ruhezeit oder deiner gewählten Zeitgrenze.").font(.caption).foregroundStyle(.secondary)
                    Button("Bin wach · beenden", systemImage: "checkmark.circle.fill") {
                        Task { do { try await app.api.acknowledgePushAlarm(id: alarm.id); await refreshStatus() } catch { self.error = error.localizedDescription } }
                    }.buttonStyle(.borderedProminent)
                    Divider()
                }
            }.loveCard()
        }
    }

    private func deliveryHistory(_ status: ExternalPushStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            DisclosureGroup("Zustellung & gesendete Weckrufe") {
                ForEach(deliveries) { delivery in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(delivery.message).font(.subheadline.bold())
                        Text(delivery.title).font(.caption)
                        if let reason = delivery.reason { Text(reason).font(.caption).foregroundStyle(.secondary) }
                    }.padding(.vertical, 6)
                }
                ForEach(status.attempts) { attempt in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(attempt.kind) · \(attempt.status)").font(.caption.bold())
                        Text(attempt.reason).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
            }
            Text("Eine Weckmitteilung klingelt bis zu 30 Sekunden. Server-Wiederholungen brauchen Internet. iOS-Berechtigungen, die Lautstärke und Apples Zustellung bestimmen, ob du es hörst.").font(.caption).foregroundStyle(.secondary)
        }.loveCard()
    }

    private func copyRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Button(title, systemImage: "doc.on.doc") { copy(value) }.font(.footnote)
        }
    }
    private func copy(_ value: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(300)])
        message = "Kopiert."
    }
    private func refreshStatus() async {
        do { status = try await app.api.externalPushStatus(); deliveries = try await app.api.commandDeliveries() }
        catch { self.error = error.localizedDescription }
    }
    private func load() async {
        guard !loading else { return }; loading = true; defer { loading = false }
        do { let value = try await app.api.externalPushStatus(); status = value; settings = value.settings; deliveries = try await app.api.commandDeliveries(); error = nil }
        catch { self.error = error.localizedDescription }
    }
    private func save() async {
        guard !loading else { return }; loading = true; defer { loading = false }
        do { let value = try await app.api.saveExternalPush(settings); status = value; settings = value.settings; error = nil; message = "Deine Push-Einstellungen sind gespeichert." }
        catch { self.error = error.localizedDescription }
    }
}

private struct QuietScheduleEditor: View {
    @Binding var schedule: QuietSchedule
    private let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Ruheplan aktiv", isOn: $schedule.enabled)
            TextField("Sichtbarer Schlafstatus", text: $schedule.label).textFieldStyle(.roundedBorder)
            DatePicker("Ab", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
            DatePicker("Bis", selection: timeBinding(\.end), displayedComponents: .hourAndMinute)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<7) { day in
                        Button(weekdays[day]) {
                            if schedule.days.contains(day) { schedule.days.removeAll { $0 == day } }
                            else { schedule.days.append(day); schedule.days.sort() }
                        }.buttonStyle(.bordered).tint(schedule.days.contains(day) ? LovePalette.pink : .secondary)
                            .accessibilityLabel("\(weekdays[day]): \(schedule.days.contains(day) ? "aktiv" : "inaktiv")")
                    }
                }
            }
            TextField("Zeitzone", text: $schedule.timezone).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            if schedule.days.isEmpty { Text("Wähle mindestens einen Wochentag.").font(.caption).foregroundStyle(.orange) }
        }.font(.subheadline)
    }
    private func timeBinding(_ keyPath: WritableKeyPath<QuietSchedule, String>) -> Binding<Date> {
        Binding(get: {
            let parts = schedule[keyPath: keyPath].split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: parts.first ?? 22, minute: parts.last ?? 0)) ?? .now
        }, set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            schedule[keyPath: keyPath] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        })
    }
}
