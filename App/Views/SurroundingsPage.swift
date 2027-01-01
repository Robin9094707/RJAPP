import Charts
import SwiftUI

/// Both of you next to each other, told like a conversation: the other one on the left, you on the right.
struct SurroundingsPage: View {
    /// Lies above the conversation; the way back is then "Fertig" and not a button into the chat.
    var overChat = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var app
    @State private var service = SurroundingsService.shared
    @State private var mine = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var enabled: Bool { app.features?.surroundingsEnabled == true || SurroundingsService.preview }
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                head
                if enabled {
                    ScreenCompareCard()
                    PhoneCompareCard()
                    if app.features?.batteryHistoryEnabled == true || SurroundingsService.preview { BatteryCompareCard() }
                    if app.features?.chatNumbersEnabled == true || SurroundingsService.preview { ChatNumbersTeaser() }
                    around
                    SurroundingsSwitches()
                } else {
                    ContentUnavailableView("Erst den Server aktualisieren", systemImage: "server.rack", description: Text("Der Vergleich braucht Server 13.1.0."))
                }
            }.padding(.horizontal, 18).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).modifier(WayBack(overChat: overChat) { dismiss() }).navigationTitle("Vergleich").navigationBarTitleDisplayMode(.inline)
        .refreshable { service.refresh(app: app); while service.state == .working { try? await Task.sleep(for: .milliseconds(300)) } }
        .task { await service.load(app: app); service.whenActive(app: app) }
        .accessibilityIdentifier("surroundings-page")
    }
    private var head: some View {
        VStack(spacing: 12) {
            HStack(spacing: -14) {
                PartnerAvatar(name: name, size: 74).zIndex(1)
                PartnerAvatar(name: app.me?.displayName ?? "Du", size: 74, mine: true)
            }
            Text("\(name) & du").font(.loveDisplay(26, weight: .bold)).multilineTextAlignment(.center)
            if enabled {
                Button { Haptics.impact(.soft); service.refresh(app: app) } label: {
                    HStack(spacing: 7) {
                        if service.state == .working { ProgressView().controlSize(.small) } else { Image(systemName: service.state == .fresh ? "checkmark" : "arrow.clockwise").font(.footnote.weight(.bold)) }
                        TimelineView(.periodic(from: .now, by: 20)) { line in Text(words(line.date)).font(.subheadline.weight(.medium)).monospacedDigit() }
                    }.padding(.horizontal, 15).padding(.vertical, 9).contentShape(Capsule())
                }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()).disabled(service.state == .working).accessibilityIdentifier("surroundings-refresh")
                if service.state == .silent { Text("\(name)s iPhone hat gerade nicht geantwortet. Du siehst den letzten Stand.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).transition(.opacity) }
            }
        }.padding(.top, 6)
    }
    private func words(_ now: Date) -> String {
        switch service.state {
        case .working: return "Schaut sich um …"
        case .fresh: return "Alles frisch"
        case .silent, .idle: return service.pair.partner.newest.map { "Stand " + ChatWhereabouts.age($0, now: now) } ?? "Jetzt aktualisieren"
        }
    }
    private var around: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Wessen Umgebung", selection: $mine.animation(.smooth(duration: 0.3))) { Text("Bei \(name)").tag(false); Text("Bei dir").tag(true) }.pickerStyle(.segmented).accessibilityIdentifier("surroundings-who")
            let report = mine ? service.pair.mine : service.pair.partner
            NetworkCard(report: report.network, mine: mine, name: name, trouble: mine ? service.trouble[.network] : nil).id("n\(mine)").transition(.opacity)
            BluetoothCard(report: report.bluetooth, mine: mine, name: name, trouble: mine ? service.trouble[.bluetooth] : nil).id("b\(mine)").transition(.opacity)
        }
    }
}

private struct WayBack: ViewModifier {
    let overChat: Bool
    let close: () -> Void
    func body(content: Content) -> some View {
        if overChat { content.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: close) } } } else { content.chatReturn() }
    }
}

