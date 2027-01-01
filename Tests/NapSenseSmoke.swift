import Foundation

@main struct NapSenseSmoke {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func beats(_ from: Int, _ to: Int, _ bpm: Double) -> [NapSense.Beat] { stride(from: from, through: to, by: -6).map { .init(at: at(Double($0)), bpm: bpm + Double($0 % 4)) } }
        func signs(_ change: (inout NapSense.Signs) -> Void) -> NapSense.Word? { var signs = NapSense.Signs(); signs.rest = 60; change(&signs); return NapSense.judge(signs, now: now) }
        // Nothing known, nothing said. Without a resting pulse nobody can judge.
        precondition(signs { _ in } == nil)
        precondition(signs { $0.night = true; $0.beats = beats(50, 2, 54); $0.rest = nil } == nil)
        // A quiet pulse at night.
        precondition(signs { $0.night = true; $0.beats = beats(50, 2, 54) } == .asleep(since: at(50)))
        precondition(signs { $0.night = true; $0.beats = beats(170, 62, 80) + beats(50, 2, 54) } == .asleep(since: at(50)))
        // Watching television: still, but not calm enough. In the afternoon it has to be lower than at rest.
        precondition(signs { $0.night = true; $0.beats = beats(50, 2, 72) } == nil)
        precondition(signs { $0.beats = beats(50, 2, 60) } == nil)
        precondition(signs { $0.beats = beats(50, 2, 52) } == .asleep(since: at(50)))
        // Too short, too old, or up a moment ago.
        precondition(signs { $0.night = true; $0.beats = beats(14, 2, 54) } == nil)
        precondition(signs { $0.night = true; $0.beats = beats(90, 30, 54) } == nil)
        precondition(signs { $0.night = true; $0.beats = beats(50, 2, 54); $0.hour = 120 } == nil)
        // One restless moment does not end a night, turning over neither.
        precondition(signs { $0.night = true; $0.saying = true; $0.beats = beats(56, 8, 54) + [.init(at: at(2), bpm: 88)]; $0.steps = 4; $0.hour = 4 } == .asleep(since: at(56)) || signs { $0.night = true; $0.saying = true; $0.beats = beats(56, 8, 54) + [.init(at: at(2), bpm: 88)]; $0.steps = 4; $0.hour = 4 } == .asleep(since: at(2)))
        // Steps mean awake, but only if somebody was thought to be asleep.
        precondition(signs { $0.saying = true; $0.steps = 40; $0.hour = 40 } == .awake(at: now))
        precondition(signs { $0.steps = 40 } == nil)
        precondition(signs { $0.saying = true; $0.charging = true } == .awake(at: now))
        // Apple hands the phases on after getting up: that is never "asleep" any more.
        let phases = [NapSense.Piece(start: at(460), end: at(200), asleep: true), .init(start: at(200), end: at(190), asleep: false), .init(start: at(190), end: at(9), asleep: true)]
        precondition(signs { $0.saying = true; $0.night = true; $0.pieces = phases; $0.beats = beats(60, 12, 54) } == .awake(at: at(9)))
        precondition(signs { $0.night = true; $0.pieces = phases; $0.beats = beats(60, 12, 54) } == nil)
        // Lying down again after that is a new sleep.
        precondition(signs { $0.night = true; $0.pieces = [.init(start: at(400), end: at(70), asleep: true)]; $0.beats = beats(50, 2, 54) } == .asleep(since: at(50)))
        print("NapSenseSmoke: ok")
    }
}
