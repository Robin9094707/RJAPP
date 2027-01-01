import Foundation

/// Works out how far above the entrance somebody is, from the air pressure and from knowing when they were last outdoors.
///
/// The weather moves the pressure too, but slowly. Stairs and lifts are quick. So only quick changes count, and slow ones are forgotten.
/// Metres are always honest. A floor is only named when the metres really fit one.
struct FloorGauge: Codable, Equatable {
    struct Reading: Equatable { let level: Int?, height: Double, sure: Bool, inside: Bool }
    /// An ordinary storey. Old houses have more, so the metres must come close.
    static let storey = 3.1

    /// The entrance is known: somebody was outdoors and has been followed since.
    private(set) var known = false
    private(set) var inside = false
    /// A part of the way is only known from counted stairs.
    private(set) var blurred = false
    private(set) var settled = 0.0
    private(set) var latitude = 0.0, longitude = 0.0
    private var weak = 0
    private var proof: Spot?
    private var window: [Sample] = []
    private var climb: Double?
    struct Spot: Codable, Equatable { let latitude, longitude, at: Double }
    private struct Sample: Codable, Equatable { let at, altitude: Double }
    private enum CodingKeys: String, CodingKey { case known, inside, blurred, settled, latitude, longitude }

    var height: Double { settled + (climb.flatMap { start in window.last.map { $0.altitude - start } } ?? 0) }
    var climbing: Bool { climb != nil }

    /// A new value of the barometer. Returns false when so much time is missing that only counted stairs can help.
    @discardableResult mutating func sample(_ at: Double, _ altitude: Double) -> Bool {
        if let last = window.last, at - last.at > 6 {
            // The app slept. For a few minutes the weather hardly matters, so the difference is a real way up or down.
            finish()
            let moved = altitude - last.altitude, short = at - last.at <= 600
            window = [Sample(at: at, altitude: altitude)]
            if short, abs(moved) >= 1.8 { settled += moved }
            return short
        }
        if let last = window.last, at <= last.at { return true }
        window.append(Sample(at: at, altitude: altitude))
        while window.count > 2, at - window[0].at > 8 { window.removeFirst() }
        let span = at - window[0].at
        guard span >= 4 else { return true }
        let rate = (altitude - window[0].altitude) / span
        if climb == nil, abs(rate) >= 0.09 { climb = window[0].altitude }
        else if climb != nil, abs(rate) < 0.04 { finish() }
        return true
    }
    private mutating func finish() { settled = height; climb = nil }
    /// The barometer starts again from zero.
    mutating func restart() { finish(); window = [] }
    /// Stairs counted by the iPhone while the barometer was silent. A lift is missing there.
    mutating func stairs(_ net: Int) { guard net != 0 else { return }; settled += Double(net) * Self.storey; blurred = true }

    /// A good satellite position while walking: this is the ground, and everything is measured from here.
    mutating func outdoors(_ latitude: Double, _ longitude: Double, at: Double) {
        weak = 0
        if known, abs(height) > 2 {
            // Upstairs at a window a position can look just as good. Only a real way outdoors counts then.
            guard let first = proof, at - first.at < 90 else { proof = Spot(latitude: latitude, longitude: longitude, at: at); return }
            guard Self.meters(first.latitude, first.longitude, latitude, longitude) >= 25 else { return }
        }
        proof = nil; known = true; inside = false; blurred = false; settled = 0; self.latitude = latitude; self.longitude = longitude
        if climb != nil { climb = window.last?.altitude }
    }
    /// The satellites are gone although they were asked for. Twice in a row means walls and a roof.
    mutating func covered() { weak += 1; if weak >= 2, known { inside = true } }
    /// In a car, in a train or far away from the last entrance: nothing is known anymore.
    mutating func lost() { let keep = window; self = FloorGauge(); window = keep }
    func far(_ latitude: Double, _ longitude: Double, accuracy: Double) -> Bool { known && Self.meters(self.latitude, self.longitude, latitude, longitude) > 250 + accuracy }

    var reading: Reading? {
        guard known else { return nil }
        let height = height, level = Int((height / Self.storey).rounded()), off = abs(height - Double(level) * Self.storey)
        // A hill is no house: without walls a height alone says nothing until it is a whole storey.
        let within = inside || abs(height) >= 2.5
        guard within else { return nil }
        if blurred { return Reading(level: level, height: height, sure: false, inside: true) }
        if level == 0 { return Reading(level: abs(height) < 1.2 ? 0 : nil, height: height, sure: abs(height) < 1.2, inside: true) }
        let fits = off <= 1
        return Reading(level: fits ? level : nil, height: height, sure: fits && abs(level) <= 5 && climb == nil, inside: true)
    }
    static func meters(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let y = (c - a) * 111_195, x = (d - b) * 111_195 * cos(a * .pi / 180)
        return (x * x + y * y).squareRoot()
    }
}
