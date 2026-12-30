import MapKit
import SwiftUI

/// The other person, built like a contact in Messages: picture, name, status, quick buttons, then everything the two share.
struct PartnerPage: View {
    @Environment(AppState.self) private var app
    @State private var chat = ChatStore.shared
    @State private var hearts = 0
    @State private var recent: [ChatViewerItem] = []
    @State private var viewing: ChatViewerItem?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var presence: PresencePayload? { app.partner?.presence }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 5) {
                    PartnerAvatar(name: name, size: 104).padding(.bottom, 5)
                    Text(name).font(.loveDisplay(30, weight: .bold)).multilineTextAlignment(.center)
                    PartnerSeenLine(typing: chat.typing).font(.subheadline.weight(.medium))
                    if let status = presence?.visibleStatus { Text(status).font(.body).multilineTextAlignment(.center).padding(.top, 3) }
                }
                quick
                PushNotice(); PartnerNotice()
                place
                phone
                shared
                PlaceGrid("Furzstudio & Momente", [.studio, .recordFart, .moments, .captureMoment, .instant, .momentMap])
                PlaceGrid("Unterhalten", [.walkie, .groupChat, .aiChat, .loveNotes, .question, .companion])
                PlaceGrid("Tagebuch & Tage", [.diary, .journal, .feed, .ritual, .aiSummary])
                PlaceGrid("Planung", [.planner, .countdowns, .notes, .together, .experience, .wake])
                PlaceGrid("Kino & Zuhause", [.cinema, .playlist, .airplay, .homeKit, .documents])
                PlaceGrid("Alltag", [.health, .poop, .home])
                LoveGroup("Dieser Chat") {
                    row("Hintergrund & Farben", "paintpalette.fill", LovePalette.pink, .setting(.look)); LoveRowDivider()
                    row("Ereignisse im Chat", "rectangle.stack.fill", LovePalette.violet, .setting(.events)); LoveRowDivider()
                    row("Speicher auf diesem iPhone", "internaldrive.fill", .gray, .setting(.chatStorage))
                }
            }.padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Suchen", systemImage: "magnifyingglass") { app.showingSearch = true } } }
        .refreshable { _ = await app.syncNow(showErrors: false) }
        .task { chat.watch(app); await loadShared() }.onDisappear { chat.unwatch() }
        .task(id: "\(presence?.latitude ?? 0),\(presence?.longitude ?? 0)") { await ChatWhereabouts.shared.update(presence) }
        .fullScreenCover(item: $viewing) { item in ChatViewer(items: recent, selection: item.id) }
        .accessibilityIdentifier("partner-page")
    }
    private var quick: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            button("Funk", "antenna.radiowaves.left.and.right") { app.open(.walkie) }
            button("Karte", "map.fill") { app.open(.map) }
            button("Furz", "wind") { app.open(.recordFart) }
            button("Herz", "heart.fill") { hearts += 1; Task { await app.sendThought() } }.overlay { LoveHeartBurst(trigger: hearts) }
        }
    }
    private func button(_ title: String, _ symbol: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 6) { Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(LovePalette.pink).frame(height: 24); Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary) }
                .frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).accessibilityIdentifier("partner-quick-" + title)
    }
    @ViewBuilder private var place: some View {
        VStack(spacing: 0) {
            if presence?.locationSharing == true, let latitude = presence?.latitude, let longitude = presence?.longitude {
                let point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                Button { app.open(.map) } label: {
                    Map(initialPosition: .region(MKCoordinateRegion(center: point, latitudinalMeters: 900, longitudinalMeters: 900)), interactionModes: []) { Annotation("", coordinate: point) { PartnerAvatar(name: name, size: 34).shadow(radius: 4, y: 2) } }
                        .id("\(Int(latitude * 2000)),\(Int(longitude * 2000))").frame(height: 150).allowsHitTesting(false)
                }.buttonStyle(.plain).accessibilityLabel("Karte öffnen")
            }
            VStack(spacing: 10) {
                Button { app.open(.map) } label: { line(ChatWhereabouts.shared.address ?? (presence?.locationSharing == true ? "Standort" : "Standort nicht geteilt"), "location.fill", LovePalette.pink, presence?.locationTimestamp?.rjDate.map { "Stand " + ChatWhereabouts.age($0) }) }
                LoveRowDivider()
                row("Unsere Wege", "point.bottomleft.forward.to.point.topright.scurvepath.fill", LovePalette.cyan, .action(.timeline)); LoveRowDivider()
                row("Genau finden", "location.viewfinder", LovePalette.blue, .action(.nearby))
            }.buttonStyle(.plain).padding(LoveMetrics.cardPadding)
        }.loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous)).clipShape(RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
    }
    @ViewBuilder private var phone: some View {
        LoveGroup("Gerade eben") {
            if let presence { PartnerPhoneFacts(presence: presence); Divider() }
            row("Genaue Angaben und Vergleich", "iphone.gen3", LovePalette.cyan, .facts)
        }
        if let audio = presence?.audio, audio.kind != "speaker" || presence?.music != nil { AudioDeviceCard(audio: audio, music: presence?.music, name: name, updated: presence?.updatedAt?.rjDate) }
    }
    private var shared: some View {
        LoveGroup("Geteilt") {
            if !recent.isEmpty {
                ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(recent) { item in Button { viewing = item } label: { ChatThumb(item: item.attachment, message: item.message).frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel("Bild öffnen") } } }.scrollIndicators(.hidden)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 220 : 140), spacing: 10)], spacing: 10) {
                ForEach(ChatDetailsView.Tab.allCases) { tab in
                    Button { app.open(.shared(tab)) } label: { HStack(spacing: 9) { Image(systemName: tab.symbol).foregroundStyle(LovePalette.pink).frame(width: 22); Text(tab.rawValue).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 0) }.padding(.horizontal, 12).padding(.vertical, 11).background(LoveSurface.inset, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle()) }.buttonStyle(.lovePress)
                }
            }
        }
    }
    private func line(_ title: String, _ symbol: String, _ tint: Color, _ detail: String? = nil) -> some View {
        HStack(spacing: 13) {
            LoveIcon(symbol: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 1) { Text(title).foregroundStyle(.primary).multilineTextAlignment(.leading); if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) } }
            Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }.frame(minHeight: 36).contentShape(Rectangle())
    }
    private func row(_ title: String, _ symbol: String, _ tint: Color, _ place: AppPlace) -> some View { Button { app.open(place) } label: { line(title, symbol, tint) }.buttonStyle(.plain) }
    private func loadShared() async {
        guard app.features?.messengerEnabled == true, let page = try? await app.api.chat("/shared", ["kind": "media", "offset": "0"], as: ChatFindings.self) else {
            #if DEBUG
            if recent.isEmpty { recent = chat.messages.reversed().flatMap { message in message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
            #endif
            return
        }
        recent = Array(page.messages.flatMap { message in message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } }.prefix(12))
    }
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
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 16) {
                ForEach(actions) { action in
                    Button { app.open(action) } label: {
                        VStack(spacing: 7) { LoveIcon(symbol: action.symbol, tint: action.tint, size: 50); Text(short(action)).font(.caption.weight(.medium)).foregroundStyle(.primary).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85) }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.lovePress).accessibilityIdentifier("place-" + action.rawValue).accessibilityLabel(action.full)
                }
            }.padding(.vertical, 4)
        }
    }
    private func short(_ action: HomeQuickAction) -> String { switch action {
    case .studio: "Furzstudio"; case .recordFart: "Furz aufnehmen"; case .captureMoment: "Moment aufnehmen"; case .instant: "Fotowunsch & BeReal"; case .aiChat: "KI-Chat"; case .companion: "KI & Tagebuch"; case .feed: "Alle Ereignisse"
    case .ritual: "Abendritual"; case .aiSummary: "KI-Rückblick"; case .notes: "Notizen & Kalender"; case .together: "Wünsche & Gefühle"; case .experience: "Spiele & Gutscheine"; case .home: "Übersicht"; case .airplay: "AirPlay gestalten"; case .health: "Health & Schlaf"; case .question: "Frage des Tages"
    default: action.title } }
}

