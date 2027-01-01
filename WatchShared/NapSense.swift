import Foundation

/// Decides from what the Apple Watch wrote into Health whether somebody sleeps or is awake again. In doubt it says nothing.
enum NapSense {
    struct Piece: Equatable { let start: Date; let end: Date; let asleep: Bool }
    enum Word: Equatable { case asleep(since: Date), awake(at: Date) }
    /// `steps`: how many since the last sleep ended, and when they were counted.
    static func judge(_ pieces: [Piece], steps: Int, now: Date) -> Word? {
        let known = pieces.filter { $0.end > $0.start && $0.start <= now }.sorted { $0.start < $1.start }
        guard let last = known.last(where: \.asleep), now.timeIntervalSince(last.end) < 6 * 3600 else { return nil }
        // Up and about, or the watch itself saw somebody lie awake for a while.
        if steps >= 25 { return .awake(at: now) }
        if let after = known.last, !after.asleep, after.end > last.end, after.end.timeIntervalSince(max(after.start, last.end)) >= 600 { return .awake(at: after.end) }
        // Health hands sleep on late. Older than this nobody knows whether it still goes on.
        guard now.timeIntervalSince(last.end) < 25 * 60 else { return nil }
        // Short gaps belong to the same sleep.
        var since = last.start
        for piece in known.reversed() where piece.asleep && piece.start < since && since.timeIntervalSince(piece.end) < 1200 { since = piece.start }
        guard last.end.timeIntervalSince(since) >= 300 else { return nil }
        return .asleep(since: max(since, now.addingTimeInterval(-23 * 3600)))
    }
}
