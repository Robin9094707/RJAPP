import MapKit
import SwiftUI

/// The other person, built like a contact in Messages: picture, name, status, quick buttons, then everything the two share.
/// Every part reads only what it shows. A new battery level therefore redraws one card and not the whole page.
struct PartnerPage: View {
    @Environment(AppState.self) private var app
    /// What lies below the screen is built while the page is still opening, one piece after the other, so the opening itself stays smooth.
    @State private var built = 0
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                PartnerHead()
                PartnerQuick()
                AttentionBanners(); PushNotice(); PartnerNotice()
                PartnerShortcuts()
                OldDataCard()
                PartnerSleep()
                PartnerPlace()
                if built > 0 { PartnerCare(); PartnerPhone() }
                if built > 1 { CompareTeaser(); PartnerShared(); ServerStorageCard() }
                if built > 2 { PartnerPlaces() }
            }.padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Suchen", systemImage: "magnifyingglass") { app.showingSearch = true } } }
        .refreshable { _ = await app.syncNow(showErrors: false) }
        .task { while built < 3 { try? await Task.sleep(for: .milliseconds(built == 0 ? 420 : 70)); guard !Task.isCancelled else { return }; built += 1 } }
        .task { ChatStore.shared.watch(app) }.onDisappear { ChatStore.shared.unwatch() }
        .accessibilityIdentifier("partner-page")
    }
}
private struct PartnerHead: View {
    @Environment(AppState.self) private var app
    @State private var suggesting = false
    @State private var naming = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(spacing: 5) {
            Button { suggesting = true } label: { PartnerAvatar(name: name, size: 116).background { SkyHalo(size: 116) }.overlay(alignment: .bottomTrailing) { OfflineBadge.of(app.partner?.presence, size: 32).offset(x: -1, y: -1) } }.buttonStyle(.lovePress).padding(.bottom, 5).accessibilityHint("Profilbild vorschlagen").accessibilityIdentifier("partner-avatar")
            if app.features?.nicknameEnabled == true || NicknameEditor.preview {
                Button { naming = true } label: { HStack(spacing: 7) { Text(name).font(.loveDisplay(30, weight: .bold)).multilineTextAlignment(.center); Image(systemName: "pencil").font(.subheadline.weight(.bold)).foregroundStyle(.tertiary) }.padding(.leading, 21).contentShape(Rectangle()) }
                    .buttonStyle(.lovePress).accessibilityLabel(name + ", Spitznamen ändern").accessibilityIdentifier("partner-nickname")
                if let real = app.partner?.realName { Text(real).font(.footnote).foregroundStyle(.secondary) }
            } else { Text(name).font(.loveDisplay(30, weight: .bold)).multilineTextAlignment(.center) }
            PartnerSeenLine(typing: ChatStore.shared.typing).font(.subheadline.weight(.medium))
            WatchApartLine(watch: app.partner?.presence?.watch)
            if let status = app.partner?.presence?.visibleStatus { Text(status).font(.body).multilineTextAlignment(.center).padding(.top, 3) }
        }.sheet(isPresented: $suggesting) { AvatarSheet(suggesting: true) }.modifier(NicknameEditor(shown: $naming))
    }
}
private struct PartnerPlaces: View {
    @Environment(AppState.self) private var app
    @State private var suggesting = false
    @State private var naming = false
    var body: some View {
        PlaceGrid("Furzstudio & Momente", [.studio, .recordFart, .moments, .captureMoment, .instant, .momentMap])
        PlaceGrid("Unterhalten", [.walkie, .groupChat, .aiChat, .loveNotes, .question, .companion])
        PlaceGrid("Tagebuch & Tage", [.diary, .journal, .feed, .ritual, .aiSummary])
        PlaceGrid("Planung", [.planner, .countdowns, .notes, .together, .experience, .wake])
        PlaceGrid("Kino & Zuhause", [.cinema, .playlist, .airplay, .homeKit, .documents])
        PlaceGrid("Alltag", [.health, .poop, .live])
        LoveGroup("Dieser Chat") {
            PartnerRow("Anrufe", "phone.fill", .green, .calls); LoveRowDivider()
            PartnerRow("Herzen & Monate", "heart.fill", LovePalette.pink, .hearts); LoveRowDivider()
            if app.features?.nicknameEnabled == true || NicknameEditor.preview { Button { naming = true } label: { PartnerLine(title: "Spitzname", symbol: "face.smiling.inverse", tint: LovePalette.coral, detail: app.partner?.realName == nil ? nil : app.partner?.displayName) }.buttonStyle(.plain); LoveRowDivider() }
            if app.features?.scheduledEnabled == true { Button { app.open(.plans) } label: { PartnerLine(title: "Geplante Nachrichten", symbol: "calendar.badge.clock", tint: LovePalette.blue, detail: ChatStore.shared.planCount == 0 ? nil : "\(ChatStore.shared.planCount) geplant") }.buttonStyle(.plain).accessibilityIdentifier("partner-plans"); LoveRowDivider() }
            if app.features?.surprisesEnabled == true { let waiting = ChatStore.shared.surprises.filter { $0.seenAt == nil }.count; Button { app.open(.surprises) } label: { PartnerLine(title: "Überraschungen", symbol: "gift.fill", tint: LovePalette.pink, detail: waiting == 0 ? nil : waiting == 1 ? "1 wartet" : "\(waiting) warten") }.buttonStyle(.plain).accessibilityIdentifier("partner-surprises"); LoveRowDivider() }
            if DuetCenter.shared.met { Button { app.openChat(); DuetCenter.shared.open() } label: { PartnerLine(title: "Zwei Hälften", symbol: "heart.fill", tint: LovePalette.pink) }.buttonStyle(.plain).accessibilityIdentifier("partner-duet"); LoveRowDivider() }
            PartnerRow("Hintergrund & Farben", "paintpalette.fill", LovePalette.pink, .setting(.look)); LoveRowDivider()
            Button { suggesting = true } label: { PartnerLine(title: "Profilbild vorschlagen", symbol: "person.crop.circle.badge.plus", tint: LovePalette.blue) }.buttonStyle(.plain).accessibilityIdentifier("partner-suggest-avatar"); LoveRowDivider()
            PartnerRow("Ereignisse im Chat", "rectangle.stack.fill", LovePalette.violet, .setting(.events)); LoveRowDivider()
            PartnerRow("Speicher auf diesem iPhone", "internaldrive.fill", .gray, .setting(.chatStorage))
        }.sheet(isPresented: $suggesting) { AvatarSheet(suggesting: true) }.modifier(NicknameEditor(shown: $naming))
    }
}
private struct PartnerQuick: View {
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hearts = 0
    // One container: four pieces of glass are then drawn in a single pass.
    var body: some View { GlassEffectContainer(spacing: 6) { quick } }
    private var quick: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            button("Anruf", "phone.fill") { CallCenter.shared.call() }
            button("Funk", "antenna.radiowaves.left.and.right") { app.open(.walkie) }
            button("Karte", "location.fill") { app.open(.map) }
            button("Furz", "wind") { app.open(.recordFart) }
            button("Herz", "heart.fill") { hearts += 1; Task { await app.sendThought() } }.overlay { LoveHeartBurst(trigger: hearts) }
        }
    }
    private func button(_ title: String, _ symbol: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 21, weight: .semibold)).foregroundStyle(LovePalette.pink).frame(width: 54, height: 54).glassEffect(.regular.interactive(), in: Circle())
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("partner-quick-" + title)
    }
}
private struct PartnerPlace: View {
    @Environment(AppState.self) private var app
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        VStack(spacing: 0) {
            if presence?.locationSharing == true, let latitude = presence?.latitude, let longitude = presence?.longitude {
                Button { app.open(.map) } label: {
                    StillMap(latitude: latitude, longitude: longitude) { PartnerAvatar(name: name, size: 34).shadow(radius: 4, y: 2) }.frame(height: 190).allowsHitTesting(false).modifier(GrowSource(place: .map, radius: LoveMetrics.cardRadius))
                        .overlay(alignment: .bottomTrailing) { Label("Wo ist \(name)?", systemImage: "arrow.up.left.and.arrow.down.right").font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8).glassEffect(.regular, in: Capsule()).padding(12) }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Karte öffnen")
            }
            VStack(spacing: 10) {
                Button { app.open(.map) } label: { PartnerLine(title: ChatWhereabouts.shared.address ?? (presence?.locationSharing == true ? "Standort" : "Standort nicht geteilt"), symbol: "location.fill", tint: LovePalette.pink, detail: presence?.locationTimestamp?.rjDate.map { "Stand " + ChatWhereabouts.age($0) }) }
                if !DataPart.location.old(presence) { StandLine(part: .location).frame(maxWidth: .infinity, alignment: .trailing) }
                LoveRowDivider()
                PartnerRow("Unsere Wege", "point.bottomleft.forward.to.point.topright.scurvepath.fill", LovePalette.cyan, .action(.timeline)); LoveRowDivider()
                PartnerRow("Genau finden", "location.viewfinder", LovePalette.blue, .action(.nearby))
                if presence?.watch != nil, presence?.locationSharing == true { LoveRowDivider(); PlaceSourcePicker() }
            }.buttonStyle(.plain).padding(LoveMetrics.cardPadding)
        }.loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous)).clipShape(RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
            .task(id: "\(presence?.latitude ?? 0),\(presence?.longitude ?? 0),\(presence?.place?.name ?? "")") { await ChatWhereabouts.shared.update(presence) }
    }
}
/// What the two want to know about each other: alerts, the way and the birthday.
private struct PartnerCare: View {
    @Environment(AppState.self) private var app
    @State private var care = CareCenter.shared
    @State private var starting = false
    @State private var birthday = false
    private var waiting: String { let count = care.state.alerts.count; return count == 0 ? "Akku, Offline, Fahrten und Orte" : count == 1 ? "1 einmalige Mitteilung steht aus" : "\(count) einmalige Mitteilungen stehen aus" }
    var body: some View {
        if care.enabled {
            LoveGroup("Füreinander da") {
                if let trip = care.theirsOnTheWay { CompanionCard(trip: trip); LoveRowDivider() }
                if let trip = care.mineOnTheWay { CompanionCard(trip: trip); LoveRowDivider() }
                Button { app.open(.care) } label: { PartnerLine(title: "Mitteilungen", symbol: "bell.badge.fill", tint: LovePalette.pink, detail: waiting) }.buttonStyle(.plain).accessibilityIdentifier("partner-care"); LoveRowDivider()
                if care.mineOnTheWay == nil { Button { starting = true } label: { PartnerLine(title: "Wegbegleitung", symbol: "figure.walk.motion", tint: LovePalette.cyan, detail: "Zeigen, wann du ankommst") }.buttonStyle(.plain).accessibilityIdentifier("partner-companion"); LoveRowDivider() }
                BirthdayRow(theirs: true) { birthday = true }
            }
            .sheet(isPresented: $starting) { CompanionSheet() }.sheet(isPresented: $birthday) { BirthdaySheet(theirs: true) }
            .task { await care.refresh() }
        }
    }
}
private struct PartnerPhone: View {
    @Environment(AppState.self) private var app
    @State private var watching = false
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var watchWords: String {
        guard let watch = presence?.watch else { return "Nicht verbunden" }
        let missing = watch.check?.rights.filter { $0.answer == "no" }.map(\.id) ?? []
        return (watch.online == true ? "Gerade online" : watch.apart == true ? watch.words : "Verbunden") + (watch.networkWords.map { " · " + $0 } ?? "") + (missing.isEmpty ? "" : " · nicht erlaubt: " + missing.joined(separator: ", "))
    }
    var body: some View {
        LoveGroup("Gerade eben") {
            if let presence { PartnerPhoneFacts(presence: presence); if !DataPart.battery.old(presence) { StandLine(part: .battery).frame(maxWidth: .infinity, alignment: .trailing) }; Divider() }
            PartnerRow("Genaue Angaben und Vergleich", "iphone.gen3", LovePalette.cyan, .facts)
            if app.features?.watchEnabled == true {
                LoveRowDivider()
                Button { watching = true } label: { PartnerLine(title: "Apple Watch", symbol: presence?.watch?.symbol ?? "applewatch", tint: LovePalette.pink, detail: watchWords) }.buttonStyle(.plain).accessibilityIdentifier("partner-watch")
            }
        }.sheet(isPresented: $watching) { WatchCheckSheet() }
        if let audio = presence?.audio, audio.kind != "speaker" || presence?.music != nil { AudioDeviceCard(audio: audio, music: presence?.music, name: name, updated: presence?.updatedAt?.rjDate) }
    }
}
private struct PartnerShared: View {
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var recent: [ChatViewerItem] = []
    @State private var viewing: ChatViewerItem?
    var body: some View {
        content.task { await loadShared() }.fullScreenCover(item: $viewing) { item in ChatViewer(items: recent, selection: item.id) }
    }
    private var content: some View {
        LoveGroup("Geteilt") {
            if !recent.isEmpty {
                ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(recent) { item in Button { viewing = item } label: { ChatThumb(item: item.attachment, message: item.message).frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel("Bild öffnen") } } }.scrollIndicators(.hidden)
            }
            EvenGrid(items: app.features?.tagsEnabled == true ? ChatDetailsView.Tab.allCases : ChatDetailsView.Tab.allCases.filter { $0 != .tags }, columns: typeSize.isAccessibilitySize ? 1 : 2) { tab in
                    Button { app.open(.shared(tab)) } label: { HStack(spacing: 9) { Image(systemName: tab.symbol).foregroundStyle(LovePalette.pink).frame(width: 22); Text(tab.rawValue).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0) }.padding(.horizontal, 12).padding(.vertical, 11).background(LoveSurface.inset, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle()) }.buttonStyle(.lovePress)
            }
        }
    }
    private func loadShared() async {
        guard app.features?.messengerEnabled == true, let page = try? await app.api.chat("/shared", ["kind": "media", "offset": "0"], as: ChatFindings.self) else {
            #if DEBUG
            if recent.isEmpty { recent = ChatStore.shared.messages.reversed().flatMap { message in message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
            #endif
            return
        }
        recent = Array(page.messages.flatMap { message in message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } }.prefix(12))
    }
}
private struct PartnerLine: View {
    let title: String, symbol: String, tint: Color
    var detail: String? = nil
    var body: some View {
        HStack(spacing: 13) {
            LoveIcon(symbol: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 1) { Text(title).foregroundStyle(.primary).multilineTextAlignment(.leading); if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) } }
            Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }.frame(minHeight: 36).contentShape(Rectangle())
    }
}
private struct PartnerRow: View {
    let title: String, symbol: String, tint: Color, place: AppPlace
    @Environment(AppState.self) private var app
    init(_ title: String, _ symbol: String, _ tint: Color, _ place: AppPlace) { self.title = title; self.symbol = symbol; self.tint = tint; self.place = place }
    var body: some View { Button { app.open(place) } label: { PartnerLine(title: title, symbol: symbol, tint: tint) }.buttonStyle(.plain) }
}

