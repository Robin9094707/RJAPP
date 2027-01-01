import CoreLocation
import MapKit
import SwiftUI

/// Place alerts, rules, birthdays and the company on the way. The server decides, this only shows it and passes wishes on.
@MainActor @Observable final class CareCenter {
    static let shared = CareCenter()
    private(set) var state = CareState()
    private(set) var feed: [CareState.FeedItem] = []
    private(set) var known = false
    var problem: String?
    @ObservationIgnored weak var app: AppState?

    var me: String? { app?.me?.id }
    var partnerID: String? { app?.partner?.id }
    var partner: String { app?.partner?.displayName ?? "Schatzi" }
    var enabled: Bool { app?.features?.careEnabled == true }
    var mineOnTheWay: CareState.Companion? { state.companions.last { $0.userID == me && $0.running } }
    var theirsOnTheWay: CareState.Companion? { state.companions.last { $0.userID != me && $0.running } }
    var arrived: CareState.Companion? { state.companions.last { $0.userID != me && $0.state == "arrived" } }
    var myRules: CareState.Rules { me.flatMap { state.rules[$0] } ?? .init() }
    var theirRules: CareState.Rules { partnerID.flatMap { state.rules[$0] } ?? .init() }
    var myBirthday: Birthday? { Birthday(me.flatMap { state.birthdays[$0] }) }
    var theirBirthday: Birthday? { Birthday(partnerID.flatMap { state.birthdays[$0] }) }

    func adopt(_ value: CareState) {
        if state != value { withAnimation(.smooth(duration: 0.35)) { state = value } }
        let first = !known; known = true
        if let list = value.feed, list != feed { withAnimation(.smooth(duration: 0.3)) { feed = list } }
        CompanionGuide.shared.follow(mineOnTheWay)
        CelebrationStage.shared.look()
        // Only now it is certain whether the own birthday is still missing.
        if first { app?.offerForegroundMoments() }
    }
    func refresh() async {
        guard enabled, let api = app?.api else { return }
        if let value = try? await api.execute(try api.request(path: "/v1/care", method: "GET"), as: CareState.self) { adopt(value) }
    }
    @discardableResult func send(_ what: String, _ body: [String: Any], quietly: Bool = false) async -> Bool {
        guard let api = app?.api else { return false }
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            adopt(try await api.execute(try api.request(path: "/v1/care/" + what, method: "POST", body: data), as: CareState.self))
            return true
        } catch { if !quietly { problem = error.localizedDescription; Haptics.warning() }; return false }
    }

    // Place alerts

    /// "Tell me when they leave here", with one tap.
    func whenLeaving(name: String?) async -> Bool {
        var body: [String: Any] = ["kind": "leave", "id": UUID().uuidString.lowercased()]; if let name { body["name"] = name }
        let done = await send("alert", body); if done { Haptics.success() }; return done
    }
    func add(kind: String, forThem: Bool, name: String, at spot: CLLocationCoordinate2D?, radius: Double) async -> Bool {
        var body: [String: Any] = ["kind": kind, "for": forThem ? "them" : "me", "name": name, "radius": radius, "id": UUID().uuidString.lowercased()]
        if let spot { body["latitude"] = spot.latitude; body["longitude"] = spot.longitude }
        let done = await send("alert", body); if done { Haptics.success() }; return done
    }
    func remove(_ alert: CareState.PlaceAlert) { Haptics.selection(); Task { await send("remove", ["id": alert.id]); await refresh() } }
    var leaving: CareState.PlaceAlert? { state.alerts.first { $0.ownerID == me && $0.personID != me && !$0.arriving } }

    func rule(_ key: String, _ on: Bool, theirs: Bool) { Haptics.selection(); Task { await send("rules", [key: on, "person": theirs ? "them" : "me"]) } }
    func birthday(_ date: Date?, theirs: Bool = false) async -> Bool { await send("birthday", ["day": date.map { Birthday.text($0) as Any } ?? NSNull(), "person": theirs ? "them" : "me"]) }
    func endTrip() { Task { await send("companion", ["action": "end"]) } }
    func seenArrival(_ id: String) { Task { await send("companion", ["action": "seen", "id": id], quietly: true) } }

    /// What stands at a spot: a shop, a café or simply the street. Netto instead of a house number.
    static func placeName(_ spot: CLLocationCoordinate2D, accuracy: Double = 50) async -> String? {
        let here = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        // Large places first, the way people speak: a station, an airport, a university. Their middle can be far from the platform.
        if accuracy <= 150 {
            let wide = MKLocalPointsOfInterestRequest(center: spot, radius: 260)
            wide.pointOfInterestFilter = MKPointOfInterestFilter(including: [.publicTransport, .airport, .university, .stadium, .hospital, .amusementPark, .zoo])
            let found = ((try? await MKLocalSearch(request: wide).start())?.mapItems ?? []).filter { $0.name?.isEmpty == false }
            func reach(_ item: MKMapItem) -> Double {
                if item.pointOfInterestCategory != .publicTransport { return 130 }
                let name = item.name?.lowercased() ?? ""
                return name.contains("hauptbahnhof") || name.hasSuffix(" hbf") ? 220 : name.contains("bahnhof") ? 130 : 0
            }
            if let big = found.filter({ $0.location.distance(from: here) <= reach($0) }).min(by: { $0.location.distance(from: here) < $1.location.distance(from: here) }) { return big.name?.replacingOccurrences(of: " Hbf", with: " Hauptbahnhof") }
        }
        if accuracy <= 80 {
            let ask = MKLocalPointsOfInterestRequest(center: spot, radius: max(45, accuracy))
            if let items = try? await MKLocalSearch(request: ask).start().mapItems {
                if let near = items.filter({ $0.name?.isEmpty == false }).min(by: { $0.location.distance(from: here) < $1.location.distance(from: here) }) { return near.name }
            }
        }
        guard let ask = MKReverseGeocodingRequest(location: CLLocation(latitude: spot.latitude, longitude: spot.longitude)) else { return nil }
        return try? await ask.mapItems.first?.name
    }
}