/// The small counterpart to the status bubble: the comparison without leaving the conversation.
struct ChatStatsButton: View {
    let before: () -> Void
    @Environment(AppState.self) private var app
    @State private var showing = false
    var body: some View {
        ZStack {
            if app.features?.surroundingsEnabled == true || SurroundingsService.preview {
                Button { before(); Haptics.impact(.soft); showing = true } label: {
                    Image(systemName: "chart.bar.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(width: 36, height: 36).contentShape(Circle().inset(by: -6))
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel("Vergleich und Bildschirmzeit").accessibilityIdentifier("chat-stats")
            }
        }
        .sheet(isPresented: $showing) {
            NavigationStack { SurroundingsPage(overChat: true) }.presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
        }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--chat-show=stats") { try? await Task.sleep(for: .seconds(1)); showing = true } }
        #endif
    }
}

/// How long both looked at their iPhone. Two bubbles for today, bars for the week.
struct ScreenCompareCard: View {
    @Environment(AppState.self) private var app
    @State private var service = SurroundingsService.shared
    private var theme: ChatTheme { ChatStore.shared.theme }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var theirs: SurroundingsReport.Screen? { service.pair.partner.screen }
    private var own: SurroundingsReport.Screen? { service.pair.mine.screen }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Label("Bildschirmzeit", systemImage: "hourglass").font(.headline); Spacer(); Text("Heute").font(.subheadline).foregroundStyle(.secondary) }
            VStack(spacing: 8) { bubble(theirs, false); bubble(own, true) }
            if let verdict { Text(verdict).font(.footnote.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
            if theirs?.weekTotal != nil || own?.weekTotal != nil { Divider(); week }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard().accessibilityIdentifier("screen-compare")
    }
    private func bubble(_ screen: SurroundingsReport.Screen?, _ mine: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if mine { Spacer(minLength: 40) } else { PartnerAvatar(name: name, size: 28) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 1) {
                if let today = screen?.today { Text(ScreenTimeReader.words(today)).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit().contentTransition(.numericText()) }
                else { Text(screen != nil ? "Heute noch nichts gemeldet" : mine ? "Du teilst sie nicht" : "Teilt sie nicht").font(.subheadline) }
                if let date = screen?.updatedAt?.rjDate, screen?.today != nil { Text("Stand " + ChatWhereabouts.age(date)).font(.caption2).opacity(0.7) }
            }
            .foregroundStyle(mine ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.primary)).padding(.horizontal, 16).padding(.vertical, 9)
            .background { if mine { BubbleShape(mine: true).fill(theme.gradient) } else { BubbleShape(mine: false).fill(Color.chatTheirs) } }
            if !mine { Spacer(minLength: 40) }
        }.accessibilityElement(children: .combine).accessibilityLabel((mine ? "Du" : name) + ": " + (screen?.today.map { ScreenTimeReader.words($0) + " heute" } ?? "nicht geteilt"))
    }
    private var verdict: String? {
        guard let a = theirs?.today, let b = own?.today else { return nil }
        let gap = abs(a - b)
        if gap < 300 { return "Unentschieden. Ihr seid beide gleich süchtig 🤝" }
        return "👑 Süchtiger heute: " + (a > b ? name : "du") + ", mit " + ScreenTimeReader.words(gap) + " Vorsprung"
    }
    private var week: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Text("Letzte 7 Tage").font(.subheadline.weight(.semibold)); Spacer(); legend(name, theirColor); legend("Du", theme.tint) }
            Chart {
                ForEach(SurroundingsReport.Screen.week(), id: \.key) { day in
                    ForEach([(name, theirs, false), ("Du", own, true)], id: \.2) { who, screen, _ in
                        if let seconds = screen?.seconds(day.key) {
                            BarMark(x: .value("Tag", day.date, unit: .day), y: .value("Stunden", Double(seconds) / 3600), width: .fixed(11)).position(by: .value("Wer", who), axis: .horizontal, span: .fixed(26)).foregroundStyle(by: .value("Wer", who)).cornerRadius(4)
                                .accessibilityLabel("\(who), \(day.date.formatted(.dateTime.weekday(.wide)))").accessibilityValue(ScreenTimeReader.words(seconds))
                        }
                    }
                }
            }
            .chartForegroundStyleScale([name: theirColor, "Du": theme.tint]).chartLegend(.hidden)
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) } }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in AxisGridLine(); AxisValueLabel { if let hours = value.as(Double.self) { Text(hours.formatted(.number.precision(.fractionLength(0...1))) + " Std.") } } } }
            .frame(height: 132)
            HStack(spacing: 12) { total(name, theirs, theirColor); total("Du", own, theme.tint) }
            if let a = theirs?.weekTotal, let b = own?.weekTotal, abs(a - b) >= 900 { Text((a > b ? name : "Du") + (a > b ? " trägt" : " trägst") + " die Wochenkrone 👑").font(.footnote.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
        }
    }
    private var theirColor: Color { Color(uiColor: .systemGray) }
    private func legend(_ words: String, _ color: Color) -> some View { HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2.5).fill(color).frame(width: 9, height: 9); Text(words).font(.caption).foregroundStyle(.secondary).lineLimit(1) } }
    private func total(_ who: String, _ screen: SurroundingsReport.Screen?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(who).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(screen?.weekTotal.map(ScreenTimeReader.words) ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            Text(screen?.average.map { "Ø " + ScreenTimeReader.words($0) + " am Tag" } ?? "nicht geteilt").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }.padding(.horizontal, 13).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).accessibilityElement(children: .combine)
    }
}

