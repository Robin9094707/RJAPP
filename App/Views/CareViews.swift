import MapKit
import SwiftUI

/// Everything the two are told about each other, in one place: what still waits, the rules, and what was told lately.
struct CarePage: View {
    @Environment(AppState.self) private var app
    @State private var care = CareCenter.shared
    @State private var adding = false
    @State private var confirming: Bool?
    @State private var birthday: Side?
    private struct Side: Identifiable { let theirs: Bool; var id: Bool { theirs } }
    private var name: String { care.partner }
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if care.enabled { waiting; places; rules(theirs: false); rules(theirs: true); birthdays; lately }
                else { ContentUnavailableView("Bald verfügbar", systemImage: "bell.badge", description: Text("Dafür braucht euer Server das Update auf 13.7.0.")) }
            }.padding(.horizontal, 18).padding(.vertical, 10).padding(.bottom, 24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Mitteilungen").navigationBarTitleDisplayMode(.inline)
        .toolbar { if care.enabled { ToolbarItem(placement: .topBarTrailing) { Button("Hinzufügen", systemImage: "plus") { adding = true }.accessibilityIdentifier("care-add") } } }
        .task { await care.refresh() }.refreshable { await care.refresh() }
        .sheet(isPresented: $adding) { PlaceAlertSheet() }
        .sheet(item: $birthday) { BirthdaySheet(theirs: $0.theirs) }
        .confirmationDialog("Bei längerem Offline-Sein Bescheid geben?", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible, presenting: confirming) { theirs in
            Button("Einschalten") { care.rule("offline", true, theirs: theirs) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in Text("Die Mitteilung kommt erst nach ungefähr 15 Minuten ganz ohne Netz. Ist die Apple Watch noch erreichbar, kommt keine. Ein kurzes Funkloch zählt nicht.") }
        .modifier(CareProblem())
        .accessibilityIdentifier("care-page")
    }
    private var waiting: some View {
        LoveGroup("Einmalig", footer: "Diese Mitteilungen kommen genau einmal und verschwinden danach von selbst. Ihr seht beide, was aussteht.") {
            ForEach(care.state.alerts) { alert in AlertRow(alert: alert); LoveRowDivider() }
            Button { adding = true } label: { HStack(spacing: 13) { LoveIcon(symbol: "plus.circle.fill", tint: LovePalette.pink, size: 30); Text("Mitteilung hinzufügen").foregroundStyle(LovePalette.pink); Spacer() }.frame(minHeight: 36).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
    }
    private var places: some View {
        LoveGroup("Orte", footer: "Für jeden Ort eigene Tage, Uhrzeiten und Pausen.") {
            Button { app.open(.places) } label: {
                let told = (care.state.places ?? []).filter { place in care.me.flatMap { place.rules?[$0]?.on } == true }.map(\.name)
                HStack(spacing: 13) { LoveIcon(symbol: "mappin.circle.fill", tint: LovePalette.cyan, size: 30); VStack(alignment: .leading, spacing: 1) { Text("Unsere Orte").foregroundStyle(.primary); Text(told.isEmpty ? "Ankommen und Losgehen, jedes Mal" : "Du bekommst Bescheid: " + told.joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary) }; Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.frame(minHeight: 36).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("care-places")
        }
    }
    private func rules(theirs: Bool) -> some View {
        let value = theirs ? care.theirRules : care.myRules
        return LoveGroup(theirs ? "\(name) bekommt Bescheid" : "Du bekommst Bescheid", footer: theirs ? "Ihr dürft beide alles anpassen. Änderungen sieht auch \(name)." : nil) {
            toggle(theirs ? "Dein Akku ist bald leer" : "Akku von \(name) ist bald leer", "Bei 15, 10 und 5 %", "battery.25percent", .orange, value.battery) { care.rule("battery", $0, theirs: theirs) }
            LoveRowDivider()
            toggle(theirs ? "Du bist länger offline" : "\(name) ist länger offline", "Kein Netz und auch keine Apple Watch", "antenna.radiowaves.left.and.right.slash", .red, value.offline) { if $0 { confirming = theirs } else { care.rule("offline", false, theirs: theirs) } }
            LoveRowDivider()
            toggle(theirs ? "Deine Fahrten" : "Fahrten von \(name)", "Losgefahren und gut angekommen", "car.fill", LovePalette.blue, value.drives) { care.rule("drives", $0, theirs: theirs) }
        }
    }
    private func toggle(_ title: String, _ detail: String, _ symbol: String, _ tint: Color, _ on: Bool, _ change: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: change)) {
            HStack(spacing: 13) { LoveIcon(symbol: symbol, tint: tint, size: 30); VStack(alignment: .leading, spacing: 1) { Text(title); Text(detail).font(.footnote).foregroundStyle(.secondary) } }
        }.tint(LovePalette.pink)
    }
    private var birthdays: some View {
        LoveGroup("Festtage") {
            BirthdayRow(theirs: true) { birthday = Side(theirs: true) }; LoveRowDivider(); BirthdayRow(theirs: false) { birthday = Side(theirs: false) }; LoveRowDivider(); FestivalToggle()
        }
    }
    @ViewBuilder private var lately: some View {
        if !care.feed.isEmpty {
            LoveGroup("Zuletzt") {
                ForEach(care.feed.prefix(30)) { item in
                    HStack(alignment: .top, spacing: 13) {
                        LoveIcon(symbol: item.symbol, tint: item.mine ? LovePalette.pink : LovePalette.violet, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.weight(.semibold)); Text(item.mine ? item.body : "Mitteilung an \(name)").font(.footnote).foregroundStyle(.secondary)
                            if let date = item.at.rjDate { Text(date.formatted(.relative(presentation: .named))).font(.caption2).foregroundStyle(.tertiary) }
                        }
                        Spacer(minLength: 0)
                    }.accessibilityElement(children: .combine)
                    if item.id != care.feed.prefix(30).last?.id { LoveRowDivider() }
                }
            }
        }
    }
}
struct FestivalToggle: View {
    @AppStorage(CelebrationStage.weatherKey) private var on = true
    var body: some View {
        Toggle(isOn: $on) { HStack(spacing: 13) { LoveIcon(symbol: "sparkles", tint: LovePalette.coral, size: 30); VStack(alignment: .leading, spacing: 1) { Text("Animationen an Festtagen"); Text("Nur auf diesem Gerät").font(.footnote).foregroundStyle(.secondary) } } }.tint(LovePalette.pink)
    }
}
struct CareProblem: ViewModifier {
    @State private var care = CareCenter.shared
    func body(content: Content) -> some View { content.alert("Das hat nicht geklappt", isPresented: Binding(get: { care.problem != nil }, set: { if !$0 { care.problem = nil } })) { Button("OK", role: .cancel) {} } message: { Text(care.problem ?? "") } }
}
struct AlertRow: View {
    let alert: CareState.PlaceAlert
    @State private var care = CareCenter.shared
    var body: some View {
        HStack(spacing: 13) {
            LoveIcon(symbol: alert.symbol, tint: alert.arriving ? LovePalette.cyan : LovePalette.coral, size: 30)
            VStack(alignment: .leading, spacing: 1) { Text(alert.words(me: care.me, partner: care.partner)).font(.subheadline.weight(.semibold)); Text(alert.receiver(me: care.me, partner: care.partner)).font(.footnote).foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            Button { care.remove(alert) } label: { Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.lovePress).accessibilityLabel("Mitteilung entfernen").accessibilityIdentifier("alert-remove")
        }.transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
struct BirthdayRow: View {
    let theirs: Bool
    let open: () -> Void
    @State private var care = CareCenter.shared
    var body: some View {
        let day = theirs ? care.theirBirthday : care.myBirthday
        Button(action: open) {
            HStack(spacing: 13) {
                LoveIcon(symbol: "birthday.cake.fill", tint: theirs ? LovePalette.pink : LovePalette.violet, size: 30)
                VStack(alignment: .leading, spacing: 1) { Text(theirs ? "Geburtstag von \(care.partner)" : "Dein Geburtstag").foregroundStyle(.primary); Text(day?.words() ?? "Noch nicht eingetragen").font(.footnote).foregroundStyle(.secondary) }
                Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.frame(minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct BirthdaySheet: View {
    let theirs: Bool
    var first = false
    @Environment(\.dismiss) private var dismiss
    @State private var care = CareCenter.shared
    @State private var date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2000, month: 6, day: 15, hour: 12)) ?? .now
    @State private var saving = false
    var body: some View {
        VStack(spacing: 16) {
            Text("🎂").font(.system(size: 62)).padding(.top, 26)
            Text(theirs ? "Wann hat \(care.partner) Geburtstag?" : "Wann hast du Geburtstag?").font(.loveDisplay(25)).multilineTextAlignment(.center)
            Text(theirs ? "Du wirst rechtzeitig daran erinnert." : "\(care.partner) sieht den Tag und wird rechtzeitig daran erinnert.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            DatePicker("Geburtstag", selection: $date, in: ...Date.now, displayedComponents: .date).datePickerStyle(.wheel).labelsHidden().environment(\.locale, Locale(identifier: "de_DE")).frame(maxHeight: 190)
            Button { saving = true; Task { if await care.birthday(date, theirs: theirs) { Haptics.success(); dismiss() }; saving = false } } label: { Text("Eintragen").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(saving).accessibilityIdentifier("birthday-save")
            Button(first ? "Später" : "Abbrechen") { dismiss() }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            if !first, (theirs ? care.theirBirthday : care.myBirthday) != nil { Button("Eintrag entfernen", role: .destructive) { Task { if await care.birthday(nil, theirs: theirs) { dismiss() } } }.font(.footnote) }
        }.padding(.horizontal, 24).padding(.bottom, 18).frame(maxWidth: 520)
            .onAppear { if let known = theirs ? care.theirBirthday : care.myBirthday { date = known.date } }
            .presentationDetents([.height(570), .large]).presentationDragIndicator(.visible).modifier(CareProblem())
    }
}

// MARK: - A new place alert

/// Built like "Mitteilungen" in Apple's own app: who, when, where. It always counts for once only.
struct PlaceAlertSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var care = CareCenter.shared
    @State private var forThem = false
    @State private var kind = "leave"
    @State private var goal: CareState.Place?
    @State private var radius = 150.0
    @State private var hereName: String?
    @State private var saving = false
    /// When the other one shall be told, it is about the own way.
    private var here: CLLocationCoordinate2D? {
        if forThem { return app.location.lastLocation?.coordinate }
        guard let value = app.partner?.presence, value.locationSharing == true, let lat = value.latitude, let lon = value.longitude else { return nil }
        return .init(latitude: lat, longitude: lon)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Wer bekommt Bescheid?") {
                    Picker("Wer bekommt Bescheid?", selection: $forThem) { Text("Ich").tag(false); Text(care.partner).tag(true) }.pickerStyle(.segmented).labelsHidden()
                }
                Section("Wann?") {
                    choice("leave", forThem ? "Wenn ich losgehe" : "Wenn \(care.partner) losgeht", here == nil ? "Gerade ist kein Standort da" : hereName.map { "Von: " + $0 } ?? "Vom jetzigen Ort", "figure.walk.departure")
                    choice("arrive", forThem ? "Wenn ich ankomme" : "Wenn \(care.partner) ankommt", goal?.name ?? "Ort auswählen", "mappin.and.ellipse")
                }
                if kind == "arrive" {
                    Section { NavigationLink { PlacePicker(selection: $goal, start: here) } label: { LabeledContent("Ort", value: goal?.name ?? "Auswählen") }.accessibilityIdentifier("alert-place") }
                }
                Section {
                    Picker("Umkreis", selection: $radius) { Text("Klein · 100 m").tag(100.0); Text("Mittel · 150 m").tag(150.0); Text("Groß · 500 m").tag(500.0) }
                } footer: { Text(kind == "leave" ? "Die Mitteilung kommt einmal, sobald der Umkreis wirklich verlassen wurde, und verschwindet dann." : "Die Mitteilung kommt einmal bei der nächsten Ankunft. Nur Vorbeifahren zählt nicht.") }
            }
            .navigationTitle("Mitteilung").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { save() }.disabled(saving || kind == "arrive" && goal == nil || kind == "leave" && here == nil).accessibilityIdentifier("alert-save") }
            }
            .task(id: forThem) { hereName = nil; if let here { hereName = await CareCenter.placeName(here) } }
        }.presentationDetents([.large]).modifier(CareProblem())
    }
    private func choice(_ value: String, _ title: String, _ detail: String, _ symbol: String) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { kind = value } } label: {
            HStack(spacing: 13) { LoveIcon(symbol: symbol, tint: value == "leave" ? LovePalette.coral : LovePalette.cyan, size: 30); VStack(alignment: .leading, spacing: 1) { Text(title).foregroundStyle(.primary); Text(detail).font(.footnote).foregroundStyle(.secondary) }; Spacer(); if kind == value { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(LovePalette.pink) } }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(kind == value ? .isSelected : [])
    }
    private func save() {
        saving = true
        Task {
            // Leaving counts from where the server last saw the person, so a rounded position on this side cannot spoil it.
            let spot = kind == "arrive" ? goal.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } : nil
            if await care.add(kind: kind, forThem: forThem, name: kind == "arrive" ? goal?.name ?? "" : hereName ?? "", at: spot, radius: radius) { dismiss() }
            saving = false
        }
    }
}

/// Your places, a search, or simply the middle of the map.
struct PlacePicker: View {
    @Binding var selection: CareState.Place?
    var start: CLLocationCoordinate2D?
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var care = CareCenter.shared
    @State private var words = ""
    @State private var found: [CareState.Place] = []
    @State private var middle: CLLocationCoordinate2D?
    @State private var position = MapCameraPosition.automatic
    @State private var naming = false
    var body: some View {
        List {
            if !found.isEmpty { Section("Gefunden") { ForEach(found) { row($0, "magnifyingglass") } } }
            else {
                Section {
                    Map(position: $position) { UserAnnotation() }.frame(height: 260).listRowInsets(EdgeInsets())
                        .overlay { Image(systemName: "mappin").font(.system(size: 34, weight: .bold)).foregroundStyle(LovePalette.pink).shadow(radius: 3, y: 2).offset(y: -15).allowsHitTesting(false) }
                        .onMapCameraChange(frequency: .onEnd) { middle = $0.camera.centerCoordinate }
                    Button { take() } label: { HStack { Label("Diesen Punkt nehmen", systemImage: "checkmark.circle.fill"); Spacer(); if naming { ProgressView() } } }.disabled(middle == nil || naming).accessibilityIdentifier("place-take")
                } footer: { Text("Verschiebe die Karte, bis die Nadel auf dem Ort steht.") }
                if let mine = app.location.lastLocation?.coordinate { Section { Button { choose(.init(id: "me", name: "Mein jetziger Ort", latitude: mine.latitude, longitude: mine.longitude)) } label: { Label("Mein jetziger Ort", systemImage: "location.fill") } } }
                if let places = care.state.places, !places.isEmpty { Section("Eure Orte") { ForEach(places) { row($0, "mappin.circle.fill") } } }
            }
        }
        .searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "Adresse oder Laden suchen")
        .task(id: words) { await search() }
        .onAppear { if let spot = selection.map({ CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }) ?? start ?? app.location.lastLocation?.coordinate { position = .region(MKCoordinateRegion(center: spot, latitudinalMeters: 900, longitudinalMeters: 900)) } }
        .navigationTitle("Ort auswählen").navigationBarTitleDisplayMode(.inline)
    }
    private func row(_ place: CareState.Place, _ symbol: String) -> some View { Button { choose(place) } label: { Label { Text(place.name).foregroundStyle(.primary) } icon: { Image(systemName: symbol).foregroundStyle(LovePalette.pink) } } }
    private func choose(_ place: CareState.Place) { Haptics.selection(); selection = place; dismiss() }
    private func take() {
        guard let middle else { return }
        naming = true
        Task { let name = await CareCenter.placeName(middle) ?? "Gewählter Ort"; naming = false; choose(.init(id: "pin", name: name, latitude: middle.latitude, longitude: middle.longitude)) }
    }
    private func search() async {
        let ask = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ask.count > 1 else { found = []; return }
        try? await Task.sleep(for: .milliseconds(350)); guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = ask
        if let spot = start ?? app.location.lastLocation?.coordinate { request.region = MKCoordinateRegion(center: spot, latitudinalMeters: 20000, longitudinalMeters: 20000) }
        guard let items = try? await MKLocalSearch(request: request).start().mapItems, !Task.isCancelled else { return }
        found = items.prefix(12).enumerated().map { index, item in
            let street = item.address?.shortAddress ?? ""
            return .init(id: "s\(index)", name: item.name ?? (street.isEmpty ? "Ort" : street), latitude: item.location.coordinate.latitude, longitude: item.location.coordinate.longitude)
        }
    }
}