/// Areas as small coloured symbols, four beside each other: everything is there, and still short.
struct PlaceGrid: View {
    let title: String
    let actions: [HomeQuickAction]
    @Environment(AppState.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    init(_ title: String, _ actions: [HomeQuickAction]) { self.title = title; self.actions = actions }
    var body: some View {
        LoveGroup(title) {
            EvenGrid(items: actions, columns: typeSize.isAccessibilitySize ? 2 : 4, spacing: 6, rowSpacing: 16) { action in
                    Button { app.open(action) } label: {
                        VStack(spacing: 7) { LoveIcon(symbol: action.symbol, tint: action.tint, size: 50); Text(short(action)).font(.caption.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85) }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.lovePress).accessibilityIdentifier("place-" + action.rawValue).accessibilityLabel(action.full)
            }.padding(.vertical, 4)
        }
    }
    private func short(_ action: HomeQuickAction) -> String { switch action {
    case .studio: "Furzstudio"; case .recordFart: "Furz aufnehmen"; case .captureMoment: "Moment aufnehmen"; case .instant: "Fotowunsch & BeReal"; case .aiChat: "KI-Chat"; case .companion: "KI & Tagebuch"; case .feed: "Alle Ereignisse"
    case .ritual: "Abendritual"; case .aiSummary: "KI-Rückblick"; case .notes: "Notizen & Kalender"; case .together: "Wünsche & Gefühle"; case .experience: "Spiele & Gutscheine"; case .airplay: "AirPlay gestalten"; case .health: "Health & Schlaf"; case .question: "Frage des Tages"
    default: action.title } }
}

/// What the other iPhone says right now, in words.
struct PartnerPhoneFacts: View {
    let presence: PresencePayload
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        EvenGrid(items: Array(0..<8).map(Slot.init), columns: typeSize.isAccessibilitySize ? 1 : 2, spacing: 12, rowSpacing: 13, alignment: .leading) { slot in
            switch slot.id {
            case 0: fact(presence.batteryLevel.map { "\($0) %" + (presence.batteryState == "charging" ? " · lädt" : "") } ?? "–", "Akku", presence.batteryState == "charging" ? "battery.100percent.bolt" : "battery.75percent", (presence.batteryLevel ?? 100) <= 20 ? .red : .green)
            case 1: fact(ConnectionLabel.text(presence), "Netz", Reception(presence) == nil ? ConnectionLabel.symbol(presence.networkType) : presence.networkType == "cellular" ? "cellularbars" : "wifi", LovePalette.blue, fill: Reception(presence)?.fill)
            case 2: fact(presence.audio?.title ?? "–", "Ton", presence.audio?.symbol ?? "speaker.wave.2.fill", LovePalette.violet)
            case 3: fact(presence.music?.title ?? "Keine Musik", "Musik", "music.note", LovePalette.pink)
            case 4: fact(presence.focused.map { $0 ? "An" : "Aus" } ?? "Nicht geteilt", "Fokus", "moon.fill", LovePalette.violet)
            case 5: fact(presence.iosVersion.map { "iOS " + $0 } ?? "–", "System", "apple.logo", LovePalette.cyan)
            case 6: fact(Warmth(presence)?.title ?? "–", "Temperatur", Warmth(presence)?.symbol ?? "thermometer.medium", Warmth(presence)?.tint ?? .gray)
            default: fact(presence.rest != nil || presence.permissions?.notifications == false ? "Stumm" : "An", "Mitteilungen", presence.rest != nil ? "bell.slash.fill" : "bell.fill", .orange)
            }
        }
    }
    private struct Slot: Identifiable { let id: Int }
    private func fact(_ value: String, _ title: String, _ symbol: String, _ tint: Color, fill: Double? = nil) -> some View {
        HStack(spacing: 10) { Image(systemName: symbol, variableValue: fill).font(.body.weight(.semibold)).foregroundStyle(tint).frame(width: 28); VStack(alignment: .leading, spacing: 0) { Text(title).font(.caption).foregroundStyle(.secondary); Text(value).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8) } }.accessibilityElement(children: .combine)
    }
}

