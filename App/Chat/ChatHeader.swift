import CoreLocation
import MapKit
import SwiftUI

/// Street or town of the other person, looked up only when they really moved.
@MainActor @Observable final class ChatWhereabouts {
    static let shared = ChatWhereabouts()
    private(set) var place: String?
    private(set) var address: String?
    @ObservationIgnored private var known: CLLocation?
    @ObservationIgnored private var asking = false
    func update(_ presence: PresencePayload?) async {
        guard presence?.locationSharing == true, let latitude = presence?.latitude, let longitude = presence?.longitude else { place = nil; address = nil; known = nil; return }
        let here = CLLocation(latitude: latitude, longitude: longitude)
        if let known, known.distance(from: here) < 60, place != nil { return }
        guard !asking else { return }
        asking = true; defer { asking = false }
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(here, preferredLocale: Locale(identifier: "de_DE")).first else { return }
        // A rough position would name a wrong street, and on the road the town says more.
        let exact = (presence?.horizontalAccuracy ?? 999) < 90 && (presence?.speed ?? 0) < 8
        let part = mark.subLocality.flatMap { $0.contains("ezirk") || $0 == mark.locality ? nil : $0 }, town = [mark.locality, part].compactMap { $0 }
        place = exact ? [mark.thoroughfare, mark.locality].compactMap { $0 }.joined(separator: ", ") : town.joined(separator: "-")
        if place?.isEmpty != false { place = mark.locality ?? mark.administrativeArea ?? mark.country }
        address = [[mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " "), [mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: ", ")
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
    /// Inside another screen that already has a title bar.
    var compact = false
    let open: () -> Void
    @Environment(AppState.self) private var app
    private var presence: PresencePayload? { app.partner?.presence }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { line in
            Button(action: open) {
                VStack(spacing: 5) {
                    if compact { HStack(spacing: 9) { avatar(line.date, 34); VStack(alignment: .leading, spacing: 1) { title; place(line.date) } } }
                    else { avatar(line.date, 54); VStack(spacing: 1) { title; place(line.date) }.padding(.horizontal, 15).padding(.vertical, 6).glassEffect(.regular.interactive(), in: Capsule()).padding(.top, -11) }
                    if hasStatus(line.date) { ChatStatusStrip(presence: presence, activity: app.partner.flatMap { app.activity[$0.id] }, typing: typing, now: line.date) }
                    if !online { Label("Keine Verbindung", systemImage: "wifi.slash").font(.caption2.weight(.semibold)).foregroundStyle(.orange).padding(.horizontal, 11).padding(.vertical, 5).background(.thinMaterial, in: Capsule()).transition(.scale(scale: 0.8).combined(with: .opacity)) }
                }
            }.buttonStyle(.plain)
        }
        .task(id: "\(presence?.latitude ?? 0),\(presence?.longitude ?? 0)") { await ChatWhereabouts.shared.update(presence) }
        .animation(.easeOut(duration: 0.25), value: online)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityHint("Öffnet Profil, Karte und gemeinsame Medien").accessibilityIdentifier("chat-header")
    }
    private func hasStatus(_ now: Date) -> Bool { typing != nil || presence?.batteryLevel != nil || presence?.networkType != nil || app.partner.flatMap { app.activity[$0.id]?.foregroundAt } != nil }
    private func avatar(_ now: Date, _ size: CGFloat) -> some View {
        let active = app.partner.flatMap { app.activity[$0.id] }?.recentlyActive(at: now) == true
        return PartnerAvatar(name: name, size: size)
            .overlay(alignment: .bottomTrailing) { if active || typing != nil { Circle().fill(.green).frame(width: size * 0.25, height: size * 0.25).overlay { Circle().strokeBorder(Color.chatPage, lineWidth: 2) }.offset(x: compact ? 1 : -1, y: compact ? 1 : -7).transition(.scale) } }
    }
    private var title: some View { HStack(spacing: 4) { Text(name).font(.subheadline.weight(.semibold)).accessibilityIdentifier("rj-messenger-title"); Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary) } }
    @ViewBuilder private func place(_ now: Date) -> some View {
        if presence?.locationSharing == true, let place = ChatWhereabouts.shared.place, let date = presence?.locationTimestamp?.rjDate {
            HStack(spacing: 3) { Image(systemName: "location.fill").font(.system(size: 8)); Text(place).lineLimit(1); Text("· " + ChatWhereabouts.age(date, now: now)).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText()) }.font(.caption2.weight(.medium)).frame(maxWidth: 270, alignment: compact ? .leading : .center)
        } else { Text(presence?.locationSharing == true ? "Standort wird gesucht …" : "Standort nicht geteilt").font(.caption2).foregroundStyle(.secondary) }
    }
}