private struct NetworkCard: View {
    let report: SurroundingsReport.Network?
    let mine: Bool
    let name: String
    let trouble: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHead(title: report?.wifi ?? (report == nil ? "WLAN & Netzwerk" : report?.type == "cellular" ? "Mobiles Netz" : report?.type == "ethernet" ? "Netzwerk per Kabel" : "WLAN"), subtitle: report.map { "\($0.devices.count) \($0.devices.count == 1 ? "Gerät" : "Geräte") gefunden" } ?? empty(mine, name, .network), symbol: report?.type == "cellular" ? "antenna.radiowaves.left.and.right" : "wifi", tint: LovePalette.cyan, updated: report?.updatedAt?.rjDate)
            if let trouble { TroubleLine(words: trouble) }
            if let devices = report?.devices, !devices.isEmpty { ThingList(things: devices, tint: LovePalette.cyan) }
            else if report?.type == "cellular" { Text("Unterwegs ohne WLAN gibt es keine Geräte im Netzwerk.").font(.footnote).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
}
private struct BluetoothCard: View {
    let report: SurroundingsReport.Bluetooth?
    let mine: Bool
    let name: String
    let trouble: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHead(title: "Bluetooth in der Nähe", subtitle: report.map { value in "\(value.devices.count) mit Namen" + ((value.unnamed ?? 0) > 0 ? " · \(value.unnamed ?? 0) ohne" : "") } ?? empty(mine, name, .bluetooth), symbol: "dot.radiowaves.left.and.right", tint: LovePalette.blue, updated: report?.updatedAt?.rjDate)
            if let trouble { TroubleLine(words: trouble) }
            if let devices = report?.devices, !devices.isEmpty { ThingList(things: devices, tint: LovePalette.blue) }
            if report != nil, !mine { Text("Neu suchen kann \(name)s iPhone nur, wenn RJ Love dort offen ist. Sonst siehst du den letzten Stand.").font(.caption).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
}
@MainActor private func empty(_ mine: Bool, _ name: String, _ part: SurroundingsPart) -> String { mine ? SurroundingsService.shared.sharing.contains(part) ? "Noch nichts gemeldet" : "Du teilst das nicht" : "\(name) teilt das nicht" }
private struct CardHead: View {
    let title: String, subtitle: String, symbol: String, tint: Color
    let updated: Date?
    var body: some View {
        HStack(spacing: 13) {
            LoveIcon(symbol: symbol, tint: tint, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(2)
                TimelineView(.periodic(from: .now, by: 30)) { line in Text(subtitle + (updated.map { " · " + ChatWhereabouts.age($0, now: line.date) } ?? "")).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }
            Spacer(minLength: 0)
        }.accessibilityElement(children: .combine)
    }
}
private struct TroubleLine: View {
    let words: String
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } } label: { Label(words, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.leading) }.buttonStyle(.plain).accessibilityHint("Öffnet die iPhone-Einstellungen")
    }
}
private struct ThingList: View {
    let things: [NearbyThing]
    let tint: Color
    @State private var all = false
    var body: some View {
        VStack(spacing: 10) {
            ForEach(all ? things : Array(things.prefix(5))) { thing in
                HStack(spacing: 12) {
                    Image(systemName: ThingKind.symbol(thing.kind)).font(.body.weight(.medium)).foregroundStyle(tint).frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(thing.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        if let words = thing.connected == true ? "Verbunden" : thing.detail ?? thing.strength.map(near) { Text(words).font(.caption).foregroundStyle(thing.connected == true ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary)).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    if let strength = thing.strength { Image(systemName: "cellularbars", variableValue: min(1, max(0.1, Double(strength + 100) / 55))).foregroundStyle(tint).accessibilityLabel("Signal \(strength) dBm") }
                }.accessibilityElement(children: .combine)
            }
            if things.count > 5 { Button(all ? "Weniger zeigen" : "Alle \(things.count) zeigen") { withAnimation(.smooth(duration: 0.3)) { all.toggle() } }.font(.subheadline.weight(.semibold)).tint(tint).frame(maxWidth: .infinity) }
        }
    }
    private func near(_ strength: Int) -> String { strength > -55 ? "Direkt daneben" : strength > -72 ? "Im selben Raum" : strength > -88 ? "In der Nähe" : "Weiter weg" }
}

/// Everyone decides for themselves. Off means gone, for both.
struct SurroundingsSwitches: View {
    @Environment(AppState.self) private var app
    @State private var service = SurroundingsService.shared
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Das teilst du").font(.headline).padding(.leading, 6)
            VStack(spacing: 14) {
                ForEach(SurroundingsPart.allCases) { part in
                    Toggle(isOn: Binding(get: { service.sharing.contains(part) }, set: { on in Task { await service.set(part, on, app: app) } })) {
                        HStack(spacing: 12) {
                            LoveIcon(symbol: part.symbol, tint: part.tint, size: 30)
                            VStack(alignment: .leading, spacing: 1) { Text(part.title).font(.subheadline.weight(.medium)); Text(service.starting == part ? "Schaut sich um …" : part.detail).font(.caption).foregroundStyle(.secondary) }
                        }
                    }.disabled(service.starting != nil).accessibilityIdentifier("surroundings-" + part.rawValue)
                    if part == .screen, let words = service.trouble[.screen] { TroubleLine(words: words).frame(maxWidth: .infinity, alignment: .leading) }
                    if part != SurroundingsPart.allCases.last { Divider() }
                }
            }.loveCard()
            Text("Nur \(name) sieht das. Gespeichert wird immer nur der letzte Stand. Schaltest du etwas aus, verschwindet es sofort auch bei \(name).").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 6)
        }
    }
}

