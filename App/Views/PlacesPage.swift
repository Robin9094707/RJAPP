import CoreLocation
import MapKit
import SwiftUI

/// Your places: who is where right now, and who hears about coming and going. Both see and change the same.
struct PlacesPage: View {
    @Environment(AppState.self) private var app
    @State private var care = CareCenter.shared
    @State private var editing: PlaceDraft?
    @State private var position = MapCameraPosition.automatic
    @State private var deleting: SharedRecord?
    private var places: [SharedRecord] { app.geofences.filter { $0.payload.latitude != nil && $0.payload.longitude != nil }.sorted { ($0.payload.name ?? "").localizedStandardCompare($1.payload.name ?? "") == .orderedAscending } }
    private var partnerSpot: CLLocationCoordinate2D? { app.partnerSpot }
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if places.isEmpty { welcome } else {
                    map
                    LoveGroup(footer: "Neue Orte melden sich erst, wenn ihr das einschaltet.") {
                        ForEach(places) { place in
                            Button { editing = PlaceDraft(place, rules: rules(place)) } label: { row(place) }.buttonStyle(.plain).accessibilityIdentifier("place-row")
                                .contextMenu { Button("Bearbeiten", systemImage: "pencil") { editing = PlaceDraft(place, rules: rules(place)) }; Button("Löschen", systemImage: "trash", role: .destructive) { deleting = place } }
                            LoveRowDivider()
                        }
                        Button { add() } label: { HStack(spacing: 13) { LoveIcon(symbol: "plus.circle.fill", tint: LovePalette.pink, size: 30); Text("Ort hinzufügen").foregroundStyle(LovePalette.pink); Spacer() }.frame(minHeight: 36).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier("place-add")
                    }
                }
            }.padding(.horizontal, 18).padding(.vertical, 10).padding(.bottom, 24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Unsere Orte").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Ort hinzufügen", systemImage: "plus") { add() }.accessibilityIdentifier("place-new") } }
        .task { await care.refresh() }.refreshable { await app.syncNow(showErrors: false); await care.refresh() }
        .sheet(item: $editing) { PlaceEditor(draft: $0) }
        .modifier(PlaceRemoval(place: $deleting)).modifier(CareProblem())
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--place-edit"), let first = places.first { editing = PlaceDraft(first, rules: rules(first)) } else if ProcessInfo.processInfo.arguments.contains("--place-new") { add() } }
        #endif
        .accessibilityIdentifier("places-page")
    }
    private func add() { Haptics.selection(); editing = PlaceDraft(at: app.location.lastLocation?.coordinate ?? partnerSpot) }
    private func rules(_ place: SharedRecord) -> [String: PlaceRule] { care.state.places?.first { $0.id == place.id }?.rules ?? [:] }
    private var welcome: some View {
        VStack(spacing: 16) {
            ZStack { Circle().fill(LovePalette.heart).frame(width: 84, height: 84); Image(systemName: "house.and.flag.fill").font(.system(size: 36, weight: .semibold)).foregroundStyle(.white) }.padding(.top, 30)
            Text("Eure Orte").font(.loveDisplay(27))
            Text("Gib Zuhause, der Arbeit oder eurem Lieblingscafé einen Namen. Dann steht auf der Karte „Zuhause“ statt der Straße.").foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { add() } label: { Text("Ersten Ort anlegen").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).accessibilityIdentifier("place-first")
        }.padding(.horizontal, 12)
    }
    private var map: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            ForEach(places) { place in
                let spot = CLLocationCoordinate2D(latitude: place.payload.latitude ?? 0, longitude: place.payload.longitude ?? 0)
                MapCircle(center: spot, radius: place.payload.radius ?? 100).foregroundStyle(place.placeKind.tint.opacity(0.14)).stroke(place.placeKind.tint.opacity(0.7), lineWidth: 1.5)
                Annotation(place.payload.name ?? "Ort", coordinate: spot) { PlaceBadge(kind: place.placeKind, size: 34).onTapGesture { editing = PlaceDraft(place, rules: rules(place)) } }
            }
            if let partnerSpot, app.partner?.presence?.place == nil { Annotation(care.partner, coordinate: partnerSpot) { PartnerAvatar(name: care.partner, size: 36).overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }.shadow(radius: 3, y: 1) } }
        }
        .frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
    private func row(_ place: SharedRecord) -> some View {
        let theirs = app.partner?.presence?.place?.id == place.id, mine = app.myStatus?.place?.id == place.id, rules = rules(place)
        return HStack(spacing: 13) {
            PlaceBadge(kind: place.placeKind, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.payload.name ?? "Ort").font(.headline).foregroundStyle(.primary)
                if theirs || mine { Text(theirs && mine ? "Ihr seid beide hier 💗" : theirs ? "\(care.partner) ist hier" + since(app.partner?.presence?.place?.since) : "Du bist hier").font(.subheadline.weight(.semibold)).foregroundStyle(.green) }
                else if let address = place.payload.location, !address.isEmpty { Text(address).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                if let rule = care.me.flatMap({ rules[$0] }), rule.on { Label(rule.words(), systemImage: "bell.fill").font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if theirs { PartnerAvatar(name: care.partner, size: 30) }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }.frame(minHeight: 46).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    private func since(_ text: String?) -> String { text?.rjDate.map { " seit " + $0.formatted(date: Calendar.current.isDateInToday($0) ? .omitted : .abbreviated, time: .shortened) } ?? "" }
}
struct PlaceRemoval: ViewModifier {
    @Binding var place: SharedRecord?
    var done: () -> Void = {}
    @Environment(AppState.self) private var app
    func body(content: Content) -> some View {
        content.confirmationDialog("Ort löschen?", isPresented: Binding(get: { place != nil }, set: { if !$0 { place = nil } }), titleVisibility: .visible, presenting: place) { value in
            Button("„\(value.payload.name ?? "Ort")“ löschen", role: .destructive) { Task { if await app.deleteRecord(value) { await CareCenter.shared.refresh(); done() } } }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in Text("Er verschwindet bei euch beiden, mit seinen Mitteilungen.") }
    }
}
struct PlaceBadge: View {
    let kind: PlaceKind
    var size: CGFloat = 34
    var body: some View { Image(systemName: kind.symbol).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white).frame(width: size, height: size).background(kind.tint.gradient, in: Circle()).overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: size > 38 ? 0 : 2) }.shadow(color: .black.opacity(size > 38 ? 0 : 0.2), radius: 3, y: 1).accessibilityHidden(true) }
}
extension PlaceKind {
    var tint: Color { switch self { case .home: LovePalette.pink; case .work: LovePalette.blue; case .school: LovePalette.violet; case .family: LovePalette.coral; case .shop: LovePalette.cyan; case .sport: .green; case .food: .orange; case .heart: LovePalette.pink; case .other: LovePalette.cyan } }
}
extension SharedRecord { var placeKind: PlaceKind { PlaceKind(payload.placeKind) } }
extension AppState {
    var partnerSpot: CLLocationCoordinate2D? {
        guard let value = partner?.presence, value.locationSharing == true, let a = value.latitude, let b = value.longitude else { return nil }
        let spot = CLLocationCoordinate2D(latitude: a, longitude: b); return CLLocationCoordinate2DIsValid(spot) ? spot : nil
    }
}

