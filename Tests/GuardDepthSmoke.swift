import Foundation

/// Made-up surfaces in front of the Face ID camera: which of them may open a protected picture?
@main enum GuardDepthSmoke {
    static let wide = 240, high = 320, face = GuardDepth.Area(x: 0.25, y: 0.25, width: 0.5, height: 0.42)
    static func room(_ surface: (Double, Double) -> Double?) -> GuardDepth {
        var random = SystemRandomNumberGenerator(), all: [Float] = []
        for y in 0..<high { for x in 0..<wide {
            let u = (Double(x) / Double(wide) - face.x) / face.width * 2 - 1, v = (Double(y) / Double(high) - face.y) / face.height * 2 - 1
            all.append(Float((surface(u, v) ?? 2.2) + Double.random(in: -0.0015...0.0015, using: &random)))
        } }
        return GuardDepth(wide: wide, high: high, metres: all)
    }
    /// A head is rounded in every direction, with a nose in its middle.
    static func head(_ away: Double, turn: Double = 0) -> (Double, Double) -> Double? {
        { u, v in let r = u * u * 0.9 + v * v * 0.8; return r > 1 ? nil : away + 0.035 * r - 0.02 * exp(-(u * u / 0.03 + (v - 0.1) * (v - 0.1) / 0.08)) + turn * u }
    }
    static func main() {
        func check(_ name: String, _ fine: Bool) { precondition(fine, name); print("ok", name) }
        for away in [0.25, 0.35, 0.5] { for turn in [-0.03, 0, 0.03] { check("real face \(away) \(turn)", room(head(away, turn: turn)).judge(face) == .real) } }
        check("too far", room(head(0.9)).judge(face) == .far)
        check("photo", room { _, _ in 0.35 }.judge(face) == .flat)
        check("tilted photo", room { u, v in 0.35 + 0.05 * u - 0.03 * v }.judge(face) == .flat)
        check("slightly bent photo", room { u, _ in 0.35 + 0.006 * u * u }.judge(face) == .flat)
        check("hollow", room { u, v in 0.35 - 0.035 * (u * u + v * v) }.judge(face) != .real)
        check("nothing measured", GuardDepth(wide: wide, high: high, metres: [Float](repeating: .nan, count: wide * high)).judge(face) == .unsure)
        let phone: (Double, Double) -> Double? = { u, v in u > 0.5 && u < 1.1 && v > 0.2 && v < 1.4 ? 0.2 : head(0.38)(u, v) }
        check("phone in front", room(phone).blocked(before: face)); check("nothing in front", !room(head(0.38)).blocked(before: face))
        check("flat thing nearby", room { _, _ in 0.45 }.board(face)); check("face is no board", !room(head(0.35)).board(face)); check("picture on the wall", !room { _, _ in 2 }.board(face))
    }
}