/// Everything about the other iPhone in one quiet line.
struct ChatStatusStrip: View {
    let presence: PresencePayload?
    let activity: PartnerActivity?
    let typing: String?
    let now: Date
    private var level: Int { presence?.batteryLevel ?? 0 }
    var body: some View {
        HStack(spacing: 9) {
            if let words = seen { Text(words).foregroundStyle(typing != nil || words == "online" ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).contentTransition(.opacity) }
            if presence?.batteryLevel != nil {
                HStack(spacing: 3) {
                    ChatBattery(level: level, charging: charging, saving: presence?.lowPowerMode == true)
                    Text("\(level) %").monospacedDigit()
                }.accessibilityElement(children: .ignore).accessibilityLabel("Akku \(level) Prozent" + (charging ? ", lädt" : "") + (presence?.lowPowerMode == true ? ", Stromsparmodus" : ""))
            }
            if let audio = presence?.audio, audio.kind != "speaker" { HStack(spacing: 3) { Image(systemName: audio.symbol); if let volume = audio.volume { Text("\(Int((volume * 100).rounded())) %").monospacedDigit() } }.foregroundStyle(LovePalette.violet).accessibilityElement(children: .ignore).accessibilityLabel("Hört über " + audio.title) }
            if presence?.music != nil { Image(systemName: "music.note").foregroundStyle(LovePalette.pink).symbolEffect(.pulse).accessibilityLabel("Hört Musik") }
            if presence?.focused == true { Image(systemName: "moon.fill").foregroundStyle(LovePalette.violet).accessibilityLabel("Fokus ist an") }
            if presence?.isQuiet == true || presence?.permissions?.notifications == false { Image(systemName: "bell.slash.fill").foregroundStyle(.orange).accessibilityLabel("Mitteilungen sind stumm") }
            if let network = presence?.networkType { HStack(spacing: 3) { Image(systemName: ConnectionLabel.symbol(network)); if network == "cellular", let detail = presence?.networkDetail { Text(detail) } }.accessibilityElement(children: .ignore).accessibilityLabel("Verbindung " + ConnectionLabel.text(network, presence?.networkDetail)) }
        }.font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 11).padding(.vertical, 5).background(.thinMaterial, in: Capsule())
    }
    private var charging: Bool { presence?.batteryState == "charging" || presence?.batteryState == "full" }
    private var seen: String? {
        if typing == "audio" { return "nimmt auf …" }
        if typing != nil { return "schreibt …" }
        if activity?.recentlyActive(at: now) == true { return "online" }
        let last = [activity?.foregroundAt, activity?.foregroundEndedAt].compactMap { $0?.rjDate }.max()
        return last.map { "zuletzt " + ChatWhereabouts.age($0, now: now) }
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
                    if audio.playing == true, !calm { TimelineView(.animation(minimumInterval: 1 / 30)) { line in let t = line.date.timeIntervalSinceReferenceDate; ZStack { ForEach(0..<3, id: \.self) { ring in let q = (t / 2.4 + Double(ring) / 3).truncatingRemainder(dividingBy: 1); Circle().strokeBorder(.white.opacity(0.4 * (1 - q)), lineWidth: 1.5).scaleEffect(1 + 0.45 * q) } } } }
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
