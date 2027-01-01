import Foundation

/// Decides on the watch whether somebody sleeps or is awake again. In doubt it says nothing.
///
/// Apple writes the phases of a night only after getting up. They therefore always mean "awake again". While somebody sleeps
/// there are just the pulse, which the watch measures every few minutes anyway, and the steps that are missing.
enum NapSense {
    struct Piece: Equatable { let start: Date; let end: Date; let asleep: Bool }
    struct Beat: Equatable { let at: Date; let bpm: Double }
    enum Word: Equatable { case asleep(since: Date), awake(at: Date) }
    struct Signs {
        /// What Apple wrote about sleep, and the pulse of the last hours.
        var pieces: [Piece] = [], beats: [Beat] = []
        /// The resting pulse Apple worked out, or what this person usually has at the quietest times.
        var rest: Double?
        /// Steps of the last twenty minutes, and of the last hour.
        var steps = 0, hour = 0
        var charging = false
        var night = false
        /// The other one already sees "asleep".
        var saying = false
    }
    static func judge(_ signs: Signs, now: Date) -> Word? {
        // Up and about, or the watch was taken off and put on its charger.
        if signs.steps >= 25 || signs.saying && signs.charging { return signs.saying ? .awake(at: now) : nil }
        let written = signs.pieces.filter { $0.asleep && $0.end > $0.start && $0.end <= now.addingTimeInterval(60) }.map(\.end).max()
        let from = max(now.addingTimeInterval(-3600), (written ?? .distantPast).addingTimeInterval(600))
        let recent = signs.beats.filter { $0.at >= from && $0.at <= now }.sorted { $0.at < $1.at }
        if let since = calm(signs, recent, now: now, after: (written ?? .distantPast).addingTimeInterval(600)) { return .asleep(since: since) }
        if signs.saying, let written, now.timeIntervalSince(written) < 3 * 3600 { return .awake(at: min(written, now)) }
        return nil
    }
    /// Since when the pulse is as low as it only gets asleep.
    private static func calm(_ signs: Signs, _ recent: [Beat], now: Date, after: Date) -> Date? {
        guard let rest = signs.rest, rest > 30, !signs.charging, signs.hour < 40, signs.steps < 10, recent.count >= 3, let last = recent.last, now.timeIntervalSince(last.at) < 1200 else { return nil }
        // At night lying still is enough. On the sofa in the afternoon the pulse has to fall below the resting value.
        let limit = signs.night ? rest * 1.06 + 1 : rest - 2, need: Double = signs.night ? 1500 : 1800
        guard last.at.timeIntervalSince(recent[0].at) >= need, recent.map(\.bpm).sorted()[recent.count / 2] <= limit, recent.filter({ $0.bpm > limit + 6 }).count <= recent.count / 5 else { return nil }
        var since = last.at
        for beat in signs.beats.sorted(by: { $0.at > $1.at }) where beat.at <= since {
            guard beat.at >= after, since.timeIntervalSince(beat.at) < 2400, beat.bpm <= limit + 6 else { break }
            since = beat.at
        }
        return since
    }
}