/// What is being changed about a place. Nothing is saved before "Sichern".
struct PlaceDraft: Identifiable {
    let id = UUID()
    var record: SharedRecord?
    var name = "", kind = PlaceKind.other, address = "", radius = 100.0
    var latitude: Double?, longitude: Double?
    var rules: [String: PlaceRule] = [:]
    init(at spot: CLLocationCoordinate2D?) { latitude = spot?.latitude; longitude = spot?.longitude }
    init(_ record: SharedRecord, rules: [String: PlaceRule]) {
        self.record = record; name = record.payload.name ?? ""; kind = record.placeKind; address = record.payload.location ?? ""; radius = record.payload.radius ?? 100
        latitude = record.payload.latitude; longitude = record.payload.longitude; self.rules = rules
    }
    var spot: CLLocationCoordinate2D? { get { latitude.flatMap { a in longitude.map { .init(latitude: a, longitude: $0) } } } set { latitude = newValue?.latitude; longitude = newValue?.longitude } }
}

/// One place: look for an address, pull the pin and the edge of the circle, and say who hears about it.
struct PlaceEditor: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var draft: PlaceDraft
    @State private var care = CareCenter.shared
    @State private var finder = PlaceFinder()
    @State private var position = MapCameraPosition.automatic
    @State private var saving = false
    @State private var pulling = false
    @State private var resizing = false
    @State private var naming: Task<Void, Never>?
    @State private var deleting: SharedRecord?
    @FocusState private var searching: Bool
    private var modern: Bool { app.features?.placesEnabled == true }
    private var me: String { app.me?.id ?? "me" }
    private var them: String { app.partner?.id ?? "them" }
    private let saved: [String: PlaceRule]
    init(draft: PlaceDraft) { _draft = State(initialValue: draft); saved = draft.rules }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                map.overlay(alignment: .top) { search }
                form
            }
            .navigationTitle(draft.record == nil ? "Neuer Ort" : "Ort bearbeiten").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { save() }.disabled(saving || draft.spot == nil || draft.name.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("place-save") }
            }
        }
        .interactiveDismissDisabled().onAppear { frame(animated: false); if draft.address.isEmpty { look() } }
        .modifier(PlaceRemoval(place: $deleting) { dismiss() }).modifier(CareProblem())
        .accessibilityIdentifier("place-editor")
    }

    // The map

    private var map: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: pulling || resizing ? [] : [.pan, .zoom]) {
                UserAnnotation()
                if let spot = draft.spot {
                    MapCircle(center: spot, radius: draft.radius).foregroundStyle(draft.kind.tint.opacity(0.18)).stroke(draft.kind.tint, lineWidth: 2)
                    Annotation("", coordinate: spot, anchor: .center) {
                        PlaceBadge(kind: draft.kind, size: 38).scaleEffect(pulling ? 1.25 : 1).animation(.spring(duration: 0.25), value: pulling).padding(14).contentShape(Circle())
                            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                                if !pulling { pulling = true; Haptics.impact(.soft) }
                                if let next = proxy.convert(value.location, from: .global) { draft.spot = next }
                            }.onEnded { _ in pulling = false; Haptics.selection(); draft.address = ""; look(); frame() })
                            .accessibilityElement().accessibilityLabel("Ort auf der Karte").accessibilityHint("Zum Verschieben ziehen").accessibilityIdentifier("place-pin")
                    }
                    Annotation("", coordinate: edge(spot), anchor: .center) {
                        Image(systemName: "arrow.left.and.right").font(.system(size: 12, weight: .heavy)).foregroundStyle(draft.kind.tint).frame(width: 30, height: 30).background(.white, in: Circle()).shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                            .overlay(alignment: .top) { if resizing { Text("\(Int(draft.radius)) m").font(.footnote.weight(.bold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5).background(draft.kind.tint, in: Capsule()).fixedSize().offset(y: -34) } }
                            .padding(10).contentShape(Circle())
                            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                                if !resizing { resizing = true; Haptics.impact(.soft) }
                                guard let next = proxy.convert(value.location, from: .global) else { return }
                                let wide = (FloorGauge.meters(spot.latitude, spot.longitude, next.latitude, next.longitude) / 10).rounded() * 10
                                draft.radius = min(1000, max(50, wide))
                            }.onEnded { _ in resizing = false; Haptics.selection(); frame() })
                            .accessibilityElement().accessibilityLabel("Umkreis").accessibilityValue("\(Int(draft.radius)) Meter").accessibilityIdentifier("place-edge")
                            .accessibilityAdjustableAction { way in draft.radius = min(1000, max(50, draft.radius + (way == .increment ? 25 : -25))); frame() }
                    }
                }
            }
            .onTapGesture(coordinateSpace: .global) { point in
                if searching { searching = false; return }
                guard let next = proxy.convert(point, from: .global) else { return }
                Haptics.selection(); withAnimation(.smooth(duration: 0.3)) { draft.spot = next }; draft.address = ""; look()
            }
        }
        .containerRelativeFrame(.vertical) { height, _ in height * 0.46 }
    }
    private func edge(_ spot: CLLocationCoordinate2D) -> CLLocationCoordinate2D { .init(latitude: spot.latitude, longitude: spot.longitude + draft.radius / (111_195 * cos(spot.latitude * .pi / 180))) }
    /// The whole circle with some room around it.
    private func frame(animated: Bool = true) {
        guard let spot = draft.spot else { return }
        let region = MKCoordinateRegion(center: spot, latitudinalMeters: draft.radius * 3.4, longitudinalMeters: draft.radius * 3.4)
        if animated { withAnimation(.smooth(duration: 0.7)) { position = .region(region) } } else { position = .region(region) }
    }
    private var search: some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Adresse oder Laden suchen", text: $finder.words).focused($searching).submitLabel(.search).autocorrectionDisabled().accessibilityIdentifier("place-search")
                    .onSubmit { if let first = finder.found.first { take(first) } }
                if finder.busy { ProgressView() } else if !finder.words.isEmpty { Button("Leeren", systemImage: "xmark.circle.fill") { finder.words = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary) }
            }.padding(.horizontal, 15).frame(height: 46).glassEffect(.regular.interactive(), in: Capsule())
            if searching, !finder.found.isEmpty {
                VStack(spacing: 0) {
                    ForEach(finder.found.prefix(4)) { item in
                        Button { take(item) } label: {
                            VStack(alignment: .leading, spacing: 1) { Text(item.name).font(.body.weight(.medium)).foregroundStyle(.primary); if !item.address.isEmpty { Text(item.address).font(.footnote).foregroundStyle(.secondary) } }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 9).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("place-found")
                        if item.id != finder.found.prefix(4).last?.id { Divider().padding(.leading, 16) }
                    }
                }.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).shadow(color: .black.opacity(0.15), radius: 10, y: 4)
            }
            if !searching { Text(draft.spot == nil ? "Tippe auf die Karte oder suche eine Adresse" : "Nadel ziehen · am Rand die Größe ändern").font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 6).background(.regularMaterial, in: Capsule()).allowsHitTesting(false).opacity(pulling || resizing ? 0 : 1) }
        }
        .padding(.horizontal, 14).padding(.top, 10).animation(.smooth(duration: 0.2), value: finder.found)
        .task(id: finder.words) { await finder.look(near: draft.spot ?? app.location.lastLocation?.coordinate) }
    }
    private func take(_ item: PlaceFinder.Hit) {
        Haptics.selection(); searching = false; finder.words = ""
        draft.spot = .init(latitude: item.latitude, longitude: item.longitude); draft.address = item.address
        if draft.name.isEmpty { draft.name = item.name }
        frame()
    }
    private func look() {
        naming?.cancel(); guard let spot = draft.spot else { return }
        naming = Task {
            guard let ask = MKReverseGeocodingRequest(location: CLLocation(latitude: spot.latitude, longitude: spot.longitude)), let item = try? await ask.mapItems.first, !Task.isCancelled else { return }
            draft.address = item.address?.shortAddress ?? item.name ?? ""
        }
    }

    // What belongs to it

    private var form: some View {
        Form {
            Section {
                TextField("Name, zum Beispiel Zuhause", text: $draft.name).font(.title3.weight(.semibold)).accessibilityIdentifier("place-name")
                if !draft.address.isEmpty { Label(draft.address, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(.secondary) }
                if modern { kinds }
            }
            if modern {
                RuleSection(title: "Du bekommst Bescheid", who: care.partner, rule: rule(me))
                RuleSection(title: "\(care.partner) bekommt Bescheid", who: nil, rule: rule(them))
            } else {
                Section { Toggle("Wenn \(care.partner) ankommt", isOn: old(\.enter)); Toggle("Wenn \(care.partner) losgeht", isOn: old(\.exit)) } header: { Text("Du bekommst Bescheid") } footer: { Text("Bestimmte Tage und Uhrzeiten gehen, sobald euer Server auf 13.11.0 aktualisiert ist.") }
            }
            if let record = draft.record { Section { Button("Ort löschen", role: .destructive) { deleting = record } } }
        }.scrollDismissesKeyboard(.interactively)
    }
    private var kinds: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(PlaceKind.allCases) { kind in
                    let on = draft.kind == kind
                    Button { Haptics.selection(); if draft.name.isEmpty || PlaceKind.allCases.contains(where: { $0.title == draft.name }), kind != .other { draft.name = kind.title }; withAnimation(.smooth(duration: 0.2)) { draft.kind = kind } } label: {
                        Label(kind.title, systemImage: kind.symbol).font(.subheadline.weight(.semibold)).padding(.horizontal, 13).padding(.vertical, 9).foregroundStyle(on ? .white : .primary).background(on ? AnyShapeStyle(kind.tint.gradient) : AnyShapeStyle(.quaternary), in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("place-kind-" + kind.rawValue)
                }
            }.padding(.horizontal, 16)
        }.scrollIndicators(.hidden).listRowInsets(EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0))
    }
    private func rule(_ person: String) -> Binding<PlaceRule> { Binding { draft.rules[person] ?? PlaceRule() } set: { draft.rules[person] = $0 } }
    /// Older servers keep two switches in the place itself.
    private func old(_ key: WritableKeyPath<PlaceRule, Bool>) -> Binding<Bool> {
        Binding { draft.rules["old"]?[keyPath: key] ?? (key == \.enter ? draft.record?.payload.notifyOnEnter : draft.record?.payload.notifyOnExit) ?? false } set: { on in
            var value = draft.rules["old"] ?? PlaceRule(enter: draft.record?.payload.notifyOnEnter ?? false, exit: draft.record?.payload.notifyOnExit ?? false); value[keyPath: key] = on; draft.rules["old"] = value
        }
    }
    private func save() {
        guard let spot = draft.spot else { return }
        saving = true; naming?.cancel()
        Task {
            defer { saving = false }
            let past = draft.record?.payload, old = draft.rules["old"]
            var payload = RecordPayload(targetID: past?.targetID ?? (modern ? nil : app.partner?.id), name: String(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), latitude: spot.latitude, longitude: spot.longitude, radius: draft.radius,
                                        notifyOnEnter: old?.enter ?? past?.notifyOnEnter ?? (past == nil ? false : nil), notifyOnExit: old?.exit ?? past?.notifyOnExit ?? (past == nil ? false : nil))
            // An older server refuses what it does not know.
            if modern { payload.placeKind = draft.kind.rawValue; payload.location = draft.address.isEmpty ? nil : String(draft.address.prefix(300)) }
            var record = draft.record
            if past != payload || record == nil { record = await app.saveRecord(id: record?.id, kind: .geofence, payload: payload); guard let record else { return }; draft.record = record }
            guard let record else { return }
            if modern {
                for (person, word) in [(me, "me"), (them, "them")] {
                    guard let rule = draft.rules[person], rule != saved[person] ?? PlaceRule() else { continue }
                    guard await care.send("place", rule.body.merging(["id": record.id, "person": word]) { a, _ in a }) else { return }
                }
                await care.refresh()
            }
            dismiss()
        }
    }
}

