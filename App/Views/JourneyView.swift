import MapKit
import SwiftUI

/// Where you both were: places as circles with their accuracy, ways as lines, day by day.
struct JourneyView: View {
    @Environment(AppState.self) private var app
    var initialTrip: String?
    @State private var model = JourneyModel()
    @State private var position = MapCameraPosition.automatic
    @State private var selected: String?
    @State private var opened: Trip?
    @State private var showingSettings = false
    @State private var renaming: PlaceVisit?
    @State private var newName = ""
    @State private var picking = false
    /// The moment somebody pulled the strip to.
    @State private var moment: Date?
    @State private var power: [BatteryPoint] = []
    @State private var story: DayStory?

    private var people: [(id: String, name: String)] {
        [app.partner.map { ($0.id, $0.displayName) }, app.me.map { ($0.id, "Du") }].compactMap { $0 }
    }
    private var name: String { people.first { $0.id == model.person }?.name ?? "Schatzi" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                map
                now
                if let error = model.error { Label(error, systemImage: "wifi.exclamationmark").font(.footnote).foregroundStyle(.orange) }
                VStack(alignment: .leading, spacing: 18) { content }.id(model.day).transition(.opacity)
            }
            .padding(.horizontal, LoveMetrics.screenPadding).padding(.bottom, 28).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(LoveBackground())
        .chatReturn().navigationTitle("Unsere Wege").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Einstellen", systemImage: "gearshape") { showingSettings = true } } }
        .sheet(isPresented: $showingSettings) { JourneySettingsView(model: model) }
        .navigationDestination(item: $opened) { TripDetailView(trip: $0, name: name, person: model.person) { Task { await model.load(api: app.api) } } }
        .alert("Wie heißt dieser Ort?", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Speichern") { if let renaming { let name = newName.trimmingCharacters(in: .whitespaces); if !name.isEmpty { Task { await model.rename(renaming, to: name, api: app.api) } } }; renaming = nil }
            Button("Abbrechen", role: .cancel) { renaming = nil }
        } message: { Text("Der Name gilt für euch beide.") }
        .task {
            if model.person.isEmpty { model.person = people.first?.id ?? "" }
            await model.load(api: app.api); fit()
            Task { await loadMarks() }
            if let initialTrip {
                await find(initialTrip)
            }
            // A running trip keeps growing while you watch.
            while !Task.isCancelled {
                let live = model.isToday
                try? await Task.sleep(for: .seconds(model.journey?.trips.last?.open == true ? 10 : 45))
                guard live, !Task.isCancelled else { continue }
                // After midnight "today" is another day.
                if !model.isToday { model.go(.now) } else { await model.load(api: app.api) }
            }
        }
        .onChange(of: model.journey?.visits, initial: true) { _, _ in if model.journey != nil { build() } }.onChange(of: model.journey?.trips) { _, _ in if model.journey != nil { build() } }
        .onChange(of: model.person) { _, _ in story = nil; reload() }.onChange(of: model.day) { _, _ in story = nil; reload() }
        .refreshable { await model.load(api: app.api); fit() }
        .accessibilityIdentifier("journey")
    }
    private func build() {
        let day = model.day
        var items: [JourneyItem] = (model.journey?.visits ?? []).map(JourneyItem.visit) + (model.journey?.trips ?? []).filter { $0.open || $0.distance >= 150 }.map(JourneyItem.trip)
        items.sort { $0.date < $1.date }
        var next = DayStory(day: day, items: items); if story?.day == day { next.battery = power }
        let fresh = story?.day != day; story = next
        if fresh { power = []; moment = nil }
        Task {
            #if DEBUG
            if SurroundingsService.preview { power = BatteryHistory.Samples.lines(hours: 24, until: min(.now, next.end))[model.person] ?? []; story?.battery = power; return }
            #endif
            guard app.features?.batteryHistoryEnabled == true, let lines = try? await app.api.batteryLines(from: day, to: next.end), story?.day == day else { return }
            power = lines[model.person] ?? []; story?.battery = power
        }
    }
    private func follow(_ date: Date?) {
        guard let date, let spot = story?.spot(at: date) else { return }
        position = .camera(MapCamera(centerCoordinate: spot, distance: 2600))
    }
    private func reload() {
        selected = nil; moment = nil
        if model.journey != nil { build(); fit() }
        Task { await model.load(api: app.api); fit(); await loadMarks() }
    }
    private func loadMarks() async { await model.loadMarks(api: app.api, supported: app.features?.pulseEnabled == true) }
    /// A notification leads to one way. It may be from another day, and from either person.
    private func find(_ id: String) async {
        for person in [model.person] + people.map(\.id).filter({ $0 != model.person }) {
            var trip = person == model.person ? model.journey?.trips.first { $0.id == id } : nil
            if trip == nil { trip = try? await app.api.journey(user: person, from: .now.addingTimeInterval(-30 * 86_400), to: .now.addingTimeInterval(60)).trips.first { $0.id == id } }
            if let trip { model.look(at: person); model.go(trip.started); opened = trip; return }
        }
    }

    // MARK: The day

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.title).font(.loveDisplay(34, weight: .heavy)).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(model.day.formatted(.dateTime.day().month(.wide).year())).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).contentTransition(.numericText())
                }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                round("chevron.left", "Einen Tag zurück") { change { model.step(-1) } }
                round("chevron.right", "Einen Tag vor") { change { model.step(1) } }.disabled(model.isToday).opacity(model.isToday ? 0.35 : 1)
                round("calendar", "Kalender") { picking = true }.accessibilityIdentifier("journey-calendar")
                    .popover(isPresented: $picking) {
                        VStack(spacing: 4) {
                            DatePicker("Tag", selection: Binding(get: { model.day }, set: { day in picking = false; change { model.go(day) } }), in: ...Date.now, displayedComponents: .date)
                                .datePickerStyle(.graphical).labelsHidden().tint(LovePalette.pink)
                            if !model.isToday { Button("Heute") { picking = false; change { model.go(.now) } }.buttonStyle(.glassProminent).tint(LovePalette.pink) }
                        }.padding().frame(minWidth: 320, minHeight: 350).presentationCompactAdaptation(.popover)
                    }
            }
            days
        }.padding(.top, 4)
    }
    private func round(_ symbol: String, _ words: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 42, height: 42).contentShape(Circle()) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: Circle()).accessibilityLabel(words)
    }
    private func change(_ step: () -> Void) { Haptics.selection(); withAnimation(.smooth(duration: 0.35)) { step() } }
    /// The last weeks as small pillars: the higher, the further the way.
    private var days: some View {
        let row = model.row, most = max(5000, row.compactMap { model.marks[$0]?.meters }.max() ?? 0)
        return ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 6) { ForEach(row, id: \.self) { date in pill(date, most: most).id(date) } }.padding(.horizontal, LoveMetrics.screenPadding)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -LoveMetrics.screenPadding)
            .onAppear { reader.scrollTo(model.day, anchor: .center) }
            .onChange(of: model.day) { _, day in Task { @MainActor in withAnimation(.smooth(duration: 0.35)) { reader.scrollTo(day, anchor: .center) } } }
        }
    }
    private func pill(_ date: Date, most: Double) -> some View {
        let chosen = date == model.day, mark = model.marks[date], share = min(1, (mark?.meters ?? 0) / most)
        let label = date.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (mark.map { $0.meters > 0 ? ", " + JourneyText.distance($0.meters) : "" } ?? "")
        return Button { change { model.go(date) } } label: {
            VStack(spacing: 4) {
                Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).opacity(0.7)
                Text(date.formatted(.dateTime.day())).font(.system(.body, design: .rounded, weight: .bold)).monospacedDigit()
                ZStack(alignment: .bottom) {
                    Capsule().fill(.primary.opacity(0.07)).frame(width: 5, height: 22)
                    if share > 0 { Capsule().fill(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(LovePalette.heart)).frame(width: 5, height: max(5, 22 * share.squareRoot())) }
                }
            }
            .foregroundStyle(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).frame(width: 42).padding(.vertical, 9)
            .background { if chosen { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LovePalette.heart) } else if Calendar.current.isDateInToday(date) { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LovePalette.pink.opacity(0.5), lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xLarge).accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    @ViewBuilder private var content: some View {
        if model.journey?.shared == false {
            ContentUnavailableView("Zeitachse pausiert", systemImage: "pause.circle", description: Text(model.person == app.me?.id ? "Du zeichnest deine Wege gerade nicht auf." : "\(name) zeichnet die eigenen Wege gerade nicht auf."))
        } else if model.items.isEmpty, model.journey != nil {
            ContentUnavailableView("Nichts aufgezeichnet", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath", description: Text(model.isToday ? "Orte und Fahrten erscheinen hier von selbst, sobald der Standort geteilt wird." : "An diesem Tag gibt es keine Orte und Wege."))
        } else if !model.items.isEmpty {
            summary
            if let story, story.day == model.day, !story.stretches.isEmpty || !story.battery.isEmpty { DayStrip(story: story, name: name) { date in moment = date; follow(date) } }
            VStack(alignment: .leading, spacing: 0) {
                HStack { Text("Der Tag im Einzelnen").font(.title3.weight(.bold)); Spacer(minLength: 6) }.padding(.bottom, 12)
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in row(item, first: index == 0, last: index == model.items.count - 1) }
            }.loveCard()
        }
    }

    private var map: some View {
        Map(position: $position, selection: $selected) {
            ForEach(model.places) { place in
                MapCircle(center: place.coordinate, radius: max(35, min(place.accuracy, 600)))
                    .foregroundStyle(LovePalette.pink.opacity(0.14)).stroke(LovePalette.pink.opacity(0.65), lineWidth: 1.5)
                Annotation(place.name ?? "", coordinate: place.coordinate) { marker(place) }.tag(place.id)
            }
            ForEach((model.journey?.trips ?? []).filter { $0.open || $0.distance >= 150 }) { trip in
                MapPolyline(coordinates: trip.line).stroke(TripStyle.tint(trip).opacity(selected == nil || selected == trip.id ? 0.95 : 0.3), style: StrokeStyle(lineWidth: selected == trip.id ? 7 : 5, lineCap: .round, lineJoin: .round, dash: trip.mode == "walk" ? [1, 8] : []))
            }
            if let moment, let spot = story?.spot(at: moment) { Annotation("", coordinate: spot) { PartnerAvatar(name: name, size: 40, mine: model.person == app.me?.id).overlay { Circle().strokeBorder(.white, lineWidth: 3) }.shadow(color: .black.opacity(0.3), radius: 4, y: 2) } }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapScaleView() }
        .containerRelativeFrame(.vertical) { height, _ in max(330, height * 0.5) }.clipShape(RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button { fit() } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass").frame(width: 40, height: 40) }.glassEffect(.regular.interactive(), in: Circle()).padding(12).accessibilityLabel("Alles zeigen")
        }
        .overlay(alignment: .bottom) { faces.padding(12) }
        .overlay(alignment: .topLeading) {
            if model.loading, model.journey == nil { ProgressView().padding(12).glassEffect(.regular, in: Circle()).padding(12) }
            else if model.isToday, model.person != app.me?.id, app.partner?.presence?.locationTimestamp != nil { StandLine(part: .location) { await model.load(api: app.api) }.background(.regularMaterial, in: Capsule()).padding(12) }
        }
    }
    private func marker(_ place: JourneyPlace) -> some View {
        let size: CGFloat = place.current ? 34 : min(32, 18 + CGFloat(place.count) * 2)
        return ZStack {
            Circle().fill(place.current ? AnyShapeStyle(LovePalette.heart) : AnyShapeStyle(LovePalette.pink)).overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            if place.current { Image(systemName: "heart.fill").font(.caption).foregroundStyle(.white) }
            else if place.count > 1 { Text("\(place.count)").font(.caption2.bold()).foregroundStyle(.white) }
        }.frame(width: size, height: size).shadow(color: .black.opacity(0.25), radius: 3, y: 2)
            .accessibilityLabel((place.name ?? "Ort") + ", \(place.count)-mal, " + JourneyText.duration(place.seconds))
    }
    private func fit() {
        let trips = (model.journey?.trips ?? []).flatMap(\.line), points = model.places.map(\.coordinate) + trips
        guard let first = points.first else { position = .automatic; return }
        var rect = MKMapRect(origin: MKMapPoint(first), size: MKMapSize(width: 0, height: 0))
        for point in points { rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0))) }
        let least = MKMapPointsPerMeterAtLatitude(first.latitude) * 700
        rect = rect.insetBy(dx: -max(rect.width * 0.14, (least - rect.width) / 2), dy: -max(rect.height * 0.14, (least - rect.height) / 2))
        withAnimation(.smooth(duration: 0.6)) { position = .rect(rect) }
    }

    /// Whose ways: the two pictures, right on the map.
    private var faces: some View {
        HStack(spacing: 4) {
            ForEach(people, id: \.id) { person in
                let chosen = model.person == person.id
                Button { Haptics.selection(); withAnimation(.smooth(duration: 0.3)) { model.look(at: person.id) } } label: {
                    HStack(spacing: 8) { PartnerAvatar(name: person.name, size: 28, mine: person.id == app.me?.id); Text(person.name).font(.subheadline.weight(.semibold)).lineLimit(1) }
                        .foregroundStyle(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 6).background { if chosen { Capsule().fill(LovePalette.heart) } }.contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier("journey-person-" + (person.id == app.me?.id ? "me" : "partner"))
            }
        }.padding(4).glassEffect(.regular, in: Capsule())
    }
    /// The way that is going on right now, above everything else.
    @ViewBuilder private var now: some View {
        if let trip = model.journey?.trips.last(where: \.open), trip.distance >= 150 {
            Button { opened = trip } label: {
                HStack(spacing: 14) {
                    Image(systemName: trip.symbol).font(.title2.weight(.bold)).symbolEffect(.pulse).frame(width: 52, height: 52).background(.white.opacity(0.22), in: Circle())
                    VStack(alignment: .leading, spacing: 2) { Text("Gerade unterwegs").font(.caption.weight(.heavy)).textCase(.uppercase).opacity(0.85); Text(trip.title).font(.title3.weight(.bold)); Text(JourneyText.distance(trip.distance) + " · " + JourneyText.duration(trip.duration)).font(.subheadline.weight(.medium)).monospacedDigit().contentTransition(.numericText()) }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).opacity(0.7)
                }.foregroundStyle(.white).padding(16).background(LinearGradient(colors: [TripStyle.tint(trip), LovePalette.violet], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
            }.buttonStyle(.lovePress).accessibilityElement(children: .combine)
        }
    }
    /// The day from midnight to midnight as one coloured band: at a place, on the road, on foot.
    private func band(_ day: Date, _ items: [JourneyItem]) -> some View {
        VStack(spacing: 4) {
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    ForEach(items) { item in
                        let span = Self.share(item, day)
                        Rectangle().fill(Self.tint(item)).frame(width: max(2, area.size.width * (span.upperBound - span.lowerBound))).offset(x: area.size.width * span.lowerBound)
                    }
                }.clipShape(Capsule())
            }.frame(height: 10)
            HStack { ForEach([0, 6, 12, 18, 24], id: \.self) { hour in Text("\(hour)"); if hour < 24 { Spacer() } } }.font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary).monospacedDigit()
        }.accessibilityHidden(true)
    }
    private static func share(_ item: JourneyItem, _ day: Date) -> ClosedRange<Double> {
        let (from, to): (Date, Date)
        switch item { case .visit(let visit): (from, to) = (visit.arrived, visit.departed); case .trip(let trip): (from, to) = (trip.started, trip.ended) }
        let a = min(1, max(0, from.timeIntervalSince(day) / 86_400)), b = min(1, max(0, to.timeIntervalSince(day) / 86_400))
        return a...max(a, b)
    }
    private static func tint(_ item: JourneyItem) -> Color { if case .trip(let trip) = item { return TripStyle.tint(trip) }; return LovePalette.pink.opacity(0.45) }

    private var summary: some View {
        let trips = model.journey?.trips.filter { $0.open || $0.distance >= 150 } ?? []
        let whole = trips.reduce(0.0) { $0 + $1.distance }, road = trips.reduce(0.0) { $0 + clipped($1.started, $1.open ? .now : $1.ended) }
        let driven = trips.filter { $0.mode == "car" }, walked = trips.filter { $0.mode == "walk" || $0.mode == "run" }, cycled = trips.filter { $0.mode == "bike" }
        let meters: ([Trip]) -> Double = { list in list.reduce(0.0) { $0 + $1.distance } }
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(JourneyText.distance(whole)).font(.system(size: 40, weight: .heavy, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text(whole < 1 ? "Den ganzen Tag an einem Ort" : JourneyText.duration(road) + " unterwegs").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) { Text("\(model.places.count)").font(.system(.title, design: .rounded, weight: .heavy)).monospacedDigit(); Text(model.places.count == 1 ? "Ort" : "Orte").font(.subheadline).foregroundStyle(.secondary) }
            }
            band(model.day, model.items)
            if !trips.isEmpty {
                HStack(spacing: 8) {
                    if !driven.isEmpty { stat(driven.contains { $0.kind != "car" } ? "Gefahren" : "Auto", meters(driven), "car.fill", LovePalette.blue) }
                    if !walked.isEmpty { stat("Zu Fuß", meters(walked), "figure.walk", LovePalette.cyan) }
                    if !cycled.isEmpty { stat("Fahrrad", meters(cycled), "bicycle", LovePalette.violet) }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
    /// Only the part that belongs to this day.
    private func clipped(_ from: Date, _ to: Date) -> TimeInterval { max(0, min(to, model.end).timeIntervalSince(max(from, model.day))) }
    private func stat(_ title: String, _ value: Double, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.white).font(.footnote.weight(.bold)).frame(width: 30, height: 30).background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 0) { Text(JourneyText.distance(value)).font(.system(.subheadline, design: .rounded, weight: .bold)).monospacedDigit(); Text(title).font(.caption2).foregroundStyle(.secondary) }.lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }.padding(9).frame(maxWidth: .infinity).background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).accessibilityElement(children: .combine)
    }
    /// A stay from yesterday evening begins with this day, one until tomorrow ends with it.
    private func hours(_ visit: PlaceVisit) -> String {
        let from = visit.arrived < model.day ? "Seit Mitternacht" : JourneyText.time(visit.arrived), ongoing = visit.open && model.isToday
        let to = ongoing ? "jetzt" : visit.departed >= model.end || visit.open ? "Mitternacht" : JourneyText.time(visit.departed)
        if visit.arrived < model.day, to == "Mitternacht" { return "Den ganzen Tag" }
        return (visit.arrived < model.day ? (ongoing ? from : "Bis " + to) : from + " – " + to) + " · " + JourneyText.duration(clipped(visit.arrived, visit.open ? .now : visit.departed))
    }

    private func row(_ item: JourneyItem, first: Bool, last: Bool) -> some View {
        Button { tap(item) } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 0) {
                    line(item, hidden: first).frame(height: 10)
                    icon(item)
                    line(item, hidden: last).frame(maxHeight: .infinity)
                }.frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    switch item {
                    case .visit(let visit):
                        Text(visit.name ?? "Unbenannter Ort").font(.subheadline.weight(.semibold))
                        Text(hours(visit)).font(.caption).foregroundStyle(.secondary)
                        Text("Genau auf ca. \(Int(visit.accuracy)) m").font(.caption2).foregroundStyle(.tertiary)
                    case .trip(let trip):
                        HStack(spacing: 6) { Text(trip.title).font(.subheadline.weight(.semibold)); if trip.open { Text("LIVE").font(.caption2.weight(.heavy)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2).background(.green, in: Capsule()) } }
                        Text(JourneyText.distance(trip.distance) + " · " + JourneyText.duration(trip.duration) + (trip.mode == "car" && trip.maxSpeed > 3 ? " · bis " + JourneyText.speed(trip.maxSpeed) : "")).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.top, 10).padding(.bottom, 14)
                Spacer(minLength: 0)
                if case .trip = item { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 18) }
            }.contentShape(Rectangle()).frame(minHeight: 58)
        }
        .buttonStyle(.plain)
        .contextMenu { if case .visit(let visit) = item { Button("Ort benennen", systemImage: "pencil") { newName = visit.name ?? ""; renaming = visit } } }
        .accessibilityElement(children: .combine)
    }
    private func line(_ item: JourneyItem, hidden: Bool) -> some View {
        Rectangle().fill(hidden ? Color.clear : { if case .trip(let trip) = item { return TripStyle.tint(trip).opacity(0.7) }; return LovePalette.pink.opacity(0.28) }()).frame(width: 3)
    }
    private func icon(_ item: JourneyItem) -> some View {
        Group {
            switch item {
            case .visit(let visit): Circle().fill(LovePalette.pink).frame(width: 16, height: 16).overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }.background { if visit.open { Circle().fill(LovePalette.pink.opacity(0.25)).frame(width: 28, height: 28) } }
            case .trip(let trip): Image(systemName: trip.symbol).font(.caption.weight(.bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(TripStyle.tint(trip), in: Circle())
            }
        }.frame(width: 30, height: 28)
    }
    private func tap(_ item: JourneyItem) {
        Haptics.selection()
        switch item {
        case .visit(let visit): withAnimation(.smooth(duration: 0.6)) { position = .camera(MapCamera(centerCoordinate: visit.coordinate, distance: max(900, visit.accuracy * 7))) }
        case .trip(let trip): opened = trip
        }
    }
}
enum TripStyle { static func tint(_ trip: Trip) -> Color { trip.mode == "car" ? trip.kind == "bus" ? .teal : trip.kind == "tram" ? .green : trip.kind == "train" ? .indigo : LovePalette.blue : trip.mode == "bike" ? LovePalette.violet : LovePalette.cyan } }