/// On the profile of the other one: the comparison in small.
struct CompareTeaser: View {
    @Environment(AppState.self) private var app
    @State private var service = SurroundingsService.shared
    private var theme: ChatTheme { ChatStore.shared.theme }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(spacing: 0) {
            if app.features?.surroundingsEnabled == true || SurroundingsService.preview {
                Button { app.open(.compare) } label: { card }.buttonStyle(.lovePress).accessibilityHint("Öffnet den Vergleich").accessibilityIdentifier("partner-compare")
            }
        }.task { await service.load(app: app) }
    }
    private var card: some View {
        let theirs = service.pair.partner, own = service.pair.mine, a = theirs.screen?.today, b = own.screen?.today, top = Double(max(a ?? 0, b ?? 0, 1))
        return VStack(alignment: .leading, spacing: 13) {
            HStack { Label("Vergleich", systemImage: "hourglass").font(.headline); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            if a != nil || b != nil { bar(name, false, a, top); bar("Du", true, b, top) }
            else { Text("Bildschirmzeit, Bluetooth und Netzwerk von euch beiden nebeneinander. Jeder entscheidet selbst, was er teilt.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
            if theirs.network != nil || theirs.bluetooth != nil {
                HStack(spacing: 14) {
                    if let network = theirs.network { Label(network.wifi ?? (network.type == "cellular" ? "Mobil" : "WLAN"), systemImage: "wifi").lineLimit(1); if !network.devices.isEmpty { Label("\(network.devices.count)", systemImage: "network").accessibilityLabel("\(network.devices.count) Geräte im Netzwerk") } }
                    if let bluetooth = theirs.bluetooth { Label("\(bluetooth.devices.count)", systemImage: "dot.radiowaves.left.and.right").accessibilityLabel("\(bluetooth.devices.count) Bluetooth-Geräte") }
                }.font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard().contentShape(Rectangle())
    }
    private func bar(_ who: String, _ mine: Bool, _ seconds: Int?, _ top: Double) -> some View {
        HStack(spacing: 10) {
            PartnerAvatar(name: mine ? app.me?.displayName ?? "Du" : who, size: 26, mine: mine)
            GeometryReader { area in Capsule().fill(.quaternary.opacity(0.5)).overlay(alignment: .leading) { Capsule().fill(mine ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color(uiColor: .systemGray))).frame(width: seconds == nil ? 0 : max(10, area.size.width * Double(seconds ?? 0) / top)) } }.frame(height: 10)
            Text(seconds.map(ScreenTimeReader.words) ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit().frame(minWidth: 104, alignment: .trailing)
        }.accessibilityElement(children: .combine).accessibilityLabel("Bildschirmzeit heute, \(who): " + (seconds.map(ScreenTimeReader.words) ?? "nicht geteilt"))
    }
}

/// Once after the update, before iOS asks anything: does this person want to share at all, and what?
struct SurroundingsInvite: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var service = SurroundingsService.shared
    @State private var chosen = Set<SurroundingsPart>()
    @State private var working = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(spacing: -14) { PartnerAvatar(name: name, size: 70).zIndex(1); PartnerAvatar(name: app.me?.displayName ?? "Du", size: 70, mine: true) }.padding(.top, 30)
                VStack(spacing: 7) {
                    Text("Wollt ihr euch vergleichen?").font(.loveDisplay(27, weight: .bold)).multilineTextAlignment(.center)
                    Text("Ganz freiwillig. Tippe an, was \(name) von dir sehen darf. Erst danach fragt dein iPhone nach der Erlaubnis.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                VStack(spacing: 10) { ForEach(SurroundingsPart.allCases) { choice($0) } }
                if chosen.contains(.screen) {
                    Label(!ScreenTimeReader.unlocked ? "Bei der Bildschirmzeit muss Apple RJ Love erst freischalten. Die App merkt sich deinen Wunsch und fragt dich dann von selbst noch einmal." : "Bei der Bildschirmzeit fragt iOS nach dem Zugriff auf deine ganze App-Nutzung und nach deinem Code. Anders geht es bei Apple nicht. RJ Love liest daraus nur die Summe pro Tag.", systemImage: "info.circle.fill").font(.footnote).foregroundStyle(.secondary).transition(.opacity)
                }
                Text("Du kannst alles jederzeit im Profil unter „Vergleich“ ein- und ausschalten.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.padding(.horizontal, 22).padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize).background(LoveBackground())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { share() } label: { HStack { if working { ProgressView() }; Text(working ? "Schaut sich um …" : chosen.isEmpty ? "Etwas auswählen" : "Auswahl teilen") }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 7) }.buttonStyle(.glassProminent).tint(LovePalette.pink).disabled(chosen.isEmpty || working).accessibilityIdentifier("invite-share")
                Button("Nicht teilen") { finish() }.font(.subheadline.weight(.medium)).padding(.vertical, 8).disabled(working).accessibilityIdentifier("invite-skip")
            }.padding(.horizontal, 22).padding(.top, 8)
        }
        .onAppear { chosen = service.sharing.union(ScreenTimeReader.unlocked && SurroundingsService.wished ? [.screen] : []) }
        .interactiveDismissDisabled(working).onDisappear { SurroundingsService.asked = true }.accessibilityIdentifier("surroundings-invite")
    }
    private func choice(_ part: SurroundingsPart) -> some View {
        let on = chosen.contains(part)
        return Button { Haptics.impact(.soft); withAnimation(.spring(duration: 0.3)) { if on { chosen.remove(part) } else { chosen.insert(part) } } } label: {
            HStack(spacing: 13) {
                LoveIcon(symbol: part.symbol, tint: part.tint, size: 42)
                VStack(alignment: .leading, spacing: 2) { Text(part.title).font(.headline); Text(part.detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary)).contentTransition(.symbolEffect(.replace))
            }.loveCard().overlay { if on { RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous).strokeBorder(LovePalette.pink, lineWidth: 2) } }.contentShape(Rectangle())
        }.buttonStyle(.lovePress).disabled(working).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("invite-" + part.rawValue)
    }
    private func share() {
        working = true
        Task {
            // One after the other, so iOS never shows two questions at once.
            for part in SurroundingsPart.allCases where chosen.contains(part) { await service.set(part, true, app: app) }
            Haptics.success(); finish()
        }
    }
    private func finish() { SurroundingsService.asked = true; dismiss() }
}
