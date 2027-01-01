import Foundation

/// What happened while nobody looked. The motion chip and the step counter go on writing even when RJ Love was swiped away,
/// so a ride can be continued afterwards instead of beginning anew. Knows only times and steps (`DriveProofSmoke`).
struct RideStory {
    struct Piece { var start: Date; var chip: DriveProof.Chip }
    enum Verdict: Equatable { case riding(since: Date), left(at: Date), unknown }

    /// Somebody walks for good: about two minutes, and still going now. A few steps to a seat or at a stop are none.
    static func walking(steps: Int, lately: Int, seconds: TimeInterval) -> Bool { seconds >= 95 && steps >= 130 && lately >= 45 }

    /// Every stretch on foot of at least a minute and a half. Short halts, like a red light, belong to it.
    static func walks(_ pieces: [Piece], until end: Date) -> [DateInterval] {
        var found: [DateInterval] = [], open: DateInterval?
        for (index, piece) in pieces.enumerated() {
            let stop = max(piece.start, index + 1 < pieces.count ? pieces[index + 1].start : end)
            if piece.chip == .foot { open = DateInterval(start: open?.start ?? piece.start, end: stop) }
            else if let walk = open, piece.chip == .car || stop.timeIntervalSince(walk.end) > 60 { found.append(walk); open = nil }
        }
        if let open { found.append(open) }
        return found.filter { $0.duration >= 90 }
    }
    /// `steps` counts for the stretches of `walks`, in the same order.
    static func judge(_ pieces: [Piece], steps: [Int], from start: Date, until end: Date) -> Verdict {
        let real = zip(walks(pieces, until: end), steps).filter { $0.0.end > start && Double($0.1) >= $0.0.duration * 0.9 }.map(\.0)
        let cars = pieces.enumerated().filter { $0.element.chip == .car }.map { index, piece in DateInterval(start: piece.start, end: max(piece.start, index + 1 < pieces.count ? pieces[index + 1].start : end)) }.filter { $0.end > start && $0.duration >= 20 }
        if let walk = real.first { return .left(at: max(start, walk.start)) }
        if let car = cars.last, end.timeIntervalSince(car.end) < 720 { return .riding(since: start) }
        return end.timeIntervalSince(start) < 720 ? .riding(since: start) : .unknown
    }
}