/// Asks the map now and then how long it still takes, only while this person is really on the way.
@MainActor final class CompanionGuide {
    static let shared = CompanionGuide()
    private(set) var trip: CareState.Companion?
    private var asked = Date.distantPast
    private var working = false
    func follow(_ value: CareState.Companion?) {
        let fresh = value != nil && trip == nil
        trip = value
        if fresh || value == nil { asked = .now; LocationService.shared.companionChanged() }
    }
    func moved(_ location: CLLocation) {
        guard let trip, !working, Date.now.timeIntervalSince(asked) > 180 else { return }
        working = true; asked = .now
        Task {
            defer { working = false }
            let goal = CLLocationCoordinate2D(latitude: trip.latitude, longitude: trip.longitude)
            guard let minutes = await Self.minutes(from: location.coordinate, to: goal, by: trip.transport ?? "car") else { return }
            await CareCenter.shared.send("companion", ["action": "estimate", "minutes": minutes], quietly: true)
        }
    }
    static func minutes(from start: CLLocationCoordinate2D, to goal: CLLocationCoordinate2D, by transport: String) async -> Double? {
        let ask = MKDirections.Request()
        ask.source = MKMapItem(location: CLLocation(latitude: start.latitude, longitude: start.longitude), address: nil); ask.destination = MKMapItem(location: CLLocation(latitude: goal.latitude, longitude: goal.longitude), address: nil)
        ask.transportType = transport == "walk" ? .walking : transport == "transit" ? .transit : transport == "bike" ? .cycling : .automobile
        guard let answer = try? await MKDirections(request: ask).calculateETA() else { return nil }
        return max(1, answer.expectedTravelTime / 60)
    }
}

/// The great moments, one after another: an arrival, New Year, a birthday. And the small greeting of a feast.
@MainActor @Observable final class CelebrationStage {
    static let shared = CelebrationStage()
    enum Show: Equatable { case arrival(CareState.Companion), newYear(Int), birthday(theirs: Bool, age: Int) }
    private(set) var show: Show?
    /// Falls through the picture for a few seconds.
    private(set) var weather: (festival: Festival, start: Date, words: String?)?
    var askingBirthday = false
    static let weatherKey = "rjlove.festivals"
    @ObservationIgnored private var midnight: Task<Void, Never>?
    private var defaults: UserDefaults { .standard }
    private var open: Bool { UIApplication.shared.applicationState == .active && CareCenter.shared.app?.phase == .authenticated }