/// One way with everything that was measured. A running one follows live.
struct TripDetailView: View {
    @Environment(AppState.self) private var app
    @State var trip: Trip
    let name: String
    var person = ""
    var changed: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var position = MapCameraPosition.automatic
    @State private var asking = false
    @State private var working = false
    @State private var problem: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Map(position: $position) {
                    if trip.mode == "car", trip.track.contains(where: { ($0.speed ?? 0) > 0 }) {
                        ForEach(Array(zip(trip.track, trip.track.dropFirst()).enumerated()), id: \.offset) { _, pair in
                            MapPolyline(coordinates: [pair.0.coordinate, pair.1.coordinate]).stroke(speedColor(pair.1.speed ?? pair.0.speed ?? 0), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        }
                    } else { MapPolyline(coordinates: trip.line).stroke(TripStyle.tint(trip), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)) }
                    Annotation(trip.startName ?? "Start", coordinate: trip.start) { dot("flag.fill", LovePalette.cyan) }
                    if let last = trip.track.last { Annotation(trip.open ? name : trip.endName ?? "Ziel", coordinate: trip.open ? last.coordinate : trip.end) { if trip.open { PartnerAvatar(name: name, size: 38) } else { dot("flag.checkered", LovePalette.pink) } } }
                }
                .mapStyle(.standard(elevation: .realistic)).frame(height: 380).clipShape(RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
                HStack(spacing: 12) {
                    LoveIcon(symbol: trip.symbol, tint: TripStyle.tint(trip), size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(trip.open ? trip.mode == "car" ? "\(name) \(riding)" : "\(name) ist gerade unterwegs" : trip.title).font(.title3.bold())
                        Text(trip.started.formatted(.dateTime.weekday(.wide).day().month(.wide)) + ", " + JourneyText.time(trip.started) + (trip.open ? " – jetzt" : " – " + JourneyText.time(trip.ended))).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if mine, trip.open { ending }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    LoveMetric(title: "Strecke", value: JourneyText.distance(trip.distance), symbol: "road.lanes", tint: LovePalette.blue)
                    LoveMetric(title: "Dauer", value: JourneyText.duration(trip.duration), symbol: "clock.fill", tint: LovePalette.violet)
                    if trip.mode != "walk" {
                        LoveMetric(title: "Im Schnitt", value: JourneyText.speed(trip.averageSpeed), symbol: "gauge.with.dots.needle.33percent", tint: LovePalette.cyan)
                        LoveMetric(title: "Höchstens", value: JourneyText.speed(trip.maxSpeed), symbol: "gauge.with.dots.needle.67percent", tint: LovePalette.coral)
                    }
                    if let words = trip.flowWords, let stood = trip.stood {
                        LoveMetric(title: "Verkehr", value: words, symbol: trip.flow == "good" ? "checkmark.circle.fill" : "car.2.fill", tint: trip.flow == "good" ? .green : .orange)
                        LoveMetric(title: "Gestanden", value: stood < 60 ? "Kaum" : JourneyText.duration(TimeInterval(stood)), symbol: "pause.circle.fill", tint: LovePalette.pink)
                    }
                }
                publicWay
                if person == app.me?.id, trip.mode == "car", app.features?.rideEnabled == true { correction }
                VStack(alignment: .leading, spacing: 14) {
                    stop("Losgefahren", trip.startName, trip.started, "flag.fill", LovePalette.cyan)
                    Divider()
                    if trip.open { Label("Noch unterwegs. Die Karte läuft mit.", systemImage: "dot.radiowaves.left.and.right").font(.subheadline).foregroundStyle(.green) }
                    else { stop("Angekommen", trip.endName, trip.ended, "flag.checkered", LovePalette.pink) }
                }.loveCard()
                if mine, !trip.open { ending }
                Text("Die Geschwindigkeit misst das iPhone. Sie kann kurz abweichen.").font(.caption).foregroundStyle(.secondary)
            }.padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle(trip.title).navigationBarTitleDisplayMode(.inline)
        .task {
            guard trip.open, !person.isEmpty else { return }
            // While you watch, the other iPhone measures as finely as in the live view.
            var renew = Date.distantPast
            while !Task.isCancelled, trip.open {
                if renew < .now, person != app.me?.id { _ = try? await app.api.liveLocation(true); renew = .now.addingTimeInterval(240) }
                if let next = try? await app.api.journey(user: person, from: trip.started.addingTimeInterval(-60), to: .now.addingTimeInterval(60)).trips.first(where: { $0.id == trip.id }) { withAnimation(.smooth) { trip = next } }
                try? await Task.sleep(for: .seconds(6))
            }
            if person != app.me?.id { _ = try? await app.api.liveLocation(false) }
        }
    }
    /// Only whoever was there can say that it was none.
    private var mine: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview-trip") { return true }
        #endif
        return !person.isEmpty && person == app.me?.id && app.features?.rideFinishEnabled == true
    }
    private var moving: Bool { trip.mode == "car" }
    private var ending: some View {
        VStack(alignment: .leading, spacing: 12) {
            if trip.open {
                Text(moving ? "Fährst du gar nicht mehr?" : "Bist du nicht mehr unterwegs?").font(.subheadline.weight(.semibold))
                Button { finish(keep: true) } label: { Label("Beenden und speichern", systemImage: "flag.checkered").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.borderedProminent).tint(LovePalette.pink).accessibilityIdentifier("trip-end")
            }
            Button(role: .destructive) { asking = true } label: { Label(trip.open ? "War ein Fehler, verwerfen" : moving ? "Ich bin gar nicht gefahren" : "Diesen Weg entfernen", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 30) }.buttonStyle(.bordered).accessibilityIdentifier("trip-discard")
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
        }
        .disabled(working).frame(maxWidth: .infinity, alignment: .leading).loveCard()
        .confirmationDialog(moving ? "Diese Fahrt verwerfen?" : "Diesen Weg verwerfen?", isPresented: $asking, titleVisibility: .visible) {
            Button("Verwerfen", role: .destructive) { finish(keep: false) }
            Button("Behalten", role: .cancel) {}
        } message: { Text("Strecke und Karte verschwinden bei euch beiden. Das lässt sich nicht rückgängig machen.") }
    }
    private func finish(keep: Bool) {
        working = true; problem = nil; let running = trip.open
        Task {
            defer { working = false }
            do {
                try await app.api.finishTrip(trip.id, keep: keep)
                if running { RideSense.shared.finish(); await DriveActivityService.shared.update(nil) }
                Haptics.success()
                if keep, let next = try? await app.api.journey(user: person, from: trip.started.addingTimeInterval(-60), to: .now.addingTimeInterval(60)).trips.first(where: { $0.id == trip.id }) { withAnimation(.smooth) { trip = next } }
                changed(); if !keep { dismiss() }
            } catch { problem = error.localizedDescription }
        }
    }
    private var riding: String { var ride = PresencePayload.Ride(); ride.vehicle = trip.kind; ride.line = trip.line_; return name == "Du" ? ride.ownWords : ride.words }
    /// What the timetable knew: line, direction, stop and platform.
    @ViewBuilder private var publicWay: some View {
        if trip.kind != "car", trip.line_ != nil || trip.stop != nil {
            VStack(alignment: .leading, spacing: 10) {
                if let line = trip.line_ { Label(PresencePayload.Ride.title(trip.kind) + " " + line + (trip.destination.map { " Richtung " + $0 } ?? ""), systemImage: trip.symbol).font(.subheadline.weight(.semibold)) }
                if let stop = trip.stop { Label("Eingestiegen: " + stop + (trip.platform.map { (trip.kind == "train" ? ", Gleis " : ", Steig ") + $0 } ?? ""), systemImage: "arrow.up.right.circle").font(.footnote) }
                if !trip.open, let stop = trip.lastStop { Label("Ausgestiegen: " + stop, systemImage: "arrow.down.right.circle").font(.footnote) }
                if trip.source != "user" { Text("Abgeglichen mit dem Fahrplan des VRR. Das ist noch ein Versuch und kann daneben liegen.").font(.caption).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
        }
    }
    private var correction: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(trip.maybe.map { "Vielleicht war es \($0 == "bus" ? "der Bus" : $0 == "tram" ? "die Bahn" : "der Zug"). Womit bist du gefahren?" } ?? "Womit bist du gefahren?").font(.subheadline.weight(.semibold))
            Picker("Womit bist du gefahren?", selection: Binding { trip.kind } set: { correct($0) }) { ForEach(["car", "bus", "tram", "train"], id: \.self) { Text(PresencePayload.Ride.title($0)).tag($0) } }.pickerStyle(.segmented).accessibilityIdentifier("trip-vehicle")
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
    private func correct(_ vehicle: String) {
        let old = trip; Haptics.selection(); withAnimation(.smooth) { trip.vehicle = vehicle; trip.source = "user"; trip.maybe = nil }
        Task { do { try await app.api.correctTrip(trip.id, vehicle: vehicle) } catch { withAnimation { trip = old } } }
    }
    private func stop(_ title: String, _ place: String?, _ date: Date, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) { Text(place ?? "Unbenannter Ort").font(.subheadline.weight(.semibold)); Text(title).font(.caption).foregroundStyle(.secondary) }
            Spacer(); Text(JourneyText.time(date)).font(.subheadline.monospacedDigit())
        }.accessibilityElement(children: .combine)
    }
    private func dot(_ symbol: String, _ tint: Color) -> some View { Image(systemName: symbol).font(.caption.bold()).foregroundStyle(.white).frame(width: 30, height: 30).background(tint, in: Circle()).overlay { Circle().strokeBorder(.white, lineWidth: 2) }.shadow(radius: 3, y: 2) }
    private func speedColor(_ value: Double) -> Color { let kmh = value * 3.6; return kmh < 30 ? LovePalette.cyan : kmh < 70 ? LovePalette.blue : kmh < 110 ? LovePalette.violet : LovePalette.pink }
}

