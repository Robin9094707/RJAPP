import MapKit
import SwiftUI

struct WatchPartner: View {
    @Environment(WatchModel.self) private var model
    private struct Fact: Identifiable { let id: String; let value: String; let symbol: String; let tint: Color }
    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                WatchRing(level: model.glance.battery, charging: model.glance.charging, size: 86)
                Text(state).font(.footnote.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 8)
                if let words = model.presence?.ownWords { Text(words).font(.body).multilineTextAlignment(.center).padding(.horizontal, 10).privacySensitive() }
                if let watch = model.presence?.watch, watch.apart == true { Label(watch.words, systemImage: watch.symbol).font(.caption2.weight(.semibold)).foregroundStyle(watch.alone ? LovePalette.cyan : .secondary) }
                if model.features?.callsEnabled == true { Button { WatchCall.shared.call() } label: { Label("Anrufen", systemImage: "phone.fill").font(.body.weight(.semibold)).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(.green) }
                map
                if model.presence?.locationSharing == true, model.presence?.onTheRoad == nil, let words = whereabouts { Text(words).font(.footnote.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(.secondary).privacySensitive() }
                if model.features?.careEnabled == true { WatchCareCard() }
                source
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) { ForEach(facts) { cell($0) } }
                if let trace = model.sleep?.theirs.lastNap, model.presence?.napping == nil { WatchTrace(trace: trace) }
                if let night = model.sleep?.theirs.night { WatchNight(title: "Schlaf von \(model.name)", night: night) }
                hearts
                if let stamp = (model.presence?.updatedAt ?? model.presence?.reportedAt)?.rjDate { Text("Stand: \(stamp.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.tertiary) }
            }
        }
        .containerBackground(LovePalette.blue.opacity(0.35).gradient, for: .navigation)
        .navigationTitle(model.name).navigationBarTitleDisplayMode(.inline)
    }
    private var whereabouts: String? { let parts = [model.presence?.place?.name, model.presence?.building?.words].compactMap { $0 }; return parts.isEmpty ? nil : parts.joined(separator: " · ") }
    private var state: String {
        if model.presence?.watch?.online == true, !model.active { return "Gerade auf der Uhr online" }
        if model.presence?.watchOnly == true { return "Nur über die Uhr erreichbar" }
        if let offline = model.presence?.offline { return offline.empty ? "Akku leer" + since(offline.since) : "Offline" + since(offline.since) }
        if let nap = model.presence?.napping { return nap.line.prefix(1).uppercased() + nap.line.dropFirst() }
        if let rest = model.presence?.rest { return "Hat Ruhe bis " + rest.until.formatted(date: .omitted, time: .shortened) }
        if model.presence?.focused == true { return "Hat den Fokus an" }
        if let ride = model.presence?.onTheRoad { let words = ride.words; return words.prefix(1).uppercased() + words.dropFirst() + (ride.way.map { "\n" + $0 } ?? "") + (ride.facts.isEmpty || ride.distance == nil ? "" : "\n" + ride.facts) }
        if let run = model.presence?.run { return run.words.prefix(1).uppercased() + run.words.dropFirst() }
        return model.active ? "Gerade in RJ Love" : model.glance.distance.map { "Entfernung: " + $0 } ?? "Alles in Ordnung"
    }
    private func since(_ text: String?) -> String { text?.rjDate.map { " seit " + $0.formatted(date: Calendar.current.isDateInToday($0) ? .omitted : .abbreviated, time: .shortened) } ?? "" }
    @ViewBuilder private var map: some View {
        if model.presence?.locationSharing == true, let lat = model.presence?.latitude, let lon = model.presence?.longitude, abs(lat) <= 90, abs(lon) <= 180 {
            let place = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            Button { WatchMaps.open(lat, lon, model.name) } label: {
                Map(initialPosition: .region(MKCoordinateRegion(center: place, latitudinalMeters: 700, longitudinalMeters: 700)), interactionModes: []) { Annotation(model.name, coordinate: place) { WatchFace(size: 32).overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 3) } }
                    .id("\(Int(lat * 5000)),\(Int(lon * 5000))").frame(height: 116).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).allowsHitTesting(false)
                    .overlay(alignment: .topTrailing) { if let distance = model.glance.distance { Text(distance).font(.caption2.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 4).background(.ultraThinMaterial, in: Capsule()).padding(6) } }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Ort von \(model.name)").accessibilityHint("Öffnet Karten")
        }
    }
    @ViewBuilder private var source: some View {
        if let choice = model.presence?.watch?.choice, model.presence?.locationSharing == true {
            Picker("Standort von", selection: Binding { choice } set: { model.choosePlace($0) }) { Text("Automatisch").tag("auto"); Text("Uhr").tag("watch"); Text("iPhone").tag("phone") }
                .pickerStyle(.navigationLink).accessibilityIdentifier("place-source")
        }
    }
    private var facts: [Fact] {
        guard let value = model.presence else { return [] }
        var list: [Fact] = []
        if let battery = value.batteryLevel { list.append(Fact(id: value.batteryState == "charging" ? "Lädt" : value.lowPowerMode == true ? "Stromsparen" : "Akku", value: "\(battery) %", symbol: value.batteryState == "charging" ? "battery.100percent.bolt" : battery <= 20 ? "battery.25percent" : "battery.75percent", tint: WatchBattery.tint(battery, charging: value.batteryState == "charging"))) }
        if let net = value.wifiName ?? value.networkDetail ?? value.networkType.map({ $0 == "offline" ? "Kein Netz" : $0 == "wifi" ? "WLAN" : $0 == "cellular" ? "Mobilfunk" : $0 }) { list.append(Fact(id: "Netz", value: net, symbol: value.wifiName != nil ? "wifi" : "antenna.radiowaves.left.and.right", tint: LovePalette.blue)) }
        if let watch = value.watch, watch.apart != true || watch.online == true || watch.only == true { list.append(Fact(id: "Apple Watch", value: watch.networkWords ?? (watch.apart != true ? "Verbunden" : "Online"), symbol: "applewatch", tint: LovePalette.pink)) }
        if let motion = value.motion, motion != "Unbekannt" { list.append(Fact(id: "Bewegung", value: MotionPresentation.title(motion), symbol: MotionPresentation.symbol(motion), tint: LovePalette.cyan)) }
        if let steps = value.steps { list.append(Fact(id: "Schritte", value: steps.formatted(.number.locale(Locale(identifier: "de_DE"))), symbol: "shoeprints.fill", tint: LovePalette.coral)) }
        if let sleep = value.sleepMinutes, sleep > 0 { list.append(Fact(id: "Schlaf", value: "\(sleep / 60) h \(sleep % 60) min", symbol: "bed.double.fill", tint: LovePalette.violet)) }
        if let pulse = value.healthMetrics?["heart_rate"] { list.append(Fact(id: "Puls", value: "\(Int(pulse))", symbol: "heart.text.square.fill", tint: LovePalette.pink)) }
        if let music = value.music { list.append(Fact(id: music.artist ?? "Hört", value: music.title, symbol: "music.note", tint: LovePalette.blush)) }
        return list
    }
    private func cell(_ fact: Fact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: fact.symbol).font(.footnote.weight(.semibold)).foregroundStyle(fact.tint)
            Text(fact.value).font(.footnote.weight(.bold)).lineLimit(2).minimumScaleFactor(0.7)
            Text(fact.id).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading).padding(9).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).accessibilityElement(children: .combine)
    }
    private var hearts: some View {
        HStack { Label("Du \(model.glance.today(model.glance.hearts))", systemImage: "heart.fill"); Spacer(); Label("\(model.name) \(model.glance.today(model.glance.theirHearts))", systemImage: "heart.fill").lineLimit(1) }
            .font(.caption2.weight(.semibold)).foregroundStyle(LovePalette.pink).padding(10).background(.white.opacity(0.1), in: Capsule()).accessibilityElement(children: .combine).accessibilityLabel("Herzen heute")
    }
}

