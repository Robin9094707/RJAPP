import CoreLocation
import MapKit
import SwiftUI

/// Street or town of the other person, looked up only when they really moved.
@MainActor @Observable final class ChatWhereabouts {
    static let shared = ChatWhereabouts()
    /// The name you gave the place comes before its street.
    var place: String? { named ?? street }
    var address: String? { named ?? road }
    private(set) var named: String?
    private var street: String?
    private var road: String?
    @ObservationIgnored private var known: CLLocation?
    @ObservationIgnored private var asking = false
    func update(_ presence: PresencePayload?) async {
        guard presence?.locationSharing == true, let latitude = presence?.latitude, let longitude = presence?.longitude else { named = nil; street = nil; road = nil; known = nil; return }
        if named != presence?.place?.name { named = presence?.place?.name }
        let here = CLLocation(latitude: latitude, longitude: longitude)
        if let known, known.distance(from: here) < 60, street != nil { return }
        guard !asking else { return }
        asking = true; defer { asking = false }
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(here, preferredLocale: Locale(identifier: "de_DE")).first else { return }
        // A rough position would name a wrong street, and on the road the town says more.
        let exact = (presence?.horizontalAccuracy ?? 999) < 90 && (presence?.speed ?? 0) < 8
        let part = mark.subLocality.flatMap { $0.contains("ezirk") || $0 == mark.locality ? nil : $0 }, town = [mark.locality, part].compactMap { $0 }
        street = exact ? [mark.thoroughfare, mark.locality].compactMap { $0 }.joined(separator: ", ") : town.joined(separator: "-")
        if street?.isEmpty != false { street = mark.locality ?? mark.administrativeArea ?? mark.country }
        road = [[mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " "), [mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: ", ")
        known = here
    }
    static func age(_ date: Date, now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<10: return "gerade eben"
        case ..<60: return "vor \(seconds / 10 * 10) Sekunden"
        case ..<120: return "vor 1 Minute"
        case ..<3600: return "vor \(seconds / 60) Minuten"
        case ..<7200: return "vor 1 Stunde"
        case ..<86400: return "vor \(seconds / 3600) Stunden"
        case ..<172800: return "gestern"
        default: return "vor \(seconds / 86400) Tagen"
        }
    }
}

struct ChatHeader: View {
    let theme: ChatTheme
    let typing: String?
    let online: Bool
    let open: () -> Void
    @Environment(AppState.self) private var app
    static let overlapKey = "rjlove.header-overlap"
    /// The look until 13.0.0: the name lies in front of the picture.
    @AppStorage(ChatHeader.overlapKey) private var nameInFront = false
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        Button(action: open) {
            VStack(spacing: 5) {
                PartnerAvatar(name: name, size: nameInFront ? 54 : 48, napSigns: false).modifier(GrowSource(place: .profile, radius: 27)).overlay { if let nap = NapCenter.shared.theirs { NapSigns(size: nameInFront ? 54 : 48, nap: nap) } }.zIndex(nameInFront ? 0 : 1)
                    .overlay(alignment: .bottomTrailing) { if online { OfflineBadge.of(presence).offset(x: 3, y: 2) } }
                    .overlay(alignment: .topTrailing) { ChatStatusBubble(words: presence?.napping?.bubble ?? presence?.ownWords) }
                VStack(spacing: 0) {
                    HStack(spacing: 4) { Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.tail).accessibilityIdentifier("rj-messenger-title"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) }
                    PartnerSeenLine(typing: typing).font(.caption.weight(.medium))
                }.dynamicTypeSize(...DynamicTypeSize.accessibility1).padding(.horizontal, 16).padding(.vertical, nameInFront ? 6 : 5).frame(maxWidth: 270).fixedSize(horizontal: true, vertical: true).glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.top, nameInFront ? -11 : 0)
                if online, let ride = presence?.ride { ChatRideLine(ride: ride).transition(.blurReplace) }
                if online { TimelineView(.periodic(from: .now, by: 10)) { ChatStatusStrip(presence: presence, now: $0.date, onWatch: app.partnerOnWatch) } }
                else { Label("Keine Verbindung", systemImage: OfflineText.symbol).font(.caption2.weight(.semibold)).foregroundStyle(.red).padding(.vertical, 2).transition(.opacity) }
            }
            .contentShape(Rectangle())
            .background(alignment: .top) { SkyHalo(size: 48, crowded: presence?.ownWords != nil || presence?.napping != nil).offset(y: nameInFront ? -21 : -24) }
        }.buttonStyle(.plain)
        .task(id: "\(presence?.latitude ?? 0),\(presence?.longitude ?? 0),\(presence?.place?.name ?? "")") { await ChatWhereabouts.shared.update(presence) }
        .animation(.easeOut(duration: 0.25), value: online).animation(.smooth(duration: 0.4), value: presence?.ride == nil)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Öffnet das Profil mit allem, was ihr teilt").accessibilityIdentifier("chat-header")
    }
}