struct JourneySettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: JourneyModel
    @State private var deleting = false
    private func on(_ path: WritableKeyPath<JourneySettings, Bool?>) -> Binding<Bool> { Binding { model.settings[keyPath: path] ?? true } set: { model.settings[keyPath: path] = $0 } }
    @ViewBuilder private var rides: some View {
        Section { Toggle("Live-Aktivität beim Fahren", isOn: on(\.driveActivity)) } footer: { Text("Startet von selbst, sobald du fährst, auch wenn RJ Love zu ist. Auf dem Sperrbildschirm und in der Dynamic Island siehst du Dauer, Strecke und Tempo.") }
        Section {
            Toggle("Bus und Bahn erkennen", isOn: on(\.transit))
            if model.settings.transit != false { Toggle("Nach der Fahrt kurz nachfragen", isOn: on(\.tripCheck)) }
        } header: { Text("Versuch") } footer: { Text("Euer Server vergleicht deine Fahrt mit dem Fahrplan des VRR. Dorthin gehen nur eine auf etwa 100 Meter gerundete Haltestellensuche und die Uhrzeit, nie dein Name. Nach der Fahrt kannst du es in der Mitteilung oder hier in der Zeitachse ändern.") }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { Toggle("Meine Wege aufzeichnen", isOn: $model.settings.enabled) } footer: { Text("Ihr seht gegenseitig besuchte Orte und Fahrten. Aufgezeichnet wird nur, solange du deinen Standort teilst. Ausgeschaltet sieht \(app.partner?.displayName ?? "Schatzi") auch deine bisherigen Wege nicht mehr.") }
                Section { Toggle("Fahrten von \(app.partner?.displayName ?? "Schatzi") melden", isOn: $model.settings.driveAlerts) } footer: { Text("Du bekommst eine Mitteilung, sobald eine Autofahrt sicher erkannt ist, und nach dem Ankommen mit Strecke, Dauer und Verkehr.") }
                if app.features?.rideEnabled == true { rides }
                Section { Picker("Aufbewahren", selection: $model.settings.retentionDays) { ForEach([7, 30, 90, 180, 365, 730], id: \.self) { Text($0 == 7 ? "7 Tage" : $0 == 30 ? "1 Monat" : $0 == 365 ? "1 Jahr" : $0 == 730 ? "2 Jahre" : "\($0 / 30) Monate").tag($0) } } } footer: { Text("Ältere eigene Wege löscht euer Server von selbst.") }
                Section { Button("Alle meine Wege löschen", role: .destructive) { deleting = true } }
                Section("So bleibt der Akku voll") { Text("In Ruhe nutzt RJ Love nur WLAN und Funkmasten. Erst wenn der Bewegungssensor merkt, dass du losgehst oder losfährst, wird genau gemessen.").font(.footnote).foregroundStyle(.secondary) }
            }
            .lovePage().navigationTitle("Zeitachse").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .onChange(of: model.settings) { old, new in if old != new { Task { await model.save(api: app.api) } } }
            .confirmationDialog("Alle eigenen Orte und Fahrten löschen?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Endgültig löschen", role: .destructive) { Task { TrackLog.shared.clear(); try? await app.api.deleteJourney(); await model.load(api: app.api) } }
                Button("Behalten", role: .cancel) {}
            } message: { Text("Das lässt sich nicht rückgängig machen.") }
        }
    }
}