// MARK: - Company on the way

struct CompanionSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var care = CareCenter.shared
    @State private var toPartner = true
    @State private var goal: CareState.Place?
    @State private var transport = "car"
    @State private var minutes: Double?
    @State private var looking = false
    @State private var sending = false
    private var target: CLLocationCoordinate2D? {
        if !toPartner { return goal.map { .init(latitude: $0.latitude, longitude: $0.longitude) } }
        guard let value = app.partner?.presence, value.locationSharing == true, let lat = value.latitude, let lon = value.longitude else { return nil }
        return .init(latitude: lat, longitude: lon)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 6) {
                        ZStack { Circle().fill(LovePalette.heart).frame(width: 74, height: 74); Image(systemName: "figure.walk.motion").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white) }
                        Text("Wegbegleitung").font(.loveDisplay(26)); Text("\(care.partner) sieht, wann du ankommst, und kann sich schon freuen.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.padding(.top, 6)
                    LoveGroup("Wohin?") {
                        Picker("Wohin?", selection: $toPartner) { Text("Zu \(care.partner)").tag(true); Text("Anderer Ort").tag(false) }.pickerStyle(.segmented)
                        if !toPartner { NavigationLink { PlacePicker(selection: $goal, start: app.location.lastLocation?.coordinate) } label: { HStack { LoveIcon(symbol: "mappin.and.ellipse", tint: LovePalette.cyan, size: 30); Text(goal?.name ?? "Ort auswählen").foregroundStyle(.primary); Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }.frame(minHeight: 40) } }
                    }
                    LoveGroup("Wie?") {
                        Picker("Wie?", selection: $transport) { Label("Auto", systemImage: "car.fill").tag("car"); Label("Bus & Bahn", systemImage: "bus.fill").tag("transit"); Label("Zu Fuß", systemImage: "figure.walk").tag("walk"); Label("Rad", systemImage: "bicycle").tag("bike") }.pickerStyle(.segmented)
                        HStack { Text("Ankunft").foregroundStyle(.secondary); Spacer(); if looking { ProgressView() } else if let minutes { Text("ungefähr \(Date.now.addingTimeInterval(minutes * 60).formatted(date: .omitted, time: .shortened)) · \(Int(minutes.rounded())) Min.").fontWeight(.semibold).monospacedDigit() } else { Text(target == nil ? "Ziel fehlt noch" : "wird unterwegs berechnet").foregroundStyle(.secondary) } }.font(.subheadline)
                    }
                    Button { send() } label: { Text("Wegbegleitung starten").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(target == nil || sending || looking).accessibilityIdentifier("companion-start")
                    Text("\(care.partner) bekommt nur wenige Mitteilungen: beim Start, wenn du in Bus oder Bahn sitzt, wenn du gleich da bist und wenn du ankommst. Nach der Ankunft endet alles von selbst.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(18).frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .background(LoveBackground()).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
            .task(id: "\(toPartner)\(transport)\(goal?.id ?? "")\(goal?.name ?? "")") { await estimate() }
        }.presentationDetents([.large]).modifier(CareProblem())
    }
    private func estimate() async {
        guard let target, let here = app.location.lastLocation?.coordinate else { minutes = nil; return }
        looking = true; let value = await CompanionGuide.minutes(from: here, to: target, by: transport)
        guard !Task.isCancelled else { return }
        minutes = value; looking = false
    }
    private func send() {
        guard let target else { return }
        sending = true
        Task {
            // The server measures from the newest position, so it gets that first.
            if let here = app.location.lastLocation { await BackgroundLocationUploader.shared.upload(here, force: true) }
            var body: [String: Any] = ["action": "start", "to_partner": toPartner, "transport": transport]
            if let minutes { body["minutes"] = minutes }
            if !toPartner { body["latitude"] = target.latitude; body["longitude"] = target.longitude; body["name"] = goal?.name ?? "" }
            if await care.send("companion", body) { Haptics.success(); dismiss() }
            sending = false
        }
    }
}

