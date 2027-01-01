import Foundation

@main struct NapSenseSmoke {
    static func main() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func piece(_ from: Double, _ to: Double, _ asleep: Bool = true) -> NapSense.Piece { .init(start: now.addingTimeInterval(-from * 60), end: now.addingTimeInterval(-to * 60), asleep: asleep) }
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        // Nothing known, nothing said.
        precondition(NapSense.judge([], steps: 0, now: now) == nil)
        precondition(NapSense.judge([piece(40, 2, false)], steps: 0, now: now) == nil)
        // Asleep, in several phases with a short gap between them.
        precondition(NapSense.judge([piece(40, 20), piece(20, 3)], steps: 0, now: now) == .asleep(since: at(40)))
        precondition(NapSense.judge([piece(50, 30), piece(25, 3)], steps: 0, now: now) == .asleep(since: at(50)))
        // Another sleep hours before does not count.
        precondition(NapSense.judge([piece(600, 200), piece(25, 3)], steps: 0, now: now) == .asleep(since: at(25)))
        // Too short, or too long ago.
        precondition(NapSense.judge([piece(6, 3)], steps: 0, now: now) == nil)
        precondition(NapSense.judge([piece(90, 30)], steps: 0, now: now) == nil)
        precondition(NapSense.judge([piece(900, 400)], steps: 300, now: now) == nil)
        // Walking about means awake. Turning over once does not.
        precondition(NapSense.judge([piece(60, 10)], steps: 40, now: now) == .awake(at: now))
        precondition(NapSense.judge([piece(60, 10)], steps: 6, now: now) == .asleep(since: at(60)))
        precondition(NapSense.judge([piece(60, 20), piece(20, 5, false)], steps: 0, now: now) == .awake(at: at(5)))
        precondition(NapSense.judge([piece(60, 8), piece(8, 5, false)], steps: 0, now: now) == .asleep(since: at(60)))
        print("NapSenseSmoke: ok")
    }
}
