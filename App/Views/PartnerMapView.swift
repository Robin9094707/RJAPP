import CoreLocation
import MapKit
import SwiftUI

struct PartnerMapView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.grown) private var grown
    @State private var refreshing=false
    @State private var liveTask:Task<Void,Never>?
    @State private var live=false
    /// True once the other iPhone really answered.
    @State private var liveArrived=false
    @State private var liveError:String?
    @State private var locateTask:Task<Void,Never>?
    @State private var locateNote:String?
    @State private var canNudge=false
    @State private var liveSince=Date.now
    private var partnerName:String {appState.partner?.displayName ?? "Schatzi"}
    @State private var geocodeTask:Task<Void,Never>?
    @State private var position: MapCameraPosition = .automatic
    @State private var address = "Standort wird aufgelöst …"
    @State private var showingPlaceEditor = false
    @State private var showingPlaces = false

    @State private var care = CareCenter.shared
    @State private var addingAlert = false
    @State private var showingDetails = false
    @State private var sendingTrip = false
    @State private var level = PanelLevel.middle
    @State private var arrived = false
    @State private var satellite = false
    @State private var track: [CLLocationCoordinate2D] = []
    @State private var placeName: String?
    @State private var walkMinutes: Double?
    @State private var asking = false
    private var ride: PresencePayload.Ride? { appState.partner?.presence?.ride }

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .bottom) {
                map(bottom: level.height(area.size.height)).ignoresSafeArea()
                    .overlay { if grown == .map, !satellite, let spot = partnerCoordinate { StillMapVeil(latitude: spot.latitude, longitude: spot.longitude) } }
                MapPanel(level: $level, room: area.size.height) { panelHead } content: { panelBody }
                    .offset(y: arrived ? 0 : area.size.height * 0.6)
            }
            .overlay(alignment: .topTrailing) { mapButtons.padding(.trailing, 14).padding(.top, 10).opacity(level == .high ? 0 : 1) }
        }
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar).chatReturn()
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Mitteilungen", systemImage: "bell.badge") { appState.open(.care) }.accessibilityIdentifier("map-care") } }
        .sheet(isPresented: $showingPlaceEditor) { GeofenceEditorView(initialCoordinate: partnerCoordinate) }
        .sheet(isPresented: $showingPlaces) { GeofenceListView() }
        .sheet(isPresented: $addingAlert) { PlaceAlertSheet() }
        .sheet(isPresented: $showingDetails, onDismiss: { withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { centerOnPartner() } }) {
            PlaceDetails(place: placeName, address: address, coordinate: partnerCoordinate, accuracy: partnerAccuracy, distance: distance, minutes: walkMinutes, route: openRoute)
        }
        .sheet(isPresented: $sendingTrip) { CompanionSheet() }
        .modifier(CareProblem())
        .task { await arrive() }
        .task { await care.refresh() }
        .task(id: ride?.tripID) { await followTrack() }
        .onAppear { resolveAddress() }
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--lab-watch") { try? await Task.sleep(for: .seconds(1)); locateNote = asking("watch"); refreshing = true } }
        #endif
        .onChange(of: appState.partner?.presence?.locationTimestamp) { _, _ in resolveAddress(); if ride != nil, let spot = partnerCoordinate, !track.isEmpty { track.append(spot) } }
        .onChange(of: appState.partner?.presence?.locationSharing) { _,_ in resolveAddress() }
        .onDisappear {geocodeTask?.cancel();locateTask?.cancel();stopLive()}
        .onChange(of:partnerCoordinate.map{[$0.latitude,$0.longitude]}) {_,_ in if live || ride != nil {withAnimation(reduceMotion ? nil:.smooth(duration:0.9)){centerOnPartner()}}}
        .accessibilityIdentifier("partner-map")
    }

    /// From high above the town down to the person, while the card rises from below.
    private func arrive() async {
        guard !arrived else { return }
        if grown == .map, let spot = partnerCoordinate {
            // Out of the card: the same piece of the world, then a little closer. No flight from high above.
            position = .region(MKCoordinateRegion(center: spot, latitudinalMeters: 900, longitudinalMeters: 900))
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 380))
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.9)) { centerOnPartner() }
        } else if let spot = partnerCoordinate, !reduceMotion {
            position = .camera(MapCamera(centerCoordinate: spot, distance: 26_000, heading: 0, pitch: 0))
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.smooth(duration: 1.25)) { centerOnPartner() }
        } else { centerOnPartner() }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.2)) { arrived = true }
    }
    private func map(bottom: CGFloat) -> some View {
        Map(position: $position) {
            UserAnnotation()
            if track.count > 1 {
                MapPolyline(coordinates: track).stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)).mapOverlayLevel(level: .aboveLabels)
                MapPolyline(coordinates: track).stroke(LovePalette.blue, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)).mapOverlayLevel(level: .aboveLabels)
            }
            if let trip = care.theirsOnTheWay ?? care.mineOnTheWay, trip.toPartner != true {
                Marker(trip.name ?? "Ziel", systemImage: "flag.checkered", coordinate: .init(latitude: trip.latitude, longitude: trip.longitude)).tint(LovePalette.pink)
            }
            if let coordinate = partnerCoordinate {
                if let accuracy = partnerAccuracy {
                    // Above the labels, otherwise the 3D houses hide it.
                    MapCircle(center: coordinate, radius: accuracy).foregroundStyle(LovePalette.blue.opacity(0.18)).stroke(LovePalette.blue.opacity(0.7), lineWidth: 1.5).mapOverlayLevel(level: .aboveLabels)
                }
                Annotation(partnerName, coordinate: coordinate, anchor: .bottom) { pin }.annotationTitles(.hidden)
            }
            ForEach(appState.geofences) { record in
                if let latitude = record.payload.latitude, let longitude = record.payload.longitude {
                    MapCircle(center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude), radius: record.payload.radius ?? 100).foregroundStyle(LovePalette.cyan.opacity(0.12)).stroke(LovePalette.cyan.opacity(0.65), lineWidth: 2)
                }
            }
            ForEach(care.state.alerts.filter(\.arriving)) { alert in
                MapCircle(center: .init(latitude: alert.latitude, longitude: alert.longitude), radius: alert.radius).foregroundStyle(LovePalette.coral.opacity(0.12)).stroke(LovePalette.coral.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
            }
        }
        .safeAreaPadding(.bottom, min(bottom, 420))
        .mapStyle(satellite ? .hybrid(elevation: .realistic) : .standard(elevation: track.count > 1 ? .flat : .realistic))
        .mapControls { MapCompass() }
    }
    private var pin: some View {
        VStack(spacing: -2) {
            ZStack {
                VoiceRings(active: live || ride != nil, level: 0.3, tint: ride != nil ? LovePalette.blue : LovePalette.pink, size: 62)
                PartnerAvatar(name: partnerName, size: 56).overlay { Circle().strokeBorder(.white, lineWidth: 3.5) }.shadow(color: .black.opacity(0.3), radius: 6, y: 3)
                    .overlay(alignment: .topTrailing) { if let ride { RideGlyph(ride: ride, size: 12).foregroundStyle(.white).padding(6).background(LovePalette.blue, in: Capsule()).offset(x: 10, y: -4) } }
            }
            Image(systemName: "triangle.fill").font(.system(size: 13)).foregroundStyle(.white).rotationEffect(.degrees(180)).shadow(color: .black.opacity(0.2), radius: 2, y: 2)
        }.scaleEffect(arrived || grown == .map ? 1 : 0.2, anchor: .bottom).onTapGesture { showDetails() }
            .accessibilityElement(children: .ignore).accessibilityLabel("Standort von \(partnerName)").accessibilityHint("Zeigt mehr Details").accessibilityAddTraits(.isButton).accessibilityAction { showDetails() }.accessibilityIdentifier("map-pin")
    }
    private var mapButtons: some View {
        VStack(spacing: 0) {
            button(satellite ? "map" : "globe.europe.africa.fill", satellite ? "Karte" : "Satellit") { satellite.toggle() }
            Divider().frame(width: 28)
            button("scope", "Auf \(partnerName) zentrieren") { withAnimation(.smooth(duration: 0.7)) { centerOnPartner() } }.disabled(partnerCoordinate == nil)
            Divider().frame(width: 28)
            button("person.2.fill", "Euch beide zeigen") { showBoth() }.disabled(partnerCoordinate == nil || appState.location.lastLocation == nil)
        }.glassEffect(.regular.interactive(), in: Capsule())
    }
    private func button(_ symbol: String, _ title: String, act: @escaping () -> Void) -> some View { Button { Haptics.selection(); act() } label: { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 46, height: 46).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(title) }
    private func showBoth() {
        guard let a = partnerCoordinate, let b = appState.location.lastLocation?.coordinate else { return }
        let first = MKMapPoint(a), second = MKMapPoint(b), least = MKMapPointsPerMeterAtLatitude(a.latitude) * 500
        let rect = MKMapRect(x: min(first.x, second.x), y: min(first.y, second.y), width: abs(first.x - second.x), height: abs(first.y - second.y))
        withAnimation(.smooth(duration: 0.8)) { position = .rect(rect.insetBy(dx: -max(rect.width * 0.25, least), dy: -max(rect.height * 0.25, least))) }
    }
    /// The measured way of a running drive, renewed while it is watched.
    private func followTrack() async {
        guard ride != nil, let person = appState.partner?.id else { withAnimation { track = [] }; return }
        while !Task.isCancelled, ride != nil {
            if let journey = try? await appState.api.journey(user: person, from: .now.addingTimeInterval(-43_200), to: .now.addingTimeInterval(60)), let trip = journey.trips.last(where: \.open) {
                var line = trip.line; if let here = partnerCoordinate { line.append(here) }
                withAnimation(.smooth(duration: 0.6)) { track = line }
            }
            try? await Task.sleep(for: .seconds(8))
        }
    }

    private var panelHead: some View {
        HStack(spacing: 13) {
            BatteryRingAvatar(name: partnerName, level: appState.partner?.presence?.batteryLevel, charging: appState.partner?.presence?.batteryState == "charging", size: 56).onTapGesture { showDetails() }
            VStack(alignment: .leading, spacing: 2) {
                Text(partnerName).font(.title2.bold()).lineLimit(1)
                Text(placeLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                TimelineView(.periodic(from: .now, by: 10)) { line in
                    HStack(spacing: 5) {
                        if let date = appState.partner?.presence?.locationTimestamp?.rjDate { Text(line.date.timeIntervalSince(date) < 60 ? "Jetzt" : ChatWhereabouts.age(date, now: line.date)).foregroundStyle(line.date.timeIntervalSince(date) < 90 ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)) }
                        if let distance { Text("· " + distance.formatted(.measurement(width: .abbreviated, usage: .road))).foregroundStyle(.secondary) }
                    }.font(.caption.weight(.semibold))
                }
                if let locateNote { Text(locateNote).font(.caption).foregroundStyle(.secondary).lineLimit(2).transition(.opacity) }
            }.animation(.smooth(duration: 0.25), value: locateNote)
            Spacer(minLength: 0)
            BatteryBadge(level: appState.partner?.presence?.batteryLevel, state: appState.partner?.presence?.batteryState)
            refreshButton
        }
    }
    /// Always in reach, also when the card is small.
    private var refreshButton: some View {
        Button { locate() } label: {
            ZStack {
                if refreshing { ProgressView() } else { Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold)).foregroundStyle(LovePalette.pink) }
            }.frame(width: 40, height: 40).background(LovePalette.pink.opacity(0.13), in: Circle()).contentShape(Circle())
        }.buttonStyle(.plain).disabled(refreshing || partnerCoordinate == nil && appState.partner?.presence?.locationSharing != true)
            .accessibilityLabel("Standort aktualisieren").accessibilityIdentifier("map-refresh")
    }
    /// A shop or café says more than its house number.
    private var placeLine: String { if let ride { return ride.words.prefix(1).uppercased() + ride.words.dropFirst() }; guard let placeName, placeName != address else { return address }; return placeName + " · " + address }

    private var panelBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                tile("Nachricht", "Zum Chat", "message.fill", LovePalette.blue) { appState.openChat() }
                tile("Route", walkMinutes.map { "\(Int($0.rounded())) Min." } ?? "In Karten", "arrow.triangle.turn.up.right.diamond.fill", LovePalette.cyan) { openRoute() }.disabled(partnerCoordinate == nil)
            }
            if let ride { LoveGroup("Gerade unterwegs") { ChatRideLine(ride: ride); Text("Die Strecke erscheint live auf der Karte. So genau wird nur während einer Fahrt gemessen.").font(.footnote).foregroundStyle(.secondary) } }
            if care.enabled { alerts; company }
            liveButton
            PartnerNotice(only:["location","background-location","precise","refresh","closed"])
            LoveGroup("Standort") {
                line("Ort aktualisieren", locateNote ?? (watchAsked ? "Fragt die Apple Watch nach der genauen Position" : "Fragt das iPhone nach der genauen Position"), "arrow.clockwise", LovePalette.violet, busy: refreshing) { locate() }.disabled(refreshing)
                if canNudge {Button("Mitteilung schicken",systemImage:"bell.badge.fill"){nudge()}.buttonStyle(.glass).tint(LovePalette.pink).font(.subheadline.weight(.semibold))}
                LoveRowDivider()
                line("Ort dauerhaft merken", "Meldet jede Ankunft und jedes Losgehen", "mappin.and.ellipse", LovePalette.pink) { showingPlaceEditor = true }.disabled(partnerCoordinate == nil)
                LoveRowDivider()
                line("Gemeinsame Orte", appState.geofences.isEmpty ? "Noch keine" : "\(appState.geofences.count) gespeichert", "mappin.circle.fill", LovePalette.cyan) { showingPlaces = true }
                LoveRowDivider()
                line("Unsere Wege", "Orte und Fahrten, Tag für Tag", "point.bottomleft.forward.to.point.topright.scurvepath.fill", LovePalette.blue) { appState.open(.timeline) }
                LoveRowDivider()
                line("Genau finden", "Wenn ihr ganz nah beieinander seid", "location.viewfinder", LovePalette.coral) { appState.open(.nearby) }
                PlaceSourcePicker()
                if let accuracy=partnerAccuracy {Label("Genauigkeit ca. \(Int(accuracy.rounded())) m",systemImage:"scope").font(.caption).foregroundStyle(.secondary)}
            }
        }
    }
    private var alerts: some View {
        LoveGroup("Mitteilungen") {
            ForEach(care.state.alerts) { alert in AlertRow(alert: alert); LoveRowDivider() }
            if care.leaving == nil, partnerCoordinate != nil {
                line("Einmal sagen, wenn \(partnerName) losgeht", placeName.map { "Von: " + $0 } ?? "Vom jetzigen Ort", "figure.walk.departure", LovePalette.coral, busy: asking) { asking = true; Task { _ = await care.whenLeaving(name: placeName); asking = false } }.disabled(asking).accessibilityIdentifier("alert-leave")
                LoveRowDivider()
            }
            line("Hinzufügen …", "Zum Beispiel bei der Ankunft an einem Ort", "plus.circle.fill", LovePalette.pink) { addingAlert = true }.accessibilityIdentifier("alert-add")
            LoveRowDivider()
            line("Alle Mitteilungen anpassen", "Akku, Offline, Fahrten", "bell.badge.fill", LovePalette.violet) { appState.open(.care) }
        }
    }
    private var company: some View {
        LoveGroup("Wegbegleitung") {
            if let trip = care.theirsOnTheWay { CompanionCard(trip: trip) }
            if let trip = care.mineOnTheWay { if care.theirsOnTheWay != nil { Divider() }; CompanionCard(trip: trip) }
            else { line("Auf dem Weg sein", "\(partnerName) sieht, wann du ankommst", "figure.walk.motion", LovePalette.pink) { sendingTrip = true }.accessibilityIdentifier("companion-new") }
        }
    }
    private var liveButton: some View {
        VStack(spacing: 9) {
            Button {if live {stopLive()} else {startLive()}} label: {
                Label(live ? "Live beenden":"Live verfolgen",systemImage:live ? "stop.fill":"dot.radiowaves.left.and.right")
                    .font(.system(.headline,design:.rounded)).frame(maxWidth:.infinity).contentTransition(.symbolEffect(.replace))
            }.buttonStyle(.glassProminent).tint(live ? LovePalette.violet:LovePalette.pink).controlSize(.large).accessibilityIdentifier("map-live")
            if live {
                HStack(spacing:7) {
                    LovePulseDot(color:liveArrived ? .green:.orange)
                    Text(liveArrived ? "Live":"Verbinde …").font(.caption.weight(.heavy)).foregroundStyle(liveArrived ? .green:.orange).accessibilityIdentifier("map-live-state")
                    if liveArrived {Text(liveSince,style:.timer).font(.caption.monospacedDigit())}
                    if let speed=appState.partner?.presence?.speed,speed>0.7 {Text("· \(Int((speed*3.6).rounded())) km/h").font(.caption.monospacedDigit())}
                    Spacer(minLength:0)
                    Text("Endet beim Verlassen der Karte").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            if let liveError {Text(liveError).font(.footnote).foregroundStyle(.orange)}
        }
    }
    private func tile(_ title: String, _ detail: String, _ symbol: String, _ tint: Color, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 9) { Image(systemName: symbol).font(.title2).foregroundStyle(tint).frame(height: 28); VStack(alignment: .leading, spacing: 1) { Text(title).font(.headline).foregroundStyle(.primary); Text(detail).font(.footnote).foregroundStyle(.secondary) } }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.lovePress)
    }
    private func line(_ title: String, _ detail: String, _ symbol: String, _ tint: Color, busy: Bool = false, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 13) {
                if busy { ProgressView().frame(width: 30, height: 30) } else { LoveIcon(symbol: symbol, tint: tint, size: 30) }
                VStack(alignment: .leading, spacing: 1) { Text(title).foregroundStyle(.primary).multilineTextAlignment(.leading); Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }.frame(minHeight: 36).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var partnerCoordinate: CLLocationCoordinate2D? {
        guard appState.partner?.presence?.locationSharing == true,
              let latitude = appState.partner?.presence?.latitude,
              let longitude = appState.partner?.presence?.longitude else { return nil }
        let coordinate=CLLocationCoordinate2D(latitude:latitude,longitude:longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    private var partnerAccuracy:Double? {
        guard partnerCoordinate != nil,let accuracy=appState.partner?.presence?.horizontalAccuracy,accuracy.isFinite,accuracy > 0 else {return nil}
        return min(accuracy,20_000_000)
    }
    private var distance: Measurement<UnitLength>? {
        guard let own = appState.location.lastLocation, let partnerCoordinate else { return nil }
        let meters = own.distance(from: CLLocation(latitude: partnerCoordinate.latitude, longitude: partnerCoordinate.longitude))
        return Measurement(value: meters, unit: UnitLength.meters)
    }

    /// Stays on the map: closer, so that the circle is seen, with everything known about the place below.
    private func showDetails() {
        guard partnerCoordinate != nil else { return }
        Haptics.impact(.soft); showingDetails = true
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.7)) { level = .middle; centerOnPartner() }
    }
    private func centerOnPartner() {
        guard let coordinate = partnerCoordinate else { return }
        if showingDetails {
            position = .camera(MapCamera(centerCoordinate: coordinate, distance: max(170, min((partnerAccuracy ?? 0) * 11, 20_000_000)), heading: 0, pitch: 0))
            return
        }
        position = .camera(
            MapCamera(centerCoordinate: coordinate, distance: max(ride == nil ? 1_100 : 2_200,min((partnerAccuracy ?? 0)*5,20_000_000)), heading: 0, pitch: 35)
        )
    }

    private func resolveAddress() {
        geocodeTask?.cancel()
        guard let coordinate = partnerCoordinate else {
            address = appState.partner?.presence?.locationSharing == false
                ? "Standortfreigabe ist ausgeschaltet"
                : "Noch kein Standort verfügbar"
            return
        }
        geocodeTask=Task {
            if walkMinutes == nil, let own = appState.location.lastLocation { walkMinutes = await CompanionGuide.minutes(from: own.coordinate, to: coordinate, by: "car") }
            let near = await CareCenter.placeName(coordinate, accuracy: partnerAccuracy ?? 999)
            guard !Task.isCancelled else { return }
            placeName = (partnerAccuracy ?? 999) <= 80 ? near : nil
            do {
                let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                guard let request = MKReverseGeocodingRequest(location: location) else { return }
                let mapItems = try await request.mapItems
                guard !Task.isCancelled,let current=partnerCoordinate,current.latitude == coordinate.latitude,current.longitude == coordinate.longitude else {return}
                address = mapItems.first?.name
                    ?? String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
            } catch {
                guard !Task.isCancelled else {return}
                address = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
            }
        }
    }

    private func startLive() {
        liveError=nil;liveArrived=false;live=true;Haptics.impact(.soft);centerOnPartner()
        liveTask=Task {
            var cursor:String?,renew=Date.distantPast,failures=0
            var stamp=appState.partner?.presence?.locationTimestamp
            while !Task.isCancelled {
                do {
                    if renew < .now {_ = try await appState.api.liveLocation(true);renew = .now.addingTimeInterval(45)}
                    let answer=try await appState.api.partnerPresence(after:cursor,wait:20)
                    failures=0;cursor=answer.cursor ?? cursor
                    if let presence=answer.presence,!Task.isCancelled {
                        appState.receivePartnerPresence(presence)
                        // While positions arrive, four minutes are enough. Otherwise the other iPhone is woken again soon.
                        if presence.locationTimestamp != stamp {stamp=presence.locationTimestamp;renew = .now.addingTimeInterval(240);if !liveArrived {liveSince = .now;withAnimation{liveArrived=true};Haptics.success()}}
                    }
                } catch {
                    if Task.isCancelled {return}
                    failures += 1
                    if case APIClientError.server=error {failures=5}
                    if failures>=5 {liveError=error.localizedDescription;live=false;return}
                    try? await Task.sleep(for:.seconds(2))
                }
            }
        }
    }
    /// Asks the other iPhone for a position now and shows it as soon as it arrives.
    private func locate() {
        guard !refreshing else {return}
        refreshing=true;canNudge=false;liveError=nil;var wrist=watchAsked
        locateNote=asking(wrist ? "watch":"phone")
        locateTask=Task {
            defer {refreshing=false}
            let asked=Date.now
            do {
                let answer=try await appState.api.liveLocation(true,once:true)
                wrist=answer.asked == "watch" || answer.asked == "both"
                locateNote=asking(answer.asked)
                var cursor:String?
                while Date.now.timeIntervalSince(asked)<(wrist ? 45:25) {
                    let answer=try await appState.api.partnerPresence(after:cursor,wait:cursor == nil ? 0:8)
                    try Task.checkCancellation()
                    cursor=answer.cursor ?? cursor
                    if let presence=answer.presence {
                        appState.receivePartnerPresence(presence)
                        if let date=presence.locationTimestamp?.rjDate,date.timeIntervalSince(asked) > -15 {
                            resolveAddress();withAnimation(reduceMotion ? nil:.smooth(duration:0.6)) {centerOnPartner()}
                            locateNote="Gerade aktualisiert";Haptics.success();refreshing=false
                            try? await Task.sleep(for:.seconds(4));if !Task.isCancelled,!refreshing {locateNote=nil};return
                        }
                    }
                    if cursor == nil {try await Task.sleep(for:.seconds(2))}
                    // By itself the server asks the watch as soon as the iPhone stays silent.
                    if !wrist,Date.now.timeIntervalSince(asked)>9,appState.features?.watchLocateEnabled == true,watch?.choice == "auto" {wrist=true;locateNote=asking("late")}
                }
                locateNote=wrist ? "Noch keine Antwort. Eine Uhr schläft oft und meldet sich manchmal erst nach ein paar Minuten. Du siehst die letzte Position.":"Noch keine Antwort. Das iPhone ist vielleicht offline, oder RJ Love wurde dort weggewischt. Du siehst die letzte Position."
                canNudge=true
            } catch {if !Task.isCancelled {locateNote=nil;liveError=error.localizedDescription}}
        }
    }
    private var watch:PresencePayload.Watch? {appState.partner?.presence?.watch}
    private var watchAsked:Bool {appState.features?.watchLocateEnabled == true && (watch?.choice == "watch" || watch?.choice != "phone" && (watch?.alone == true || watch?.only == true))}
    private func asking(_ who:String?)->String {
        switch who {
        case "watch":"Die Apple Watch von \(partnerName) wird gefragt …"
        case "both":"Die Apple Watch von \(partnerName) wird gefragt, das iPhone auch …"
        case "late":"Das iPhone antwortet nicht. Jetzt wird die Apple Watch von \(partnerName) gefragt …"
        default:"Das iPhone von \(partnerName) wird gefragt …"
        }
    }
    private func nudge() {
        canNudge=false
        Task {
            do {try await appState.api.askForLocation();locateNote="\(partnerName) bekommt eine Mitteilung. Nach dem Antippen kommt die neue Position.";Haptics.success()}
            catch {locateNote=nil;liveError=error.localizedDescription}
        }
    }
    private func stopLive() {
        guard live else {return}
        live=false;liveArrived=false;liveTask?.cancel();liveTask=nil
        Task {_ = try? await appState.api.liveLocation(false)}
    }

    private func openRoute() {
        guard let coordinate = partnerCoordinate else { return }
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let item = MKMapItem(location: location, address: nil)
        item.name = appState.partner?.displayName ?? "Schatzi"
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

private struct GeofenceEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Lieblingsort"
    @State private var latitude: Double
    @State private var longitude: Double
    @State private var radius = 100.0
    @State private var onEnter = true
    @State private var onExit = true
    @State private var saving = false

    init(initialCoordinate: CLLocationCoordinate2D?) {
        _latitude = State(initialValue: initialCoordinate?.latitude ?? 51.0)
        _longitude = State(initialValue: initialCoordinate?.longitude ?? 6.75)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Gemeinsamer Ort") {
                    TextField("Name", text: $name)
                    LabeledContent("Breitengrad") {
                        TextField("Latitude", value: $latitude, format: .number.precision(.fractionLength(5)))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Längengrad") {
                        TextField("Longitude", value: $longitude, format: .number.precision(.fractionLength(5)))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                    }
                    VStack(alignment: .leading) {
                        Text("Radius · \(Int(radius)) m")
                        Slider(value: $radius, in: 50...1000, step: 25)
                    }
                }
                Section("Benachrichtigen") {
                    Toggle("Beim Betreten", isOn: $onEnter)
                    Toggle("Beim Verlassen", isOn: $onExit)
                    Text("Der Ort wird auf dem iPhone von \(appState.partner?.displayName ?? "Schatzi") überwacht, sobald dort „Immer“ für Standort erlaubt wurde.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lovePage().navigationTitle("Ort merken")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        saving = true
                        Task {
                            let payload = RecordPayload(
                                targetID: appState.partner?.id,
                                name: name,
                                latitude: latitude,
                                longitude: longitude,
                                radius: radius,
                                notifyOnEnter: onEnter,
                                notifyOnExit: onExit
                            )
                            if await appState.saveRecord(kind: .geofence, payload: payload) != nil { dismiss() }
                            saving = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
        }
    }
}

private struct GeofenceListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: SharedRecord?

    var body: some View {
        NavigationStack {
            List {
                if appState.geofences.isEmpty {
                    ContentUnavailableView("Keine Orte", systemImage: "mappin.slash", description: Text("Lege auf der Karte euren ersten gemeinsamen Ort an."))
                }
                ForEach(appState.geofences) { record in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(record.payload.name ?? "Gemeinsamer Ort").font(.headline)
                        Text("Radius \(Int(record.payload.radius ?? 100)) m · \(record.payload.targetID == appState.me?.id ? "für dich" : "für Schatzi")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button("Löschen", role: .destructive) { deleting = record }
                    }
                }
            }
            .lovePage().navigationTitle("Gemeinsame Orte").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .alert("Ort löschen?", isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            )) {
                Button("Löschen", role: .destructive) {
                    guard let record = deleting else { return }
                    Task { _ = await appState.deleteRecord(record); deleting = nil }
                }
                Button("Abbrechen", role: .cancel) { deleting = nil }
            } message: {
                Text("Die Geofence-Überwachung wird auf beiden Geräten entfernt.")
            }
        }
    }
}

