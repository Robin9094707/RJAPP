import CoreLocation
import Foundation
import MapKit
import Observation

struct PlaceVisit: Codable, Hashable, Identifiable, Sendable {
    let id: String, latitude: Double, longitude: Double, accuracy: Double
    var name: String?
    let arrivedAt: String, departedAt: String, open: Bool
    enum CodingKeys: String, CodingKey { case id, latitude, longitude, accuracy, name, open; case arrivedAt = "arrived_at", departedAt = "departed_at" }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var arrived: Date { arrivedAt.rjDate ?? .distantPast }
    var departed: Date { departedAt.rjDate ?? .distantPast }
}
struct TrackPoint: Codable, Hashable, Sendable {
    let latitude: Double, longitude: Double, accuracy: Double, speed: Double?, at: String
    init(latitude: Double, longitude: Double, accuracy: Double, speed: Double?, at: String) { self.latitude = latitude; self.longitude = longitude; self.accuracy = accuracy; self.speed = speed; self.at = at }
    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        latitude = try row.decode(Double.self); longitude = try row.decode(Double.self); accuracy = try row.decode(Double.self)
        speed = try row.decodeIfPresent(Double.self); at = try row.decode(String.self)
    }
    func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(latitude); try row.encode(longitude); try row.encode(accuracy); try row.encode(speed); try row.encode(at) }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
struct Trip: Codable, Hashable, Identifiable, Sendable {
    let id: String, mode: String, startedAt: String, endedAt: String
    let distance: Double, maxSpeed: Double
    let startLatitude: Double, startLongitude: Double, endLatitude: Double, endLongitude: Double
    var startName: String?, endName: String?
    let open: Bool, track: [TrackPoint]
    /// Seconds spent standing, and how it went altogether: good, some or slow. From server 13.5.0 on, drives only.
    var stood: Int? = nil, flow: String? = nil
    /// From server 13.6.0 on: car, bus, tram or train with its line, where it came from (vrr, car, user), and what it may have been.
    var vehicle: String? = nil, source: String? = nil, maybe: String? = nil
    var line_: String? = nil, destination: String? = nil, stop: String? = nil, platform: String? = nil, lastStop: String? = nil
    var kind: String { vehicle ?? "car" }
    var flowWords: String? { switch flow { case "good": "Gut durch"; case "some": "Etwas Verkehr"; case "slow": "Stop-and-go"; default: nil } }
    enum CodingKeys: String, CodingKey {
        case id, mode, open, track, stood, flow, vehicle, source, maybe, destination, stop, platform; case line_ = "line", lastStop = "last_stop"; case startedAt = "started_at", endedAt = "ended_at", distance = "distance_m", maxSpeed = "max_speed"
        case startLatitude = "start_latitude", startLongitude = "start_longitude", endLatitude = "end_latitude", endLongitude = "end_longitude", startName = "start_name", endName = "end_name"
    }
    var started: Date { startedAt.rjDate ?? .distantPast }
    var ended: Date { open ? max(endedAt.rjDate ?? .now, .now) : endedAt.rjDate ?? .distantPast }
    var duration: TimeInterval { max(0, ended.timeIntervalSince(started)) }
    var start: CLLocationCoordinate2D { .init(latitude: startLatitude, longitude: startLongitude) }
    var end: CLLocationCoordinate2D { .init(latitude: endLatitude, longitude: endLongitude) }
    /// The measured way, closed with the places where it began and ended.
    var line: [CLLocationCoordinate2D] { [start] + track.map(\.coordinate) + (open ? [] : [end]) }
    var title: String { switch mode { case "car": kind == "bus" ? "Busfahrt" : kind == "tram" ? "Bahnfahrt" : kind == "train" ? "Zugfahrt" : "Autofahrt"; case "bike": "Radtour"; default: "Zu Fuß" } }
    var symbol: String { switch mode { case "car": PresencePayload.Ride.symbol(kind); case "bike": "bicycle"; default: "figure.walk" } }
    var averageSpeed: Double { duration > 0 ? distance / duration : 0 }
}
struct JourneySettings: Codable, Hashable, Sendable {
    var enabled = true, driveAlerts = true, retentionDays = 365
    /// Missing on servers before 13.6.
    var driveActivity: Bool? = nil, transit: Bool? = nil, tripCheck: Bool? = nil
    enum CodingKeys: String, CodingKey { case enabled, transit; case driveActivity = "drive_activity", tripCheck = "trip_check"; case driveAlerts = "drive_alerts", retentionDays = "retention_days" }
}
struct Journey: Codable, Sendable {
    let userID: String
    var visits: [PlaceVisit], trips: [Trip]
    var shared = true, settings = JourneySettings()
    enum CodingKeys: String, CodingKey { case visits, trips, shared, settings; case userID = "user_id" }
}
extension APIClient {
    func journey(user: String, from: Date, to: Date) async throws -> Journey {
        var req = try request(path: "/v1/journey", method: "GET")
        var url = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)!
        url.queryItems = [.init(name: "user", value: user), .init(name: "from", value: from.rjISO8601), .init(name: "to", value: to.rjISO8601)]
        req.url = url.url
        return try await execute(req, as: Journey.self)
    }
    func saveJourney(_ settings: JourneySettings) async throws -> JourneySettings { try await execute(try request(path: "/v1/journey/settings", method: "POST", body: encoder.encode(settings)), as: JourneySettings.self) }
    func correctTrip(_ id: String, vehicle: String) async throws { _ = try await execute(try request(path: "/v1/journey/correct", method: "POST", body: JSONSerialization.data(withJSONObject: ["trip_id": id, "vehicle": vehicle])), as: EmptyResponse.self) }
    /// Ends a running ride and keeps it, or takes it away as if it had never been.
    func finishTrip(_ id: String, keep: Bool) async throws { _ = try await execute(try request(path: "/v1/journey/finish", method: "POST", body: JSONSerialization.data(withJSONObject: ["trip_id": id, "keep": keep])), as: EmptyResponse.self) }
    func nameVisit(_ id: String, name: String, automatic: Bool) async throws {
        _ = try await execute(try request(path: "/v1/journey/name", method: "POST", body: JSONSerialization.data(withJSONObject: ["id": id, "name": name, "automatic": automatic])), as: EmptyResponse.self)
    }
    func deleteJourney(from: Date? = nil, to: Date? = nil) async throws {
        let body: [String: Any] = if let from, let to { ["from": from.rjISO8601, "to": to.rjISO8601] } else { ["all": true] }
        _ = try await execute(try request(path: "/v1/journey/delete", method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: EmptyResponse.self)
    }
}