/// "online", "schreibt …", "zuletzt heute um 14:32": the same words under the name everywhere.
struct PartnerSeenLine: View {
    let typing: String?
    @Environment(AppState.self) private var app
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { line in
            let look = look(line.date)
            ZStack {
                HStack(spacing: 5) {
                    if look.live { Circle().fill(.green).frame(width: 7, height: 7) }
                    if let ride = look.ride { RideGlyph(ride: ride) }
                    if let symbol = look.symbol { Image(systemName: symbol).imageScale(.small).fontWeight(.bold) }
                    Text(look.words)
                }.foregroundStyle(look.tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary)).lineLimit(1).fixedSize().id(look.words).transition(.blurReplace)
            }.animation(.smooth(duration: 0.35), value: look.words)
        }.accessibilityElement(children: .combine).accessibilityIdentifier("partner-seen")
    }
    private struct Look { var words: String; var symbol: String?; var tint: Color?; var live = false; var ride: PresencePayload.Ride? }
    /// One thing at a time, the most telling first.
    private func look(_ now: Date) -> Look {
        let words = Self.words(typing: typing, activity: app.partner.flatMap { app.activity[$0.id] }, now: now), presence = app.partner?.presence
        if typing != nil || words == "online" { return Look(words: words, tint: .green, live: true) }
        if presence?.watch?.online == true { return Look(words: "online auf der Uhr", symbol: "applewatch", tint: .green) }
        if presence?.watchOnly == true { return Look(words: "nur über die Uhr erreichbar", symbol: "applewatch", tint: LovePalette.cyan) }
        if let offline = presence?.offline { return Look(words: OfflineText.words(offline, now: now), symbol: OfflineText.symbol, tint: .red) }
        if let nap = presence?.napping { return Look(words: nap.line, symbol: nap.kind == "rest" ? "cup.and.saucer.fill" : "moon.zzz.fill", tint: LovePalette.violet) }
        if let ride = presence?.onTheRoad { return Look(words: ride.words, tint: LovePalette.blue, ride: ride) }
        if let run = presence?.run { return Look(words: run.words, symbol: "figure.run", tint: LovePalette.coral) }
        return Look(words: words)
    }
    static func words(typing: String?, activity: PartnerActivity?, now: Date) -> String {
        switch typing {
        case nil: break
        case "audio": return "nimmt auf …"
        case "dictate": return "diktiert einen Text …"
        case "send_photo": return "sendet Foto …"
        case "send_video": return "sendet Video …"
        case "send_pdf": return "sendet PDF …"
        case "send_file": return "sendet Datei …"
        case "send_audio": return "sendet Sprachnachricht …"
        default: return "schreibt …"
        }
        if activity?.recentlyActive(at: now) == true { return "online" }
        guard let last = [activity?.foregroundAt, activity?.foregroundEndedAt].compactMap({ $0?.rjDate }).max() else { return "noch nicht online gesehen" }
        return "zuletzt " + when(last, now: now)
    }
    static func when(_ date: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60), time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)), calendar = Calendar.current
        if minutes < 1 { return "gerade eben" }; if minutes == 1 { return "vor 1 Minute" }; if minutes < 60 { return "vor \(minutes) Minuten" }
        if calendar.isDate(date, inSameDayAs: now) { return "heute um " + time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return "gestern um " + time }
        if minutes < 6 * 1440 { return date.formatted(.dateTime.weekday(.wide)) + " um " + time }
        return "am " + date.formatted(.dateTime.day().month(.wide))
    }
}