/// The status of the other person, coming out of the picture like something said. It pops up softly each time the chat opens.
struct ChatStatusBubble: View {
    let words: String?
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var shown = false
    private static let room: CGFloat = 104
    var body: some View {
        // Lies beside the picture and takes no space of its own.
        Color.clear.frame(width: 1, height: 1).overlay(alignment: .bottomLeading) {
            if let words, shown {
                Text(words).font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.9).foregroundStyle(.primary)
                    .padding(.horizontal, 11).padding(.vertical, 7).modifier(Hugging(room: Self.room))
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .background(alignment: .bottomLeading) { ZStack { Circle().frame(width: 9, height: 9).offset(x: 0, y: 2); Circle().frame(width: 4.5, height: 4.5).offset(x: -6, y: 7) }.foregroundStyle(.thickMaterial) }
                    .frame(width: Self.room, alignment: .leading).offset(x: 7, y: 41)  // beside the picture, clear of the Dynamic Island
                    .transition(calm ? .opacity : .scale(scale: 0.2, anchor: .bottomLeading).combined(with: .opacity)).id(words)
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.32), value: shown).animation(.spring(duration: 0.5, bounce: 0.32), value: words)
        .task(id: phase) { if phase == .active { try? await Task.sleep(for: .milliseconds(550)); if !Task.isCancelled { shown = true } } else if phase == .background { shown = false } }
        .onDisappear { shown = false }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityLabel(words.map { "Status: " + $0 } ?? "")
    }
}

/// As wide as its words, and no wider than there is room. A plain frame would always take all of it.
private struct Hugging: ViewModifier {
    let room: CGFloat
    func body(content: Content) -> some View { Fit(room: room) { content } }
    private struct Fit: Layout {
        let room: CGFloat
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { subviews.first?.sizeThatFits(.init(width: room, height: nil)) ?? .zero }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size)) }
    }
}

/// The other iPhone in small, calm symbols. The words for them are in the profile.
struct ChatStatusStrip: View {
    let presence: PresencePayload?
    let now: Date
    /// The watch is in use, or the only thing that still answers: then its own values count.
    var onWatch = false
    private var level: Int { presence?.batteryLevel ?? 0 }
    private var charging: Bool { presence?.batteryState == "charging" || presence?.batteryState == "full" }
    var body: some View {
        // Side by side when both fit completely, otherwise below each other. Nothing is ever cut off.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 11) { symbols; place }
            VStack(spacing: 3) { symbols; place }
            symbols
        }.font(.caption2.weight(.semibold)).foregroundStyle(.secondary).dynamicTypeSize(...DynamicTypeSize.accessibility1).frame(maxWidth: 350)
    }
    @ViewBuilder private var symbols: some View { if onWatch, let watch = presence?.watch { wrist(watch) } else { phone } }
    private func wrist(_ watch: PresencePayload.Watch) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "applewatch").foregroundStyle(LovePalette.cyan).accessibilityLabel("Apple Watch")
            if let level = watch.battery ?? watch.check?.battery {
                HStack(spacing: 4) { ChatBattery(level: level, charging: watch.check?.charging == true, saving: false); Text("\(level) %").monospacedDigit() }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Akku der Uhr \(level) Prozent")
            }
            if let words = watch.networkWords { HStack(spacing: 3) { Image(systemName: watch.networkSymbol); Text(words) }.accessibilityElement(children: .combine) }
        }.fixedSize().accessibilityIdentifier("watch-strip")
    }
    private var phone: some View {
        HStack(spacing: 11) {
            if presence?.batteryLevel != nil {
                HStack(spacing: 4) { ChatBattery(level: level, charging: charging, saving: presence?.lowPowerMode == true); Text("\(level) %").monospacedDigit() }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Akku \(level) Prozent" + (charging ? ", lädt" : "") + (presence?.lowPowerMode == true ? ", Stromsparmodus" : ""))
            }
            if let network = presence?.networkType { HStack(spacing: 3) { ReceptionIcon(type: network, reception: Reception(presence)).foregroundStyle(Reception(presence) == .minimal ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)); if network == "cellular", let detail = presence?.networkDetail { Text(detail) } }.accessibilityElement(children: .ignore).accessibilityLabel("Verbindung " + ConnectionLabel.text(presence)) }
            WatchApartSymbol(watch: presence?.watch)
            if let audio = presence?.audio, audio.kind != "speaker" { Image(systemName: audio.symbol).foregroundStyle(LovePalette.violet).accessibilityLabel("Hört über " + audio.title) }
            if presence?.music != nil { Image(systemName: "music.note").foregroundStyle(LovePalette.pink).accessibilityLabel("Hört Musik") }
            if presence?.permissions?.notifications == false { Image(systemName: "bell.slash.fill").foregroundStyle(.orange).accessibilityLabel("Mitteilungen sind stumm") }
            if let warmth = Warmth(presence) { Image(systemName: warmth.symbol).foregroundStyle(warmth == .nominal ? AnyShapeStyle(.secondary) : AnyShapeStyle(warmth.tint)).accessibilityLabel("Temperatur " + warmth.title) }
            if let version = presence?.iosVersion { Text("iOS " + version).monospacedDigit() }
        }.fixedSize()
    }
    @ViewBuilder private var place: some View {
        if presence?.locationSharing == true, let place = ChatWhereabouts.shared.place, let date = presence?.locationTimestamp?.rjDate {
            HStack(spacing: 3) { Image(systemName: "location.fill").font(.system(size: 9)); Text(place); Text("· " + ChatWhereabouts.age(date, now: now)).monospacedDigit() }.lineLimit(1).fixedSize()
        }
    }
}
struct ChatBattery: View {
    let level: Int
    let charging: Bool
    let saving: Bool
    var body: some View {
        let color: Color = charging ? .green : saving ? .yellow : level <= 20 ? .red : .secondary
        HStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.6), lineWidth: 1).frame(width: 21, height: 11)
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.6).fill(color).frame(width: max(2, 17 * CGFloat(level) / 100), height: 7).padding(.leading, 2) }
                .overlay { if charging { Image(systemName: "bolt.fill").font(.system(size: 8, weight: .black)).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 1) } }
            Capsule().fill(.secondary.opacity(0.6)).frame(width: 1.6, height: 4)
        }
    }
}

