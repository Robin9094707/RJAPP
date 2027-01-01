import SwiftUI

struct WatchHome: View {
    @Environment(WatchModel.self) private var model
    @State private var burst: Date?
    @State private var opened: ChatSurprise.Waiting?
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                hero
                if let next = model.waiting.first { gift(next) }
                if let trip = model.theirsOnTheWay { Button { model.path = [.partner, .care] } label: { WatchCompanionCard(trip: trip).padding(.vertical, 4) } }
                HStack(spacing: 8) { heart; recorder }
                chat
                if model.features?.callsEnabled == true { Button { WatchCall.shared.call() } label: { WatchTile(title: "Anrufen", detail: "Mit \(model.name) sprechen", symbol: "phone.fill", tint: .green) }.accessibilityIdentifier("call") }
                NavigationLink(value: WatchPlace.farts) { WatchTile(title: "Fürze", detail: fresh > 0 ? "\(fresh) noch nicht gehört" : "Anhören und bewerten", symbol: "wind", tint: LovePalette.violet) }
                NavigationLink(value: WatchPlace.status) { WatchTile(title: "Mein Status", detail: mine, symbol: "quote.bubble.fill", tint: LovePalette.cyan) }
                if model.features?.surprisesEnabled == true { NavigationLink(value: WatchPlace.surprise) { WatchTile(title: "Überraschung", detail: "Für \(model.name) vorbereiten", symbol: "gift.fill", tint: LovePalette.coral) } }
                if let day = model.glance.countdown() { special(day) }
                NavigationLink(value: WatchPlace.info) { WatchTile(title: "Verbindung", detail: model.online ? "Alles verbunden" : "Gerade keine Verbindung", symbol: model.online ? "checkmark.icloud.fill" : "icloud.slash.fill", tint: model.online ? LovePalette.blue : .orange) }
            }
            .buttonBorderShape(.roundedRectangle(radius: 22)).buttonStyle(.glass)
        }
        .overlay { if let burst { WatchHeartBurst(start: burst).id(burst).ignoresSafeArea() } }
        .containerBackground(for: .navigation) { LinearGradient(colors: [LovePalette.pink.opacity(0.42), LovePalette.violet.opacity(0.16), .black], startPoint: .top, endPoint: .bottom) }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $opened) { WatchSurpriseStage(effect: SurpriseEffect(rawValue: $0.effect) ?? .lanterns, text: $0.text, color: $0.color) }
    }
    private var fresh: Int { model.features?.fartStatusEnabled == true ? model.clips.filter { $0.ownerID != model.account?.userID && $0.tracked == true && $0.heardAt == nil }.count : 0 }
    private var mine: String { model.mine?.napping.map { $0.line.prefix(1).uppercased() + $0.line.dropFirst() } ?? model.mine?.rest.map { "Ruhe bis " + $0.until.formatted(date: .omitted, time: .shortened) } ?? model.mine?.ownWords ?? "Schreib, was du gerade machst" }

    private var hero: some View {
        Button { model.path.append(.partner) } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 10) {
                    WatchRing(level: model.glance.battery, charging: model.glance.charging, size: 62)
                        .overlay(alignment: .bottomTrailing) { if model.active { Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(.black, lineWidth: 2.5)).offset(x: -1, y: -1) } }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.name).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(line).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                if let words = model.presence?.napping?.bubble ?? model.presence?.ownWords ?? model.glance.words {
                    Text(words).font(.footnote).multilineTextAlignment(.leading).lineLimit(2).padding(.horizontal, 11).padding(.vertical, 6).background(.white.opacity(0.13), in: UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 14, bottomTrailingRadius: 14, topTrailingRadius: 14, style: .continuous)).privacySensitive()
                }
            }.padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Zeigt Ort, Akku und mehr")
    }
    private var line: String {
        var parts: [String] = []
        if model.presence?.offline != nil || (model.presence == nil && model.glance.offline) { parts.append("Offline") } else if model.active { parts.append("Gerade da") }
        if let battery = model.glance.battery { parts.append("\(battery) %" + (model.glance.charging ? " lädt" : "")) }
        if let watch = model.presence?.watch, watch.apart == true { parts.append(watch.alone ? "nur mit Uhr" : "ohne Uhr") }
        if let distance = model.glance.distance { parts.append(distance) }
        return parts.isEmpty ? "Noch keine Angaben" : parts.joined(separator: " · ")
    }
    private var heart: some View {
        Button { burst = .now; model.sendHeart() } label: {
            VStack(spacing: 2) {
                Image(systemName: "heart.fill").font(.system(size: 26)).foregroundStyle(.white).symbolEffect(.bounce, value: burst)
                Text("\(model.glance.today(model.glance.hearts))").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.9)).contentTransition(.numericText()).animation(.spring, value: model.glance.hearts)
            }.frame(maxWidth: .infinity, minHeight: 58).glassEffect(.regular.tint(LovePalette.pink.opacity(0.85)).interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }.buttonStyle(.plain).accessibilityLabel("Herz an \(model.name) senden").accessibilityValue("Heute \(model.glance.today(model.glance.hearts)), von \(model.name) \(model.glance.today(model.glance.theirHearts))").accessibilityIdentifier("heart")
    }
    private var recorder: some View {
        Button { model.path.append(.record) } label: {
            VStack(spacing: 2) {
                Image(systemName: "wind").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
                Text("Notfallfurz").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(maxWidth: .infinity, minHeight: 58).glassEffect(.regular.tint(LovePalette.violet.opacity(0.85)).interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }.buttonStyle(.plain).accessibilityHint("Nimmt sofort auf").accessibilityIdentifier("record")
    }
    private var chat: some View {
        Button { model.path.append(.chat) } label: {
            HStack(spacing: 9) {
                Image(systemName: "message.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 32, height: 32).background(model.theme.gradient, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) { Text("Chat").font(.body.weight(.semibold)); Spacer(minLength: 0); if let date = model.glance.lastDate { Text(date, format: Calendar.current.isDateInToday(date) ? .dateTime.hour().minute() : .dateTime.day().month(.twoDigits)).font(.caption2).foregroundStyle(.secondary) } }
                    Text(model.typing != nil ? WatchTyping.words(model.typing) + " …" : (model.glance.lastMine ? "Du: " : "") + (model.glance.lastMessage ?? "Schreib das Erste")).font(.caption).foregroundStyle(model.unread > 0 ? .primary : .secondary).lineLimit(2).multilineTextAlignment(.leading).privacySensitive()
                }
                if model.unread > 0 { Text("\(model.unread)").font(.caption2.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20).background(LovePalette.pink, in: Capsule()) }
            }.padding(.vertical, 2)
        }.accessibilityIdentifier("chat")
    }
    private func gift(_ item: ChatSurprise.Waiting) -> some View {
        Button { opened = item; model.seen(item) } label: { WatchTile(title: "Für dich!", detail: "Tippe für deine Überraschung", symbol: "gift.fill", tint: LovePalette.coral) }
            .tint(LovePalette.coral).buttonStyle(.glassProminent).accessibilityIdentifier("surprise-open")
    }
    private func special(_ day: (title: String, days: Int)) -> some View {
        WatchTile(title: day.days == 0 ? "Heute!" : day.days == 1 ? "Morgen" : "Noch \(day.days) Tage", detail: day.title, symbol: "calendar.badge.clock", tint: LovePalette.blush).padding(.horizontal, 11).padding(.vertical, 9)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).accessibilityElement(children: .combine)
    }
}