enum PanelLevel: CaseIterable { case low, middle, high
    func height(_ room: CGFloat) -> CGFloat { switch self { case .low: 138; case .middle: max(300, room * 0.47); case .high: room - 8 } }
}
/// The card over the map. It follows the finger and rests at three heights; only fully open does its content scroll.
struct MapPanel<Head: View, Content: View>: View {
    @Binding var level: PanelLevel
    let room: CGFloat
    @ViewBuilder let head: () -> Head
    @ViewBuilder let content: () -> Content
    @State private var pull: CGFloat = 0
    @State private var atTop = true
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        let height = max(120, min(room - 8, level.height(room) - pull))
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Capsule().fill(.tertiary).frame(width: 38, height: 5).padding(.top, 7)
                head()
            }.padding(.horizontal, 18).padding(.bottom, 12).contentShape(Rectangle()).gesture(drag)
                .accessibilityAction(named: "Vergrößern") { move(1) }.accessibilityAction(named: "Verkleinern") { move(-1) }
            ScrollView { content().padding(.horizontal, 16).padding(.bottom, 60) }
                .scrollIndicators(.hidden).scrollDisabled(level != .high)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y <= 1 } action: { _, value in atTop = value }
                .simultaneousGesture(drag, isEnabled: level != .high || atTop)
        }
        .frame(height: height, alignment: .top).frame(maxWidth: 620).clipShape(UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)).background { UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous).fill(.regularMaterial).ignoresSafeArea(edges: .bottom).shadow(color: .black.opacity(0.18), radius: 16, y: -2) }
    }
    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in if level != .high || value.translation.height > 0 { pull = value.translation.height } }
            .onEnded { value in
                let goal = level.height(room) - value.predictedEndTranslation.height
                let next = PanelLevel.allCases.min { abs($0.height(room) - goal) < abs($1.height(room) - goal) } ?? .middle
                if next != level { Haptics.selection() }
                withAnimation(calm ? nil : .spring(duration: 0.42, bounce: 0.14)) { level = level == .high && value.translation.height <= 0 ? .high : next; pull = 0 }
            }
    }
    private func move(_ step: Int) { let all = PanelLevel.allCases, index = (all.firstIndex(of: level) ?? 1) + step; if all.indices.contains(index) { withAnimation { level = all[index] } } }
}