/// "Was hörst du gerade?" as a proper card: the device, how loud, and the song if it is shared.
struct AudioDeviceCard: View {
    let audio: AudioPresence
    var music: MusicPresence? = nil
    let name: String
    var updated: Date? = nil
    @Environment(\.accessibilityReduceMotion) private var calm
    private var colors: [Color] { audio.genuine ? [Color(chatRGB: 0x4C5BD8), Color(chatRGB: 0x8A4FD6), Color(chatRGB: 0xD65A9A)] : audio.worn ? [Color(chatRGB: 0x1D7A8C), Color(chatRGB: 0x3D5FD0), Color(chatRGB: 0x7A4FD0)] : [Color(chatRGB: 0x4A4F63), Color(chatRGB: 0x343849)] }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ZStack {
                    if audio.playing == true, !calm { SpreadingRings() }
                    Circle().fill(.white.opacity(0.16)); Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                    Image(systemName: audio.symbol).font(.system(size: 34, weight: .medium)).symbolRenderingMode(.hierarchical).foregroundStyle(.white)
                }.frame(width: 76, height: 76)
                VStack(alignment: .leading, spacing: 3) {
                    Text(audio.worn ? "\(name) hört über" : audio.kind == "speaker" ? "\(name) trägt gerade keine Kopfhörer" : "Ton läuft über").font(.caption.weight(.semibold)).opacity(0.8)
                    Text(audio.title).font(.system(.title2, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    if let own = audio.name, own != audio.title { Text(own).font(.footnote).opacity(0.8).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            if let volume = audio.volume {
                HStack(spacing: 11) {
                    Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", variableValue: volume).font(.footnote)
                    GeometryReader { area in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.2)); Capsule().fill(.white).frame(width: max(8, area.size.width * volume))
                            if audio.bluetooth, audio.limitOn != false, let limit = audio.limit { Capsule().fill(Color(chatRGB: 0xFFD36B)).frame(width: 3, height: 17).offset(x: area.size.width * limit) }
                        }
                    }.frame(height: 8)
                    Text("\(Int((volume * 100).rounded())) %").font(.footnote.weight(.semibold).monospacedDigit()).contentTransition(.numericText()).frame(width: 46, alignment: .trailing)
                }.animation(.spring(duration: 0.5), value: volume)
            }
            if let music { HStack(spacing: 10) { Image(systemName: "music.note").frame(width: 34, height: 34).background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 9)); VStack(alignment: .leading, spacing: 1) { Text(music.title).font(.subheadline.weight(.semibold)).lineLimit(1); Text([music.artist, music.source].compactMap { $0 }.joined(separator: " · ")).font(.caption).opacity(0.8).lineLimit(1) } } }
            else if audio.playing == true { Label("Es läuft gerade etwas", systemImage: "waveform").font(.footnote.weight(.semibold)).symbolEffect(.variableColor.iterative, options: calm ? .nonRepeating : .repeating) }
            HStack {
                if audio.bluetooth { Text(audio.limitOn == false ? "Funk ohne Begrenzung" : "Funk höchstens \(Int(((audio.limit ?? 0.4) * 100).rounded())) %") }
                Spacer(minLength: 8)
                if let updated { TimelineView(.periodic(from: .now, by: 10)) { Text("Stand " + ChatWhereabouts.age(updated, now: $0.date)) } }
            }.font(.caption2.weight(.medium)).opacity(0.75)
        }
        .foregroundStyle(.white).padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background { ZStack { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing); RadialGradient(colors: [.white.opacity(0.24), .clear], center: .topLeading, startRadius: 0, endRadius: 260) }.clipShape(RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous)) }
        .accessibilityElement(children: .combine).accessibilityIdentifier("audio-device-card")
    }
}
