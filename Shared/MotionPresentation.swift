import Foundation

enum MotionPresentation {
    static func symbol(_ value:String)->String {
        switch value{case "Auto":"car.fill";case "Fahrrad":"figure.outdoor.cycle";case "Laufen":"figure.run";case "Zu Fuß":"figure.walk";case "Stationär":"figure.stand";default:"figure.stand.questionmark"}
    }
    static func title(_ value:String)->String {value=="Stationär" ? "In Ruhe":value=="Unbekannt" ? "Noch keine Bewegung erkannt":value}
}

/// One set of words for a ride: chat, profile, lock screen and watch.
extension PresencePayload.Ride {
    var symbol: String { Self.symbol(vehicle) }
    static func symbol(_ vehicle: String?) -> String { switch vehicle { case "bus": "bus.fill"; case "tram": "tram.fill"; case "train": "train.side.front.car"; case "unknown": "point.bottomleft.forward.to.point.topright.scurvepath.fill"; default: "car.fill" } }
    static func title(_ vehicle: String?) -> String { switch vehicle { case "bus": "Bus"; case "tram": "Bahn"; case "train": "Zug"; default: "Auto" } }
    private var number: String { line.map { " " + $0 } ?? "" }
    var publicTransport: Bool { ["bus", "tram", "train"].contains(vehicle) }
    /// Behind the name: "fährt gerade Auto".
    var words: String {
        switch vehicle {
        case _ where paused == true: "ist unterwegs, gerade ohne Signal"
        case "bus": "sitzt im Bus" + number
        case "tram": "sitzt in der Bahn" + number
        case "train": "sitzt im Zug" + number
        case "unknown": "ist unterwegs"
        default: standing == true ? "steht gerade im Auto" : "fährt gerade Auto"
        }
    }
    /// "Du" needs its own verbs.
    var ownWords: String { switch vehicle { case "bus": "sitzt im Bus" + number; case "tram": "sitzt in der Bahn" + number; case "train": "sitzt im Zug" + number; case "unknown": "bist unterwegs"; default: standing == true ? "stehst gerade im Auto" : "fährst gerade Auto" } }
    /// For the one who drives.
    var ownTitle: String {
        if arrived != nil { return "Gut angekommen" }
        if paused == true { return "Fahrt macht Pause" }
        switch vehicle { case "bus": return "Bus" + number; case "tram": return "Bahn" + number; case "train": return "Zug" + number; case "unknown": return "Gute Fahrt"; default: return standing == true ? "Kurze Pause" : "Gute Fahrt" }
    }
    var kilometers: String? { distance.map { $0 < 950 ? "\(Int(($0 / 50).rounded()) * 50) m" : ($0 / 1000).formatted(.number.precision(.fractionLength($0 < 100_000 ? 1 : 0)).locale(Locale(identifier: "de_DE"))) + " km" } }
    var pace: String? { guard let speed, standing != true, speed > 1.5 else { return nil }; return "\(Int((speed * 3.6).rounded())) km/h" }
    var minutes: Int? { since.flatMap { ISO8601.date($0) }.map { max(0, Int(Date.now.timeIntervalSince($0) / 60)) } }
    /// Where it goes, or what comes next.
    var way: String? {
        guard publicTransport else { return nil }
        if let nextStop { return "Nächster Halt: " + nextStop }
        return destination.map { "Richtung " + $0 }
    }
    /// A quiet second line: how long, how far, how fast.
    var facts: String { [minutes.map { $0 < 1 ? "gerade los" : "\($0) Min." }, kilometers, pace, late].compactMap { $0 }.joined(separator: " · ") }
    var late: String? { delay.flatMap { publicTransport && $0 >= 2 ? "\($0) Min. später" : nil } }
    private enum ISO8601 { static func date(_ text: String) -> Date? { (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text)) } }
}