struct WatchStatus: View {
    @Environment(WatchModel.self) private var model
    @State private var hours = 4
    @State private var working = false
    private static let ready = ["Bin unterwegs 🚗", "Auf Arbeit 💼", "Denk an dich 💗", "Beim Sport 🏃", "Esse gerade 🍝", "Gleich im Bett 😴"]
    var body: some View {
        List {
            if let words = model.mine?.ownWords {
                Section("Gerade") { Text(words).font(.headline); Button("Status entfernen", systemImage: "xmark", role: .destructive) { share("") } }
            }
            if let night = model.sleep?.mine.night { Section("Deine Nacht") { WatchNight(title: night.level.map { "Index: " + $0.title } ?? "Letzte Nacht", night: night).listRowInsets(.init()).listRowBackground(Color.clear) } }
            if model.features?.napEnabled == true { WatchNap() }
            Section {
                TextFieldLink(prompt: Text("Was machst du gerade?")) { Label("Schreiben oder sprechen", systemImage: "mic.fill") } onSubmit: { share($0) }
                Picker("Bleibt", selection: $hours) { Text("1 Stunde").tag(1); Text("4 Stunden").tag(4); Text("8 Stunden").tag(8); Text("Bis ich ihn ändere").tag(0) }
                ForEach(Self.ready, id: \.self) { words in Button(words) { share(words) } }
            } header: { Text("Neuer Status") }
            if model.features?.quietEnabled == true {
                Section {
                    if let rest = model.mine?.rest { LabeledContent("Ruhe bis", value: rest.until.formatted(date: .omitted, time: .shortened)); Button("Ruhe beenden", systemImage: "bell.fill") { quiet(nil) } }
                    else { ForEach([1, 2, 8], id: \.self) { count in Button(count == 1 ? "1 Stunde Ruhe" : "\(count) Stunden Ruhe", systemImage: "moon.zzz.fill") { quiet(count) } } }
                } header: { Text("Ruhe") } footer: { Text("Mitteilungen von RJ Love kommen dann still an.") }
            }
        }.navigationTitle("Mein Status").disabled(working).overlay { if working { ProgressView() } }
    }
    private func share(_ words: String) { working = true; Task { _ = await model.shareStatus(words.trimmingCharacters(in: .whitespacesAndNewlines), hours: hours); working = false } }
    private func quiet(_ hours: Int?) { working = true; Task { await model.rest(until: hours.map { Date.now.addingTimeInterval(Double($0) * 3600) }); working = false } }
}
