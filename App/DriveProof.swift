import CoreLocation
import Foundation

/// Decides whether somebody really drives. One sensor alone is never enough: indoors a position jumps hundreds of meters, and the motion chip errs as well.
/// Knows only numbers, so invented ways can be tried out (`DriveProofSmoke`).
struct DriveProof {
    enum Chip { case car, maybe, still, foot, bike, unknown }
    struct Fix {
        var at: Date, latitude: Double, longitude: Double, accuracy: Double
        /// Measured by satellites. nil when iOS only guessed the position from Wi-Fi or cell towers.
        var speed: Double?
    }
    private(set) var fixes: [Fix] = []

    /// Wi-Fi positions carry no speed, and iOS says itself how far a speed can be off.
    static func trusted(speed: Double, error: Double, accuracy: Double) -> Double? {
        guard speed >= 0, speed < 100, error >= 0, error <= max(3, speed * 0.4), accuracy >= 0, accuracy <= 65 else { return nil }
        return speed
    }

    mutating func add(_ fix: Fix) {
        guard fix.accuracy >= 0, fix.accuracy <= 200, fixes.last.map({ fix.at > $0.at }) ?? true else { return }
        fixes.append(fix)
        fixes.removeAll { fix.at.timeIntervalSince($0.at) > 150 }
    }
    func pace(at now: Date) -> Double? { fixes.last(where: { $0.speed != nil }).flatMap { now.timeIntervalSince($0.at) < 40 ? $0.speed : nil } }

    /// The measured speed and the way between two positions tell the same story. A jump never does.
    private static func agree(_ a: Fix, _ b: Fix) -> Bool {
        guard let u = a.speed, let v = b.speed, v > 4 else { return false }
        let seconds = b.at.timeIntervalSince(a.at); guard seconds > 0.5, seconds < 45 else { return false }
        let way = (u + v) / 2 * seconds, moved = meters(a, b)
        return abs(moved - way) <= max(way * 0.5, min(40, a.accuracy + b.accuracy))
    }
    static func meters(_ a: Fix, _ b: Fix) -> Double {
        let x = (b.longitude - a.longitude) * cos((a.latitude + b.latitude) / 2 * .pi / 180), y = b.latitude - a.latitude
        return (x * x + y * y).squareRoot() * 111_195
    }

    /// Left a spot and came straight back to it: a street does not do that within two minutes.
    private var bounced: Bool {
        for (i, spot) in fixes.enumerated() {
            var away = false
            for later in fixes[(i + 1)...] { let gap = Self.meters(spot, later); if gap > 150 { away = true } else if away, gap < 70 { return true } }
        }
        return false
    }
    /// The start of a drive. The less the other sensors agree, the longer and faster the measured way has to be.
    func rolling(chip: Chip, still: Bool, doubted: Bool, at now: Date) -> Bool {
        guard chip != .bike, let last = fixes.last, now.timeIntervalSince(last.at) < 40 else { return false }
        let pairs = zip(fixes, fixes.dropFirst()).filter { Self.agree($0, $1) }
        guard let first = pairs.first?.0, let end = pairs.last?.1 else { return false }
        let way = pairs.reduce(0) { $0 + Self.meters($1.0, $1.1) }, far = pairs.map { Self.meters(first, $0.1) }.max() ?? 0
        let top = pairs.compactMap(\.1.speed).max() ?? 0, time = pairs.reduce(0) { $0 + $1.1.at.timeIntervalSince($1.0.at) }
        // Somebody who only jumps back and forth gets nowhere.
        guard far > way * 0.35, !bounced, now.timeIntervalSince(end.at) < 60 else { return false }
        var level = switch chip { case .car: 0; case .maybe: 1; case .unknown: 2; default: 3 }
        if still { level += 1 }        // it lies motionless although it should be rolling
        if doubted { level = 3 }
        return switch level {
        case 0: pairs.count >= 2 && far >= 120 && time >= 8 && top > 4.5
        case 1: pairs.count >= 3 && far >= 200 && time >= 12 && top > 6
        case 2: pairs.count >= 4 && far >= 300 && time >= 20 && top > 7
        default: pairs.count >= 6 && far >= 600 && time >= 30 && top > 9
        }
    }
    /// A proven drive goes on while speed and way keep fitting.
    func stillRolling(at now: Date) -> Bool {
        guard fixes.count >= 2, let last = fixes.last, now.timeIntervalSince(last.at) < 30 else { return false }
        return (last.speed ?? 0) > 4.5 && Self.agree(fixes[fixes.count - 2], last) && !bounced
    }
}
extension DriveProof.Fix {
    init(_ location: CLLocation) {
        self.init(at: location.timestamp, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, accuracy: location.horizontalAccuracy, speed: DriveProof.trusted(location))
    }
}
extension DriveProof {
    static func trusted(_ location: CLLocation) -> Double? {
        #if targetEnvironment(simulator)
        return trusted(speed: location.speed, error: max(0, location.speedAccuracy), accuracy: location.horizontalAccuracy)
        #else
        return trusted(speed: location.speed, error: location.speedAccuracy, accuracy: location.horizontalAccuracy)
        #endif
    }
}
