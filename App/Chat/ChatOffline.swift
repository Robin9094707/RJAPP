import SwiftUI

enum OfflineText {
    static let symbol = "wifi.slash"
    static func since(_ date: Date?, now: Date = .now) -> String {
        guard let date else { return "" }
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)), calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return " seit " + time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) { return " seit gestern, " + time }
        return " seit " + date.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits)) + ", " + time
    }
    static func words(_ value: PresencePayload.Offline, now: Date = .now) -> String { (value.empty ? "wohl Akku leer" : value.sure == true ? "offline" : "wohl offline") + since(value.since?.rjDate, now: now) }
}
extension AppState {
    /// The other one uses the watch right now, or can only be reached there.
    var partnerOnWatch: Bool {
        guard let partner, let watch = partner.presence?.watch else { return false }
        return partner.presence?.watchOnly == true || watch.online == true && activity[partner.id]?.recentlyActive(at: .now) != true
    }
}
/// The mark on the picture: red without any connection, blue with a watch while only the watch answers.
struct OfflineBadge: View {
    var size: CGFloat = 20
    var watch = false
    @ViewBuilder static func of(_ presence: PresencePayload?, size: CGFloat = 20) -> some View { if presence?.offline != nil { OfflineBadge(size: size, watch: presence?.watchOnly == true) } }
    var body: some View {
        Image(systemName: watch ? "applewatch" : OfflineText.symbol).contentTransition(.symbolEffect(.replace)).font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(.white).frame(width: size, height: size)
            .background((watch ? LovePalette.cyan : Color.red).gradient, in: Circle()).overlay { Circle().strokeBorder(Color.chatPage, lineWidth: size * 0.09) }
            .transition(.scale(scale: 0.3).combined(with: .opacity)).accessibilityHidden(true)
    }
}

/// Under the name: messages wait right now, either for this iPhone or for the other one.
struct ChatOfflineLine: View {
    let online: Bool
    @Environment(AppState.self) private var app
    @State private var showing = false
    private var away: PresencePayload.Offline? { app.partner?.presence?.offline }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var watch: Bool { online && app.partner?.presence?.watchOnly == true }
    private var tint: Color { watch ? LovePalette.cyan : .red }
    @State private var connection = ConnectionState.shared
    /// This iPhone or the server, not the other one.
    private var own: Bool { connection.trouble != nil || connection.back }
    var body: some View {
        VStack(spacing: 0) {
            ConnectionBar()
            if !own, !online || away != nil {
                Button { Haptics.impact(.soft); showing = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: watch ? "applewatch" : OfflineText.symbol).font(.system(size: 11, weight: .bold))
                        Text(!online ? "Du bist offline · Nachrichten warten hier" : watch ? "iPhone still · Nachrichten kommen auf der Uhr an" : "Nachrichten warten auf \(name)").font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    }.foregroundStyle(tint).padding(.horizontal, 12).padding(.vertical, 6).contentShape(Capsule())
                }
                .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).glassEffect(.regular.tint(tint.opacity(0.12)).interactive(), in: Capsule())
                .transition(.scale(scale: 0.7).combined(with: .opacity)).accessibilityHint("Zeigt, was das bedeutet").accessibilityIdentifier("chat-offline").padding(.horizontal, 20)
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: away).animation(.spring(duration: 0.45, bounce: 0.2), value: online).animation(.smooth(duration: 0.35), value: watch)
        .onChange(of: away) { _, _ in ChatStore.shared.partnerReachabilityChanged() }
        .sheet(isPresented: $showing) { if online { OfflineSheet(own: false) } else { ConnectionSheet() } }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--chat-show=offline") { try? await Task.sleep(for: .seconds(1)); showing = true } }
        #endif
    }
}

struct OfflineSheet: View {
    let own: Bool
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var away: PresencePayload.Offline? { app.partner?.presence?.offline }
    private var watch: PresencePayload.Watch? { app.partner?.presence?.watchOnly == true ? app.partner?.presence?.watch : nil }
    private var title: String {
        if own { return "Du bist offline" }
        if watch != nil { return "\(name) ist nur über die Uhr erreichbar" }
        if away?.empty == true { return "\(name)s Akku ist wohl leer 🪫" }
        return away == nil ? "\(name) ist wieder erreichbar" : away?.sure == true ? "\(name) ist offline" : "\(name) ist wohl offline"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PartnerAvatar(name: own ? app.me?.displayName ?? "Du" : name, size: 84, mine: own).overlay(alignment: .bottomTrailing) { if own || away != nil { OfflineBadge(size: 30, watch: !own && watch != nil).offset(x: 4, y: 4) } }.padding(.top, 8)
                    VStack(spacing: 4) {
                        Text(title).font(.title2.bold()).multilineTextAlignment(.center)
                        if !own, let since = away?.since?.rjDate { Text((watch == nil ? "Letztes Lebenszeichen:" : "Letztes Lebenszeichen des iPhones:") + OfflineText.since(since).replacingOccurrences(of: " seit", with: "")).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        if !own, let watch { line("applewatch", LovePalette.cyan, "Die Uhr ist da", "Nachrichten kommen auf der Apple Watch an" + (watch.networkWords.map { ", gerade per " + $0 } ?? "") + ". Auf dem iPhone erscheinen sie, sobald es wieder da ist.") }
                        else { line("tray.and.arrow.up.fill", LovePalette.blue, "Schreib ruhig weiter", own ? "Deine Nachrichten reihen sich auf diesem iPhone ein und gehen von selbst raus, sobald du Internet hast." : "Deine Nachrichten reihen sich ein und kommen in der richtigen Reihenfolge an, sobald wieder Internet da ist.") }
                        if !own {
                            line(away?.empty == true ? "battery.0percent" : "waveform.path.ecg", .red, "Woran RJ Love das merkt", (away?.empty == true ? "Zuletzt waren nur noch \(app.partner?.presence?.batteryLevel ?? 0) % Akku da. Seitdem ist Funkstille. " : "") + (away?.sure == true ? "Eine Nachricht ging raus, aber das iPhone hat den Empfang nicht bestätigt. Das passiert ohne Internet oder wenn es aus ist." : "Das iPhone hat eine Nachricht noch nicht bestätigt oder antwortet nicht auf leise Nachfragen. Nach etwa drei Minuten ohne Bestätigung gilt es als sicher."))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
                }.padding(.horizontal, 18).padding(.bottom, 24)
            }.scrollIndicators(.hidden).background(LoveBackground()).navigationTitle("").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.presentationDetents([.fraction(0.62), .large]).presentationDragIndicator(.visible)
    }
    private func line(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 13) { LoveIcon(symbol: symbol, tint: tint, size: 30); VStack(alignment: .leading, spacing: 2) { Text(title).font(.subheadline.weight(.semibold)); Text(detail).font(.footnote).foregroundStyle(.secondary) } }
    }
}

/// The server asks quietly whether this iPhone has a connection. The address is secret and needs no sign-in, so it also works while locked.
enum Heartbeat {
    static func answer(_ link: String?) async {
        guard let link, let url = URL(string: link), ["https", "http"].contains(url.scheme ?? "") else { return }
        var request = URLRequest(url: url, timeoutInterval: 15); request.httpMethod = "POST"; request.httpBody = await PowerNote.body()
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try? await URLSession.shared.data(for: request)
    }
}