/// The running way as a card: a small road with the picture travelling along it.
struct CompanionCard: View {
    let trip: CareState.Companion
    var brief = false
    @State private var care = CareCenter.shared
    @State private var ending = false
    @Environment(\.accessibilityReduceMotion) private var calm
    private var mine: Bool { trip.userID == care.me }
    private var title: String {
        let goal = trip.toPartner == true ? (mine ? "zu \(care.partner)" : "zu dir") : "nach „\(trip.name ?? "Ziel")“"
        return mine ? "Du bist auf dem Weg \(goal)" : "\(care.partner) ist auf dem Weg \(goal)"
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { line in
            VStack(alignment: .leading, spacing: brief ? 7 : 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(brief ? .caption.weight(.semibold) : .headline).lineLimit(brief ? 1 : 2)
                    Spacer(minLength: 4)
                    Text(trip.running ? "\(trip.minutes(line.date)) Min." : "Da!").font(brief ? .caption.weight(.bold) : .title3.weight(.bold)).monospacedDigit().foregroundStyle(LovePalette.pink).contentTransition(.numericText())
                }
                road
                HStack(spacing: 6) {
                    if let words = trip.words { Text(words).lineLimit(1) }
                    Spacer(minLength: 4)
                    if trip.running, let arrival = trip.arrival { Text("Ankunft ca. " + arrival.formatted(date: .omitted, time: .shortened)).monospacedDigit().fixedSize() }
                }.font(brief ? .caption2.weight(.medium) : .subheadline).foregroundStyle(.secondary)
                if !brief, mine, trip.running { Button("Wegbegleitung beenden", role: .destructive) { ending = true }.font(.subheadline.weight(.semibold)).buttonStyle(.glass) }
            }
        }
        .animation(.smooth(duration: 0.6), value: trip)
        .confirmationDialog("Wegbegleitung beenden?", isPresented: $ending, titleVisibility: .visible) { Button("Beenden", role: .destructive) { care.endTrip() }; Button("Weiter begleiten", role: .cancel) {} }
        .accessibilityElement(children: brief ? .combine : .contain).accessibilityIdentifier("companion-card")
    }
    private var road: some View {
        GeometryReader { area in
            let size: CGFloat = brief ? 22 : 34, run = max(0, area.size.width - size - (brief ? 20 : 30)), x = run * trip.progress
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(height: brief ? 4 : 6)
                Capsule().fill(LovePalette.heart).frame(width: x + size / 2, height: brief ? 4 : 6)
                Image(systemName: trip.toPartner == true ? "heart.fill" : "flag.checkered").font(.system(size: brief ? 13 : 19, weight: .bold)).foregroundStyle(LovePalette.pink).frame(maxWidth: .infinity, alignment: .trailing)
                PartnerAvatar(name: care.partner, size: size, mine: mine).overlay(alignment: .bottomTrailing) { Image(systemName: trip.symbol).font(.system(size: brief ? 7 : 10, weight: .bold)).foregroundStyle(.white).padding(brief ? 2.5 : 4).background(LovePalette.blue, in: Circle()).offset(x: 4, y: 3) }.offset(x: x)
            }.frame(maxHeight: .infinity)
        }.frame(height: brief ? 26 : 40)
    }
}
/// The same way in the chat, right below the head of the conversation. A tap leads to the map.
struct CompanionBar: View {
    @Environment(AppState.self) private var app
    @State private var care = CareCenter.shared
    var body: some View {
        if let trip = care.theirsOnTheWay ?? care.mineOnTheWay {
            Button { app.open(.map) } label: { CompanionCard(trip: trip, brief: true).padding(.horizontal, 16).padding(.vertical, 9).contentShape(Rectangle()) }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 16).frame(maxWidth: 520)
                .transition(.move(edge: .top).combined(with: .opacity)).accessibilityHint("Öffnet die Karte").accessibilityIdentifier("companion-bar")
        }
    }
}