struct WatchInfo: View {
    @Environment(WatchModel.self) private var model
    @State private var check: PresencePayload.Watch.Check?
    var body: some View {
        List {
            Section {
                LabeledContent("Server", value: model.online ? "Verbunden" : "Getrennt")
                LabeledContent("Angemeldet", value: model.me?.displayName ?? "Ja")
                LabeledContent("iPhone", value: model.mine?.watch?.apart == true ? "Nicht dabei" : "In der Nähe")
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                if !WatchOutbox.shared.items.isEmpty { LabeledContent("Wird gesendet", value: "\(WatchOutbox.shared.items.count)") }
                if WatchHearts.waiting > 0 { LabeledContent("Herzen warten", value: "\(WatchHearts.waiting)") }
            } footer: { Text("Die Uhr nutzt die Anmeldung deines iPhones. Meldest du dich dort ab, ist auch die Uhr abgemeldet.") }
            if let check {
                Section {
                    ForEach(check.rights) { right in
                        HStack { Image(systemName: right.symbol).foregroundStyle(right.fine ? .green : .orange).frame(width: 24); VStack(alignment: .leading) { Text(right.id); Text(right.words).font(.caption2).foregroundStyle(.secondary) } }.accessibilityElement(children: .combine)
                    }
                } header: { Text("Erlaubt") } footer: { Text("Ihr seht das beide. Ändern: Mitteilungen in der Watch-App auf dem iPhone, alles andere hier in den Einstellungen unter Datenschutz.") }
            }
            Section {
                ForEach(WatchOutbox.shared.items.filter { $0.failure != nil }) { item in
                    Button { WatchOutbox.shared.retry(item.id) } label: { WatchTile(title: item.fart ? "Furz nicht gesendet" : "Nachricht nicht gesendet", detail: (item.failure ?? "") + " Tippe zum Wiederholen.", symbol: "exclamationmark.arrow.circlepath", tint: .orange) }
                        .swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { WatchOutbox.shared.discard(item.id) } }
                }
                Button("Neu verbinden", systemImage: "arrow.clockwise") { WatchLink.shared.ask(); model.stop(false); model.start() }
            }
        }.navigationTitle("Verbindung").task { check = await WatchReach.shared.check(); await WatchReach.shared.tell() }
    }
}