/// What the other iPhone says right now, in words.
struct PartnerPhoneFacts: View {
    let presence: PresencePayload
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 13) {
            fact(presence.batteryLevel.map { "\($0) %" + (presence.batteryState == "charging" ? " · lädt" : "") } ?? "–", "Akku", presence.batteryState == "charging" ? "battery.100percent.bolt" : "battery.75percent", (presence.batteryLevel ?? 100) <= 20 ? .red : .green)
            fact(ConnectionLabel.text(presence.networkType, presence.networkDetail), "Netz", ConnectionLabel.symbol(presence.networkType), LovePalette.blue)
            fact(presence.audio?.title ?? "–", "Ton", presence.audio?.symbol ?? "speaker.wave.2.fill", LovePalette.violet)
            fact(presence.music?.title ?? "Keine Musik", "Musik", "music.note", LovePalette.pink)
            fact(presence.focused.map { $0 ? "An" : "Aus" } ?? "Nicht geteilt", "Fokus", "moon.fill", LovePalette.violet)
            fact(presence.isQuiet || presence.permissions?.notifications == false ? "Stumm" : "An", "Mitteilungen", presence.isQuiet ? "bell.slash.fill" : "bell.fill", .orange)
        }
    }
    private func fact(_ value: String, _ title: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 10) { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint).frame(width: 28); VStack(alignment: .leading, spacing: 0) { Text(title).font(.caption).foregroundStyle(.secondary); Text(value).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8) } }.accessibilityElement(children: .combine)
    }
}

/// "online", "schreibt …", "zuletzt heute um 14:32": the same words under the name everywhere.
struct PartnerSeenLine: View {
    let typing: String?
    @Environment(AppState.self) private var app
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { line in
            let words = Self.words(typing: typing, activity: app.partner.flatMap { app.activity[$0.id] }, now: line.date), live = typing != nil || words == "online"
            ZStack {
                HStack(spacing: 5) {
                    if live { Circle().fill(.green).frame(width: 7, height: 7) }
                    Text(words).foregroundStyle(live ? AnyShapeStyle(Color.green) : AnyShapeStyle(.secondary))
                }.lineLimit(1).fixedSize().id(words).transition(.blurReplace)
            }.animation(.smooth(duration: 0.35), value: words)
        }.accessibilityElement(children: .combine).accessibilityIdentifier("partner-seen")
    }
    static func words(typing: String?, activity: PartnerActivity?, now: Date) -> String {
        if typing == "audio" { return "nimmt auf …" }; if typing != nil { return "schreibt …" }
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
