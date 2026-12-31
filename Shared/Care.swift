import Foundation

/// What the two want to know about each other (13.7): one-time place alerts, rules, birthdays and the company on the way.
struct CareState: Codable, Equatable, Sendable {
    struct PlaceAlert: Codable, Equatable, Identifiable, Sendable {
        let id: String, ownerID: String, personID: String, kind: String, name: String, latitude: Double, longitude: Double, radius: Double, createdAt: String
        enum CodingKeys: String, CodingKey { case id, kind, name, latitude, longitude, radius; case ownerID = "owner_id", personID = "person_id", createdAt = "created_at" }
        var arriving: Bool { kind == "arrive" }
        var symbol: String { arriving ? "mappin.and.ellipse" : "figure.walk.departure" }
        /// From the side of `me`: who is told what.
        func words(me: String?, partner: String) -> String {
            let place = name.isEmpty ? "den Ort" : name, who = personID == me ? "Du" : partner
            if arriving { return who == "Du" ? "Wenn du ankommst: \(name.isEmpty ? "gewählter Ort" : name)" : "Wenn \(who) ankommt: \(name.isEmpty ? "gewählter Ort" : name)" }
            return who == "Du" ? "Wenn du losgehst: \(place)" : "Wenn \(who) losgeht: \(place)"
        }
        func receiver(me: String?, partner: String) -> String { (ownerID == me ? "Du bekommst Bescheid" : "\(partner) bekommt Bescheid") + " · einmalig" }
    }
    struct Rules: Codable, Equatable, Sendable { var battery = true, offline = false, drives = true }
    struct Place: Codable, Equatable, Identifiable, Hashable, Sendable { let id: String, name: String, latitude: Double, longitude: Double }
    struct Companion: Codable, Equatable, Identifiable, Sendable {
        struct Update: Codable, Equatable, Sendable { let at: String, text: String }
        let id: String, userID: String, state: String, startedAt: String
        var latitude: Double, longitude: Double
        var name: String? = nil, toPartner: Bool? = nil, transport: String? = nil, distance: Double? = nil, whole: Double? = nil, eta: String? = nil, words: String? = nil, updates: [Update]? = nil
        enum CodingKeys: String, CodingKey { case id, state, name, latitude, longitude, transport, distance, whole, eta, words, updates; case userID = "user_id", startedAt = "started_at", toPartner = "to_partner" }
        var running: Bool { state == "running" }
        var progress: Double { guard let whole, whole > 0, let distance else { return running ? 0 : 1 }; return min(1, max(0.03, 1 - distance / whole)) }
        var arrival: Date? { eta?.rjDate }
        func minutes(_ now: Date = .now) -> Int { max(1, Int(((arrival?.timeIntervalSince(now) ?? 60) / 60).rounded())) }
        var symbol: String { switch transport { case "walk": "figure.walk"; case "bike": "bicycle"; case "transit": "bus.fill"; default: "car.fill" } }
    }
    struct FeedItem: Codable, Equatable, Identifiable, Sendable {
        let id: String, kind: String, at: String, mine: Bool, title: String, body: String
        var symbol: String { switch kind {
        case "battery_low": "battery.25percent"; case "drive_started": "car.fill"; case "drive_ended": "flag.checkered"; case "geofence_enter", "geofence_exit", "place_alert": "mappin.and.ellipse"
        case "offline_alert": "antenna.radiowaves.left.and.right.slash"; case "companion": "heart.circle.fill"; case "birthday": "birthday.cake.fill"; default: "bell.fill" } }
    }
    var alerts: [PlaceAlert] = []
    var rules: [String: Rules] = [:]
    var birthdays: [String: String] = [:]
    var companions: [Companion] = []
    var places: [Place]?
    var feed: [FeedItem]?
}

/// A birthday is only a day: no clock and no time zone may move it.
struct Birthday: Equatable {
    let year: Int, month: Int, day: Int
    init?(_ text: String?) {
        let parts = (text ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        year = parts[0]; month = parts[1]; day = parts[2]
    }
    static func text(_ date: Date) -> String { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date); return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1) }
    var date: Date { Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .now }
    /// The next one from today on. 29 February becomes 1 March in a short year.
    func next(from now: Date = .now) -> Date {
        let calendar = Calendar(identifier: .gregorian), today = calendar.startOfDay(for: now), this = calendar.component(.year, from: now)
        for year in [this, this + 1] { if let found = calendar.date(from: DateComponents(year: year, month: month, day: day)), found >= today { return found } }
        return today
    }
    func days(from now: Date = .now) -> Int { let calendar = Calendar(identifier: .gregorian); return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: next(from: now)).day ?? 0 }
    func age(from now: Date = .now) -> Int { Calendar(identifier: .gregorian).component(.year, from: next(from: now)) - year }
    func words(from now: Date = .now) -> String {
        let left = days(from: now), when = date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "de_DE")))
        return left == 0 ? "Heute! 🎂 Wird \(age(from: now))" : left == 1 ? "\(when) · morgen" : "\(when) · in \(left) Tagen"
    }
}