    /// Looks what is due. Every great scene comes once and waits until somebody really sees it.
    func look(_ now: Date = .now) {
        guard open, show == nil, !DuetCenter.shared.shown, let app = CareCenter.shared.app, !app.showingChangelog, !app.setupJourney.presented else { return }
        let care = CareCenter.shared, calendar = Calendar(identifier: .gregorian), year = calendar.component(.year, from: now)
        if let trip = care.arrived { put(.arrival(trip)); return }
        // The whole first week counts, so nobody misses it. A new iPhone in June gets none.
        if calendar.component(.month, from: now) == 1, calendar.component(.day, from: now) <= 7, defaults.integer(forKey: "rjlove.new-year-seen") < year { put(.newYear(year)); return }
        if let day = care.theirBirthday, day.days(from: now) == 0, defaults.integer(forKey: "rjlove.birthday-theirs-seen") < year { put(.birthday(theirs: true, age: day.age(from: now))); return }
        if let day = care.myBirthday, day.days(from: now) == 0, defaults.integer(forKey: "rjlove.birthday-mine-seen") < year { put(.birthday(theirs: false, age: day.age(from: now))); return }
        greet(now)
    }
    private func put(_ value: Show) { weather = nil; withAnimation(.easeOut(duration: 0.45)) { show = value }; Haptics.success() }
    func close() {
        guard let done = show else { return }
        let year = Calendar(identifier: .gregorian).component(.year, from: .now)
        switch done {
        case .arrival(let trip): CareCenter.shared.seenArrival(trip.id)
        case .newYear(let value): defaults.set(value, forKey: "rjlove.new-year-seen")
        case .birthday(let theirs, _): defaults.set(year, forKey: theirs ? "rjlove.birthday-theirs-seen" : "rjlove.birthday-mine-seen")
        }
        withAnimation(.easeInOut(duration: 0.4)) { show = nil }
        Task { try? await Task.sleep(for: .seconds(1.2)); look() }
    }
    /// The feast greets when the app opens, at most every two hours. Near birthdays come once a day.
    private func greet(_ now: Date) {
        guard weather == nil, defaults.object(forKey: Self.weatherKey) as? Bool ?? true else { return }
        if let left = CareCenter.shared.theirBirthday?.days(from: now), (1...7).contains(left) {
            let stamp = Birthday.text(now)
            if defaults.string(forKey: "rjlove.birthday-soon") != stamp { defaults.set(stamp, forKey: "rjlove.birthday-soon"); fall(.birthday, "\(CareCenter.shared.partner) hat " + (left == 1 ? "morgen" : "in \(left) Tagen") + " Geburtstag"); return }
        }
        guard let feast = Festival.current(now), now.timeIntervalSince(defaults.object(forKey: "rjlove.festival-last") as? Date ?? .distantPast) > 7200 else { return }
        defaults.set(now, forKey: "rjlove.festival-last"); fall(feast, feast.greeting(onTheDay: Festival.onTheDay(now)))
    }
    private func fall(_ festival: Festival, _ words: String?) {
        let start = Date.now
        withAnimation(.smooth(duration: 0.4)) { weather = (festival, start, words) }
        Task { try? await Task.sleep(for: .seconds(8.2)); if weather?.start == start { withAnimation(.smooth(duration: 0.4)) { weather = nil } } }
    }
    /// Whoever has the app open at midnight sees the year turn.
    func appeared() {
        look()
        midnight?.cancel()
        let calendar = Calendar(identifier: .gregorian)
        guard let next = calendar.nextDate(after: .now, matching: DateComponents(month: 1, day: 1, hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime), next.timeIntervalSinceNow < 86400 else { return }
        midnight = Task { try? await Task.sleep(for: .seconds(next.timeIntervalSinceNow + 0.2)); if !Task.isCancelled { look() } }
    }
    #if DEBUG
    func preview(_ value: Show) { show = value }
    func preview(_ feast: Festival) { fall(feast, feast.greeting(onTheDay: true)) }
    #endif
}

struct CelebrationOverlay: View {
    @State private var stage = CelebrationStage.shared
    @State private var care = CareCenter.shared
    var body: some View {
        ZStack {
            if let weather = stage.weather {
                FestivalWeather(festival: weather.festival, start: weather.start).ignoresSafeArea().id(weather.start).transition(.opacity)
                if let words = weather.words {
                    VStack { Spacer(); pill(weather.festival, words) }.padding(.bottom, 118).allowsHitTesting(false).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            if let show = stage.show {
                FestivalStage(moment: moment(show), faces: [AnyView(PartnerAvatar(name: care.partner, size: 92)), AnyView(PartnerAvatar(name: "Du", size: 92, mine: true))]) { stage.close() }
                    .transition(.opacity.combined(with: .scale(scale: 1.06))).zIndex(2)
            }
        }
    }
    private func pill(_ festival: Festival, _ words: String) -> some View {
        HStack(spacing: 9) { Text(festival.emblem).font(.title2); Text(words).font(.system(.headline, design: .rounded)) }
            .padding(.horizontal, 20).padding(.vertical, 13).glassEffect(.regular.tint(festival.tints[festival == .christmas ? 1 : 0].opacity(0.22)), in: Capsule()).accessibilityElement(children: .combine).accessibilityIdentifier("festival-greeting")
    }
    private func moment(_ show: CelebrationStage.Show) -> FestivalStage.Moment {
        switch show {
        case .arrival(let trip): .arrived(name: care.partner, toMe: trip.toPartner == true)
        case .newYear(let year): .newYear(year)
        case .birthday(let theirs, let age): .birthday(name: care.partner, own: !theirs, age: age)
        }
    }
}