/// One stretch of the timeline list: a stay or a way.
enum JourneyItem: Identifiable, Hashable {
    case visit(PlaceVisit), trip(Trip)
    var id: String { switch self { case .visit(let v): v.id; case .trip(let t): t.id } }
    var date: Date { switch self { case .visit(let v): v.arrived; case .trip(let t): t.started } }
}

@MainActor @Observable final class JourneyModel {
    enum Span: String, CaseIterable, Identifiable { case day, week, month, quarter
        var id: String { rawValue }
        var title: String { switch self { case .day: "Tag"; case .week: "7 Tage"; case .month: "Monat"; case .quarter: "3 Monate" } }
        var days: Int { switch self { case .day: 1; case .week: 7; case .month: 30; case .quarter: 90 } }
    }
    private(set) var journey: Journey?
    private(set) var loading = false
    private(set) var error: String?
    var settings = JourneySettings()
    var person = ""
    var span = Span.month
    /// Last day of the visible span.
    var day = Calendar.current.startOfDay(for: .now)
    private var generation = 0
    private var named = Set<String>()

    var end: Date { Calendar.current.date(byAdding: .day, value: 1, to: day)! }
    var start: Date { Calendar.current.date(byAdding: .day, value: -(span.days - 1), to: day)! }
    var isToday: Bool { Calendar.current.isDateInToday(day) }
    func step(_ direction: Int) {
        let next = Calendar.current.date(byAdding: .day, value: direction * span.days, to: day)!
        day = min(next, Calendar.current.startOfDay(for: .now))
    }
    var title: String {
        if span == .day { return isToday ? "Heute" : Calendar.current.isDateInYesterday(day) ? "Gestern" : day.formatted(.dateTime.weekday(.wide).day().month(.wide)) }
        return start.formatted(.dateTime.day().month(.abbreviated)) + " – " + day.formatted(.dateTime.day().month(.abbreviated))
    }
    func load(api: APIClient) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { journey = PreviewFixtures.journey(owner: person); return }
        #endif
        guard !person.isEmpty else { return }
        generation += 1; let turn = generation
        loading = true; defer { if turn == generation { loading = false } }
        do {
            let value = try await api.journey(user: person, from: start, to: end)
            guard turn == generation else { return }
            journey = value; settings = value.settings; error = nil
            await findNames(api: api, turn: turn)
        } catch { if turn == generation, !Task.isCancelled { self.error = error.localizedDescription } }
    }
    /// Asks Apple Maps for the names of new places, newest first and never many at once.
    private func findNames(api: APIClient, turn: Int) async {
        for visit in (journey?.visits ?? []).reversed().filter({ $0.name == nil && !named.contains($0.id) && $0.departed.timeIntervalSince($0.arrived) > 240 }).prefix(8) {
            guard turn == generation, !Task.isCancelled else { return }
            named.insert(visit.id)
            guard let request = MKReverseGeocodingRequest(location: CLLocation(latitude: visit.latitude, longitude: visit.longitude)),
                  let name = try? await request.mapItems.first?.name, !name.isEmpty else { continue }
            if let index = journey?.visits.firstIndex(where: { $0.id == visit.id }) { journey?.visits[index].name = name }
            try? await api.nameVisit(visit.id, name: name, automatic: true)
        }
    }
    func rename(_ visit: PlaceVisit, to name: String, api: APIClient) async {
        do { try await api.nameVisit(visit.id, name: name, automatic: false); await load(api: api) } catch { self.error = error.localizedDescription }
    }
    func save(api: APIClient) async { do { settings = try await api.saveJourney(settings) } catch { self.error = error.localizedDescription } }

    /// Newest day first, inside a day in the order it happened.
    var days: [(day: Date, items: [JourneyItem])] {
        guard let journey else { return [] }
        let calendar = Calendar.current
        // Short halts between two ways only clutter the list.
        var items = journey.visits.filter { $0.open || $0.departed.timeIntervalSince($0.arrived) >= 240 }.map(JourneyItem.visit)
        items += journey.trips.filter { $0.open || $0.distance >= 150 }.map(JourneyItem.trip)
        return Dictionary(grouping: items) { calendar.startOfDay(for: max($0.date, start)) }.map { ($0.key, $0.value.sorted { $0.date < $1.date }) }.sorted { $0.0 > $1.0 }.map { (day: $0.0, items: $0.1) }
    }
    /// The same place visited several times is one marker.
    var places: [JourneyPlace] {
        var result: [JourneyPlace] = []
        for visit in journey?.visits ?? [] {
            let seconds = visit.departed.timeIntervalSince(visit.arrived)
            guard visit.open || seconds >= 240 else { continue }
            let here = CLLocation(latitude: visit.latitude, longitude: visit.longitude)
            if let index = result.firstIndex(where: { here.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 90 }) {
                result[index].count += 1; result[index].seconds += seconds; result[index].name = visit.name ?? result[index].name; result[index].current = result[index].current || visit.open
                result[index].accuracy = min(result[index].accuracy, visit.accuracy)
            } else { result.append(JourneyPlace(id: visit.id, latitude: visit.latitude, longitude: visit.longitude, accuracy: visit.accuracy, name: visit.name, count: 1, seconds: seconds, current: visit.open)) }
        }
        return result
    }
}
struct JourneyPlace: Identifiable, Hashable {
    let id: String, latitude: Double, longitude: Double
    var accuracy: Double, name: String?, count: Int, seconds: TimeInterval, current: Bool
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
enum JourneyText {
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) Min." }
        if minutes < 1440 { return minutes % 60 == 0 ? "\(minutes / 60) Std." : "\(minutes / 60) Std. \(minutes % 60) Min." }
        let hours = minutes / 60; return hours % 24 == 0 ? "\(hours / 24) T." : "\(hours / 24) T. \(hours % 24) Std."
    }
    static func distance(_ meters: Double) -> String { meters < 1000 ? "\(Int((meters / 10).rounded()) * 10) m" : (meters / 1000).formatted(.number.precision(.fractionLength(meters < 100_000 ? 1 : 0))) + " km" }
    static func speed(_ value: Double) -> String { "\(Int((value * 3.6).rounded())) km/h" }
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
