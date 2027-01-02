import SwiftUI

/// Everything both iPhones share with each other, side by side.
struct PartnerFactsView: View {
    @Environment(AppState.self) private var app
    @State private var refresh = ProfileRefresh()
    @State private var showingTimes = false
    private var partner: PartnerSnapshot? { app.partner }
    private var presence: PresencePayload? { partner?.presence }
    private var activity: PartnerActivity? { partner.flatMap { app.activity[$0.id] } }
    private var name: String { partner?.displayName ?? "Schatzi" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 8) {
                    Text(name).font(.loveDisplay(34, weight: .heavy))
                    if let status = presence?.visibleStatus { Text(status).font(.title3).multilineTextAlignment(.center) }
                    ViewThatFits { HStack(spacing: 8) { stands }; VStack(spacing: 6) { stands } }
                }.frame(maxWidth: .infinity).padding(.top, 8)
                PhonePair(mine: app.myStatus, partner: presence, partnerName: name)
                live
                OldDataCard()
                if let audio = presence?.audio { AudioDeviceCard(audio: audio, music: presence?.music, name: name, updated: presence?.updatedAt?.rjDate) }
                pauses
                PartnerNotice()
                details
                LoveGroup("Zusammen") {
                    row("Unsere Wege", "point.bottomleft.forward.to.point.topright.scurvepath.fill", LovePalette.cyan) { JourneyView() }
                    LoveRowDivider()
                    row("Wo ist \(name)?", "location.fill", LovePalette.pink) { PartnerMapView() }
                    LoveRowDivider()
                    row("Etwas malen", "paintbrush.pointed.fill", LovePalette.violet) { LoveNotesView() }
                    LoveRowDivider()
                    row("Jahrestag und Countdowns", "calendar.badge.heart", LovePalette.coral) { CountdownHubView() }
                    LoveRowDivider()
                    row("Diagnose beider iPhones", "stethoscope", LovePalette.blue) { PhoneDiagnosisView() }
                }
                times
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Genaue Angaben").navigationBarTitleDisplayMode(.inline)
        .refreshable { _ = await app.syncNow(showErrors: false) }
        .onDisappear { refresh.stop() }
        .accessibilityIdentifier("partner-profile")
    }

    /// Every part has its own age and can be asked for on its own.
    @ViewBuilder private var stands: some View {
        ForEach(DataPart.allCases.filter { $0.date(presence) != nil && !$0.old(presence) }) { part in
            HStack(spacing: 5) { Image(systemName: part.symbol).font(.caption).foregroundStyle(.secondary).accessibilityHidden(true); StandLine(part: part) }
        }
    }
    private var live: some View {
        VStack(spacing: 9) {
            Button { refresh.start(app: app) } label: {
                HStack(spacing: 9) {
                    if refresh.state == .asking { ProgressView().tint(.white) } else { Image(systemName: "dot.radiowaves.left.and.right") }
                    Text(refresh.state == .asking ? "\(name)s iPhone antwortet gleich …" : "Live aktualisieren")
                }.font(.system(.headline, design: .rounded)).frame(maxWidth: .infinity)
            }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(refresh.state == .asking || app.features?.profileRefreshEnabled == false).accessibilityIdentifier("profile-refresh")
            switch refresh.state {
            case .fresh: Label("Gerade frisch von \(name)s iPhone", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(.green)
            case .silent: Text("Noch keine Antwort. Das iPhone ist vielleicht offline, oder RJ Love wurde dort weggewischt. Du siehst den letzten Stand.").font(.footnote).foregroundStyle(.secondary)
            default: EmptyView()
            }
        }
    }
    @ViewBuilder private var pauses: some View {
        if let until = presence?.radioPause {
            HStack(spacing: 13) {
                LoveIcon(symbol: "pause.fill", tint: LovePalette.coral, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Funkpause bis " + JourneyText.time(until)).font(.headline)
                    if let words = presence?.radioPauseMessage, !words.isEmpty { Text(words).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }.loveCard()
        }
    }
    private var details: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            LoveMetric(title: "Akku", value: (presence?.batteryLevel.map { "\($0) %" } ?? "–") + (presence?.batteryState == "charging" ? " · lädt" : ""), symbol: "battery.75percent", tint: (presence?.batteryLevel ?? 100) <= 20 ? .red : .green)
            LoveMetric(title: "Stromsparmodus", value: yes(presence?.lowPowerMode), symbol: "leaf.fill", tint: .orange)
            LoveMetric(title: "Verbindung", value: ConnectionLabel.text(presence), symbol: ConnectionLabel.symbol(presence?.networkType), tint: LovePalette.blue)
            LoveMetric(title: "Fokus", value: presence?.focused.map { $0 ? "An" : "Aus" } ?? "Nicht geteilt", symbol: "moon.fill", tint: LovePalette.violet)
            LoveMetric(title: "Ruhe in RJ Love", value: presence?.rest.map { "Bis " + CalmText.clock($0.until) } ?? "Aus", symbol: "bell.slash.fill", tint: LovePalette.violet)
            LoveMetric(title: "Lautstärke", value: presence?.permissions?.outputVolume.map { "\(Int(($0 * 100).rounded())) %" } ?? "–", symbol: "speaker.wave.2.fill", tint: LovePalette.cyan)
            LoveMetric(title: "Bewegung", value: motion, symbol: MotionPresentation.symbol(presence?.motion ?? ""), tint: LovePalette.cyan)
            LoveMetric(title: "Schritte heute", value: presence?.steps?.formatted() ?? "–", symbol: "shoeprints.fill", tint: LovePalette.pink)
            LoveMetric(title: "RJ Love", value: presence?.appVersion ?? "–", symbol: "heart.circle.fill", tint: LovePalette.pink)
            LoveMetric(title: "iOS", value: presence?.iosVersion ?? "–", symbol: "apple.logo", tint: LovePalette.cyan)
            LoveMetric(title: "Temperatur", value: Warmth(presence)?.title ?? "–", symbol: Warmth(presence)?.symbol ?? "thermometer.medium", tint: Warmth(presence)?.tint ?? .gray)
            LoveMetric(title: "In der App", value: presence?.appState == "foreground" && activity?.recentlyActive(at: .now) == true ? "Gerade jetzt" : "Gerade nicht", symbol: "hand.tap.fill", tint: LovePalette.coral)
        }
    }
    private var motion: String {
        guard let value = presence?.motion, value != "Unbekannt" else { return "–" }
        if value == "Auto", let speed = presence?.speed, speed > 1 { return "Auto · " + JourneyText.speed(speed) }
        return MotionPresentation.title(value)
    }
    private func yes(_ value: Bool?) -> String { value.map { $0 ? "An" : "Aus" } ?? "–" }
    private func row<Destination: View>(_ title: String, _ symbol: String, _ tint: Color, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink { destination() } label: {
            HStack(spacing: 13) { LoveIcon(symbol: symbol, tint: tint, size: 30); Text(title).foregroundStyle(.primary); Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.contentShape(Rectangle()).frame(minHeight: 36)
        }.buttonStyle(.plain)
    }
    /// The exact times, folded away because they only matter when something seems stuck.
    private var times: some View {
        DisclosureGroup("Genaue Zeiten", isExpanded: $showingTimes) {
            TimelineView(.periodic(from: .now, by: 15)) { _ in
                VStack(alignment: .leading, spacing: 16) {
                    ActivityDateRow(title: "App zuletzt geöffnet", date: partner.flatMap { app.lastOpened[$0.id] }, symbol: "app.badge", detail: "Ein bestätigtes Öffnen im Vordergrund.")
                    ActivityDateRow(title: "Zuletzt in der App aktiv", date: activity?.foregroundAt, symbol: "hand.tap", detail: "Letzter empfangener Kontakt aus der geöffneten App.")
                    ActivityDateRow(title: "Gerätedaten aktualisiert", date: presence?.updatedAt, symbol: "arrow.triangle.2.circlepath", detail: "Akku, Bewegung und freigegebene Gerätedaten am Server angekommen.")
                    ActivityDateRow(title: "Hintergrund erfolgreich", date: activity?.backgroundSyncAt, symbol: "arrow.clockwise.icloud", detail: activity?.backgroundSource ?? "Noch kein erfolgreicher Hintergrundabgleich bestätigt.")
                    ActivityDateRow(title: "Standort aufgenommen", date: presence?.locationTimestamp, symbol: "location.fill", detail: presence?.locationSharing == true ? "Zeitpunkt der Standortmessung auf dem anderen iPhone." : "Standort ist momentan nicht freigegeben.")
                    ActivityDateRow(title: "Health ausgewertet", date: presence?.healthUpdatedAt, symbol: "heart.text.square", detail: "Zeitpunkt der zuletzt geteilten Health-Zusammenfassung.")
                    ActivityDateRow(title: "Auf deinem iPhone abgeglichen", date: app.lastSync?.rjISO8601, symbol: "iphone", detail: "Wann diese App den Server zuletzt erfolgreich abgerufen hat.")
                }.padding(.top, 14)
            }
        }.font(.headline).tint(LovePalette.pink).loveCard()
    }
}
private struct ActivityDateRow: View {
    let title: String, date: String?, symbol: String, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(LovePalette.violet).frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.bold())
                if let value = date?.rjDate {
                    Text(value, style: .relative).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Text(value.formatted(.dateTime.day().month(.wide).year().hour().minute().second())).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else { Text("Noch nicht bestätigt").font(.subheadline).foregroundStyle(.secondary) }
                Text(detail).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }
}