/// Coming, going, on which days, at what time, and a break for holidays.
struct RuleSection: View {
    let title: String
    /// Whose way it is about. nil: the own.
    let who: String?
    @Binding var rule: PlaceRule
    private var tomorrow: Date { Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now) }
    var body: some View {
        Section {
            Toggle(who.map { "Wenn \($0) ankommt" } ?? "Wenn du ankommst", isOn: $rule.enter).accessibilityIdentifier(who == nil ? "rule-own-enter" : "rule-enter")
            Toggle(who.map { "Wenn \($0) losgeht" } ?? "Wenn du losgehst", isOn: $rule.exit)
            if rule.on {
                days
                Toggle("Nur zu bestimmten Zeiten", isOn: Binding { rule.from != nil } set: { rule.from = $0 ? "08:00" : nil; rule.to = $0 ? "18:00" : nil })
                if rule.from != nil {
                    HStack { Text("Von"); clock(\.from); Spacer(); Text("bis"); clock(\.to) }
                }
                Toggle("Pause, zum Beispiel im Urlaub", isOn: Binding { pause != nil } set: { rule.pauseUntil = $0 ? Calendar.current.date(byAdding: .day, value: 7, to: tomorrow)?.rjISO8601 : nil })
                if let pause {
                    DatePicker("Letzter freier Tag", selection: Binding { pause.addingTimeInterval(-60) } set: { rule.pauseUntil = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: $0))?.rjISO8601 }, in: Date.now..., displayedComponents: .date)
                }
            }
        } header: { Text(title) } footer: { Text(rule.on ? rule.words() : "Keine Mitteilungen. Der Name steht trotzdem auf der Karte.") }
            .tint(LovePalette.pink).animation(.smooth(duration: 0.25), value: rule)
    }
    private var pause: Date? { rule.pauseUntil?.rjDate.flatMap { $0 > .now ? $0 : nil } }
    private var days: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("An diesen Tagen"); Spacer()
                Menu(rule.daysWords) { Button("Jeden Tag") { rule.days = Array(1...7) }; Button("Montag bis Freitag") { rule.days = Array(1...5) }; Button("Wochenende") { rule.days = [6, 7] } }.font(.subheadline)
            }
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { day in
                    let on = rule.days.contains(day)
                    Button { Haptics.selection(); if !on { rule.days = (rule.days + [day]).sorted() } else if rule.days.count > 1 { rule.days.removeAll { $0 == day } } } label: {
                        Text(PlaceRule.week[day - 1]).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 38).foregroundStyle(on ? .white : .primary).background(on ? AnyShapeStyle(LovePalette.pink.gradient) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }.padding(.vertical, 4)
    }
    private func clock(_ key: WritableKeyPath<PlaceRule, String?>) -> some View {
        DatePicker("", selection: Binding {
            let parts = (rule[keyPath: key] ?? "08:00").split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: parts.first ?? 8, minute: parts.last ?? 0, second: 0, of: .now) ?? .now
        } set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); rule[keyPath: key] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) }, displayedComponents: .hourAndMinute).labelsHidden()
    }
}

