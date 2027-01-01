import Foundation

/// What the Face ID camera measured: how far away each point is, in metres, upright like the picture. Zero or "not a number" means it could not tell.
struct GuardDepth {
    let wide: Int, high: Int, metres: [Float]
    /// Where something is, as shares of the picture, with the origin at the top left.
    struct Area: Equatable { var x: Double, y: Double, width: Double, height: Double }
    enum Face: Equatable { case real, far, flat, unsure }

    /// Nobody holds an iPhone farther away to look at a picture. Whoever stands behind is beyond that.
    static let reach = 0.6
    /// A printed or shown face stays within a few millimetres of a plane. Nose, eyes and cheeks of a real one never do.
    static let relief = 0.010, nose = 0.006

    private func at(_ x: Int, _ y: Int) -> Double? { let value = metres[y * wide + x]; return value.isFinite && value > 0.05 && value < 8 ? Double(value) : nil }
    private func points(_ area: Area, across: Int = 26) -> (found: [(x: Double, y: Double, z: Double)], share: Double) {
        var found: [(x: Double, y: Double, z: Double)] = [], asked = 0
        for row in 0..<across { for column in 0..<across {
            let u = (Double(column) + 0.5) / Double(across), v = (Double(row) + 0.5) / Double(across), px = Int((area.x + u * area.width) * Double(wide)), py = Int((area.y + v * area.height) * Double(high))
            guard px >= 0, py >= 0, px < wide, py < high else { continue }
            asked += 1; if let z = at(px, py) { found.append((u * 2 - 1, v * 2 - 1, z)) }
        } }
        return (found, asked == 0 ? 0 : Double(found.count) / Double(asked))
    }
    private static func middle(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.sorted()[values.count / 2] }

    /// How far every point lies behind the plane that fits best. Tilting a photo therefore changes nothing.
    private static func bumps(_ all: [(x: Double, y: Double, z: Double)]) -> [(x: Double, y: Double, z: Double)] {
        var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
        for p in all { let r = [p.x, p.y, 1.0]; for i in 0..<3 { for j in 0..<3 { m[i][j] += r[i] * r[j] }; m[i][3] += r[i] * p.z } }
        for i in 0..<3 {
            let best = (i..<3).max { abs(m[$0][i]) < abs(m[$1][i]) }!; m.swapAt(i, best); guard abs(m[i][i]) > 1e-9 else { return [] }
            for j in 0..<3 where j != i { let f = m[j][i] / m[i][i]; for k in 0..<4 { m[j][k] -= f * m[i][k] } }
        }
        let a = m[0][3] / m[0][0], b = m[1][3] / m[1][1], c = m[2][3] / m[2][2]
        return all.map { ($0.x, $0.y, $0.z - a * $0.x - b * $0.y - c) }
    }

    func distance(_ area: Area) -> Double? {
        let core = Area(x: area.x + area.width * 0.3, y: area.y + area.height * 0.3, width: area.width * 0.4, height: area.height * 0.4), seen = points(core, across: 14)
        return seen.share < 0.3 ? nil : Self.middle(seen.found.map(\.z))
    }
    func judge(_ face: Area) -> Face {
        guard let away = distance(face) else { return .unsure }
        if away > Self.reach { return .far }
        // Only the inside of the face: hair and the room behind it would make every photo look deep.
        let inner = Area(x: face.x + face.width * 0.1, y: face.y + face.height * 0.1, width: face.width * 0.8, height: face.height * 0.8), seen = points(inner)
        let skin = seen.found.filter { abs($0.z - away) < 0.1 && $0.x * $0.x + $0.y * $0.y < 1 }
        guard seen.share > 0.5, skin.count > 200 else { return .unsure }
        let left = Self.bumps(skin), order = left.map(\.z).sorted()
        guard order.count > 200 else { return .unsure }
        let spread = order[order.count * 95 / 100] - order[order.count * 5 / 100]
        let inside = Self.middle(left.filter { abs($0.x) < 0.22 && abs($0.y) < 0.3 }.map(\.z)), sides = [-1.0, 1].compactMap { side in Self.middle(left.filter { $0.x * side > 0.5 && abs($0.y) < 0.45 }.map(\.z)) }
        guard let inside, sides.count == 2 else { return .unsure }
        return spread >= Self.relief && sides[0] - inside >= Self.nose * 0.4 && sides[1] - inside >= Self.nose * 0.4 && (sides[0] + sides[1]) / 2 - inside >= Self.nose ? .real : .flat
    }
    /// Something between the face and this iPhone, like a phone held up to it.
    func blocked(before face: Area) -> Bool {
        guard let away = distance(face) else { return false }
        var close = 0, asked = 0
        for y in stride(from: 0, to: high, by: max(1, high / 48)) { for x in stride(from: 0, to: wide, by: max(1, wide / 36)) { asked += 1; if let z = at(x, y), z < away - 0.09 { close += 1 } } }
        return asked > 0 && Double(close) / Double(asked) > 0.015
    }
    /// A rectangle only counts when it is near and really even: a phone, a tablet, a photo. A picture on the wall does not.
    func board(_ area: Area) -> Bool {
        let inner = Area(x: area.x + area.width * 0.12, y: area.y + area.height * 0.12, width: area.width * 0.76, height: area.height * 0.76), seen = points(inner, across: 14)
        guard seen.share > 0.35, seen.found.count > 40, let away = Self.middle(seen.found.map(\.z)), away < 1 else { return false }
        let order = Self.bumps(seen.found).map { abs($0.z) }.sorted()
        return !order.isEmpty && order[order.count * 85 / 100] < 0.005
    }
}
