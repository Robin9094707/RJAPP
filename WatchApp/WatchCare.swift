import SwiftUI

/// The quickest thing first: one tap, and the watch says when the other one leaves.
struct WatchCareCard: View {
    @Environment(WatchModel.self) private var model
    @State private var working = false
    private var leaving: CareState.PlaceAlert? { model.care?.alerts.first { !$0.arriving && $0.personID == model.partner?.id && $0.ownerID == model.account?.userID } }
    var body: some View {
        VStack(spacing: 6) {
            if let trip = model.theirsOnTheWay ?? model.mineOnTheWay { NavigationLink(value: WatchPlace.care) { WatchCompanionCard(trip: trip) } }
            if model.presence?.locationSharing == true, model.presence?.latitude != nil {
                Button { toggle() } label: {
                    HStack(spacing: 8) {
                        if working { ProgressView().frame(width: 20, height: 20) } else { Image(systemName: leaving == nil ? "figure.walk.departure" : "bell.badge.fill").foregroundStyle(LovePalette.coral) }
                        Text(leaving == nil ? "Sagen, wenn \(model.name) losgeht" : "Du bekommst Bescheid. Tippen zum Entfernen").font(.footnote.weight(.semibold)).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                }.disabled(working).accessibilityIdentifier("watch-leave")
            }
            NavigationLink(value: WatchPlace.care) { WatchTile(title: "Mitteilungen", detail: detail, symbol: "bell.badge.fill", tint: LovePalette.pink) }.accessibilityIdentifier("watch-care")
        }.buttonBorderShape(.roundedRectangle(radius: 20)).buttonStyle(.glass)
    }
    private var detail: String { let count = model.care?.alerts.count ?? 0; return count == 0 ? "Orte, Akku, Offline" : count == 1 ? "1 steht aus" : "\(count) stehen aus" }
    private func toggle() { working = true; Task { if let leaving { await model.look("remove", ["id": leaving.id]) } else { await model.look("alert", ["kind": "leave", "for": "me", "name": ""]) }; working = false } }
}
struct WatchCompanionCard: View {
    let trip: CareState.Companion
    @Environment(WatchModel.self) private var model
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { line in
            VStack(alignment: .leading, spacing: 5) {
                HStack { Label(trip.userID == model.account?.userID ? "Du bist unterwegs" : "\(model.name) kommt", systemImage: trip.symbol).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65); Spacer(minLength: 2); Text("\(trip.minutes(line.date)) Min.").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(LovePalette.pink) }
                ProgressView(value: trip.progress).tint(LovePalette.pink)
                if let words = trip.words { Text(words).font(.caption2).foregroundStyle(.secondary).lineLimit(2) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}
struct WatchCare: View {
    @Environment(WatchModel.self) private var model
    @State private var working = false
    @State private var asking = false
    @State private var transport = "car"
    private var mine: CareState.Rules { model.account.flatMap { model.care?.rules[$0.userID] } ?? .init() }
    var body: some View {
        List {
            if let trip = model.theirsOnTheWay { Section { WatchCompanionCard(trip: trip) } }
            if let trip = model.mineOnTheWay { Section { WatchCompanionCard(trip: trip); Button("Wegbegleitung beenden", role: .destructive) { send("companion", ["action": "end"]) } } }
            else {
                Section {
                    Picker("Wie?", selection: $transport) { Text("Auto").tag("car"); Text("Bus & Bahn").tag("transit"); Text("Zu Fuß").tag("walk"); Text("Rad").tag("bike") }
                    Button("Auf dem Weg zu \(model.name)", systemImage: "figure.walk.motion") { send("companion", ["action": "start", "to_partner": true, "transport": transport]) }.accessibilityIdentifier("watch-companion")
                } header: { Text("Wegbegleitung") } footer: { Text("\(model.name) sieht, wann du ankommst.") }
            }
            Section {
                ForEach(model.care?.alerts ?? []) { alert in
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) { Text(alert.words(me: model.account?.userID, partner: model.name)).font(.footnote.weight(.semibold)); Text(alert.receiver(me: model.account?.userID, partner: model.name)).font(.caption2).foregroundStyle(.secondary) }
                        Spacer(minLength: 0)
                        Button { send("remove", ["id": alert.id]) } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Entfernen")
                    }
                }
                Button("Wenn \(model.name) losgeht", systemImage: "figure.walk.departure") { send("alert", ["kind": "leave", "for": "me", "name": ""]) }
                if let places = model.care?.places, !places.isEmpty { NavigationLink { arrivals(places) } label: { Label("Wenn \(model.name) ankommt", systemImage: "mappin.and.ellipse") } }
            } header: { Text("Einmalig") } footer: { Text("Kommt genau einmal und verschwindet dann.") }
            Section("Du bekommst Bescheid") {
                Toggle("Akku fast leer", isOn: rule("battery", mine.battery)); Toggle("Länger offline", isOn: Binding { mine.offline } set: { if $0 { asking = true } else { send("rules", ["person": "me", "offline": false]) } }); Toggle("Fahrten", isOn: rule("drives", mine.drives))
            }
        }
        .tint(LovePalette.pink).disabled(working).navigationTitle("Mitteilungen")
        .confirmationDialog("Bei längerem Offline-Sein Bescheid geben?", isPresented: $asking) { Button("Einschalten") { send("rules", ["person": "me", "offline": true]) }; Button("Abbrechen", role: .cancel) {} } message: { Text("Nur wenn weder iPhone noch Uhr Netz haben.") }
    }
    private func arrivals(_ places: [CareState.Place]) -> some View {
        List(places) { place in Button(place.name, systemImage: "mappin.circle.fill") { send("alert", ["kind": "arrive", "for": "me", "name": place.name, "latitude": place.latitude, "longitude": place.longitude, "radius": 150]); model.path = [.partner, .care] } }.navigationTitle("Ankunft")
    }
    private func rule(_ key: String, _ on: Bool) -> Binding<Bool> { Binding { on } set: { send("rules", ["person": "me", key: $0]) } }
    private func send(_ what: String, _ body: [String: Any]) { working = true; Task { await model.look(what, body); working = false } }
}