/// Looks for addresses and shops while somebody types.
@MainActor @Observable final class PlaceFinder {
    struct Hit: Identifiable, Equatable { let id: String, name: String, address: String, latitude: Double, longitude: Double }
    var words = ""
    private(set) var found: [Hit] = []
    private(set) var busy = false
    func look(near spot: CLLocationCoordinate2D?) async {
        let ask = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ask.count > 2 else { found = []; busy = false; return }
        busy = true
        try? await Task.sleep(for: .milliseconds(350)); guard !Task.isCancelled else { return }
        let request = MKLocalSearch.Request(); request.naturalLanguageQuery = ask; request.resultTypes = [.address, .pointOfInterest]
        if let spot { request.region = MKCoordinateRegion(center: spot, latitudinalMeters: 30_000, longitudinalMeters: 30_000) }
        let items = try? await MKLocalSearch(request: request).start().mapItems
        guard !Task.isCancelled else { return }
        busy = false
        found = (items ?? []).prefix(8).enumerated().map { index, item in
            let place = item.location.coordinate, address = item.address?.shortAddress ?? item.address?.fullAddress ?? ""
            return Hit(id: "\(index)\(place.latitude)", name: item.name ?? address, address: address, latitude: place.latitude, longitude: place.longitude)
        }
    }
}
