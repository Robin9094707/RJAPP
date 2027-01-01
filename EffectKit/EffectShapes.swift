import SwiftUI

/// Shapes and little characters that several effects share.
enum EffectShapes {
    static func round(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Path { Path(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
    static func line(_ points: [CGPoint]) -> Path { Path { $0.addLines(points) } }
    static func curve(_ from: CGPoint, _ over: CGPoint, _ to: CGPoint) -> Path { Path { $0.move(to: from); $0.addQuadCurve(to: to, control: over) } }
    static func spark(_ size: Double) -> Path {
        Path { p in
            let a = size / 2, b = size * 0.07
            p.move(to: CGPoint(x: 0, y: -a)); p.addQuadCurve(to: CGPoint(x: a, y: 0), control: CGPoint(x: b, y: -b)); p.addQuadCurve(to: CGPoint(x: 0, y: a), control: CGPoint(x: b, y: b)); p.addQuadCurve(to: CGPoint(x: -a, y: 0), control: CGPoint(x: -b, y: b)); p.addQuadCurve(to: CGPoint(x: 0, y: -a), control: CGPoint(x: -b, y: -b))
        }
    }
    static func star(_ size: Double) -> Path {
        Path { p in for k in 0..<10 { let r = k % 2 == 0 ? size / 2 : size * 0.22, a = Double(k) / 10 * 2 * .pi - .pi / 2, q = CGPoint(x: cos(a) * r, y: sin(a) * r); if k == 0 { p.move(to: q) } else { p.addLine(to: q) } }; p.closeSubpath() }
    }
    static func flower(_ size: Double, petals: Int = 6) -> Path {
        Path { p in for k in 0..<petals { let a = Double(k) / Double(petals) * 2 * .pi; p.addEllipse(in: CGRect(x: cos(a) * size * 0.27 - size * 0.2, y: sin(a) * size * 0.27 - size * 0.2, width: size * 0.4, height: size * 0.4)) } }
    }
    /// A cloud that stands on y = 0.
    static func cloud(_ size: Double) -> Path {
        Path { p in
            p.addRoundedRect(in: CGRect(x: -size / 2, y: -size * 0.24, width: size, height: size * 0.24), cornerSize: CGSize(width: size * 0.12, height: size * 0.12))
            for (x, y, r) in [(-0.24, -0.24, 0.17), (0.02, -0.33, 0.23), (0.27, -0.22, 0.15)] { p.addEllipse(in: CGRect(x: size * (x - r), y: size * (y - r), width: size * r * 2, height: size * r * 2)) }
        }
    }
    /// Rounded, and a little wider at the bottom: soft as a marshmallow. Stands on y = 0.
    static func pudge(_ size: Double) -> Path {
        Path { p in
            let w = size * 0.56, h = size * 0.9
            p.move(to: CGPoint(x: 0, y: -h))
            p.addCurve(to: CGPoint(x: w, y: -h * 0.34), control1: CGPoint(x: w * 0.72, y: -h), control2: CGPoint(x: w * 0.92, y: -h * 0.72))
            p.addCurve(to: CGPoint(x: 0, y: 0), control1: CGPoint(x: w * 1.1, y: h * 0.02), control2: CGPoint(x: w * 0.55, y: 0))
            p.addCurve(to: CGPoint(x: -w, y: -h * 0.34), control1: CGPoint(x: -w * 0.55, y: 0), control2: CGPoint(x: -w * 1.1, y: h * 0.02))
            p.addCurve(to: CGPoint(x: 0, y: -h), control1: CGPoint(x: -w * 0.92, y: -h * 0.72), control2: CGPoint(x: -w * 0.72, y: -h))
        }
    }
}

extension EffectPainter {
    enum Mood { case awake, happy, asleep }
    /// Eyes, cheeks and a small smile around the middle.
    func face(_ c: GraphicsContext, _ size: Double, _ mood: Mood, ink: Color = Color(chatRGB: 0x5A2A3C), cheeks: Color = Color(chatRGB: 0xFF6F96)) {
        let pen = StrokeStyle(lineWidth: max(1.4, size * 0.045), lineCap: .round), gap = size * 0.25
        for side in [-1.0, 1.0] {
            let x = side * gap
            switch mood {
            case .awake: c.fill(EffectShapes.round(x, 0, size * 0.115, size * 0.15), with: .color(ink)); c.fill(EffectShapes.round(x + size * 0.02, -size * 0.035, size * 0.042, size * 0.05), with: .color(.white))
            case .happy: c.stroke(EffectShapes.curve(CGPoint(x: x - size * 0.075, y: size * 0.02), CGPoint(x: x, y: -size * 0.11), CGPoint(x: x + size * 0.075, y: size * 0.02)), with: .color(ink), style: pen)
            case .asleep: c.stroke(EffectShapes.curve(CGPoint(x: x - size * 0.075, y: -size * 0.01), CGPoint(x: x, y: size * 0.09), CGPoint(x: x + size * 0.075, y: -size * 0.01)), with: .color(ink), style: pen)
            }
            c.fill(EffectShapes.round(side * size * 0.41, size * 0.12, size * 0.2, size * 0.12), with: .color(cheeks.opacity(0.5)))
        }
        c.stroke(EffectShapes.curve(CGPoint(x: -size * 0.075, y: size * 0.1), CGPoint(x: 0, y: size * 0.21), CGPoint(x: size * 0.075, y: size * 0.1)), with: .color(ink), style: pen)
    }
    /// A soft little somebody with arms and feet, standing at the origin.
    func pudgy(_ c: GraphicsContext, _ size: Double, _ light: Color, _ dark: Color, _ mood: Mood, belly: Bool = true) {
        let body = EffectShapes.pudge(size)
        for side in [-1.0, 1.0] { c.fill(EffectShapes.round(side * size * 0.24, -size * 0.01, size * 0.26, size * 0.12), with: .color(dark)) }
        c.fill(body, with: .radialGradient(Gradient(colors: [light.mix(with: .white, by: 0.5), light, dark]), center: CGPoint(x: -size * 0.16, y: -size * 0.68), startRadius: 0, endRadius: size * 0.95))
        if belly {
            c.fill(EffectShapes.round(0, -size * 0.26, size * 0.66, size * 0.44), with: .color(.white.opacity(0.28)))
            // Two small rolls and a belly button.
            let pen = StrokeStyle(lineWidth: size * 0.018, lineCap: .round)
            for side in [-1.0, 1.0] { c.stroke(EffectShapes.curve(CGPoint(x: side * size * 0.52, y: -size * 0.42), CGPoint(x: side * size * 0.42, y: -size * 0.36), CGPoint(x: side * size * 0.34, y: -size * 0.4)), with: .color(dark.mix(with: .black, by: 0.15).opacity(0.7)), style: pen) }
            c.fill(EffectShapes.round(0, -size * 0.2, size * 0.045, size * 0.06), with: .color(dark.mix(with: .black, by: 0.2).opacity(0.7)))
        }
        c.fill(EffectShapes.round(-size * 0.22, -size * 0.77, size * 0.2, size * 0.09), with: .color(.white.opacity(0.45)))
        var head = c; head.translateBy(x: 0, y: -size * 0.58); face(head, size * 0.72, mood)
    }
    func moved(_ c: GraphicsContext, _ x: Double, _ y: Double, turn: Double = 0, x sx: Double = 1, y sy: Double = 1, opacity: Double = 1) -> GraphicsContext {
        var copy = c; copy.opacity *= max(0, min(1, opacity)); copy.translateBy(x: x, y: y); copy.rotate(by: .radians(turn)); copy.scaleBy(x: sx, y: sy); return copy
    }
    /// Comes a little too far and settles.
    func pop(_ t: Double, _ length: Double = 0.55) -> Double { guard t > 0 else { return 0 }; let q = min(1, t / length) - 1; return 1 + 2.7 * q * q * q + 1.7 * q * q }
    func ease(_ t: Double) -> Double { let q = max(0, min(1, t)); return q * q * (3 - 2 * q) }
    func veil(_ c: GraphicsContext, _ s: CGSize, _ colors: [Color], _ opacity: Double) { c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: colors.map { $0.opacity(opacity) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height))) }
    func glossyHeart(_ c: GraphicsContext, _ size: Double, _ top: Color = Color(chatRGB: 0xFF8BA8), _ bottom: Color = Color(chatRGB: 0xE02757)) {
        c.fill(Self.heart(size), with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: 0, y: -size / 2), endPoint: CGPoint(x: 0, y: size / 2)))
        c.fill(EffectShapes.round(-size * 0.23, -size * 0.25, size * 0.2, size * 0.13), with: .color(.white.opacity(0.45)))
    }
    /// Small hearts that float up from a place.
    func risingHearts(_ c: GraphicsContext, _ t: Double, from: CGPoint, wide: Double, high: Double, count: Int = 14, every: Double = 2.2, opacity: Double = 1) {
        for i in 0..<count {
            let begin = r(i, 40) * every, age = (t - begin).truncatingRemainder(dividingBy: every); guard t > begin else { continue }
            let q = age / every, p = moved(c, from.x + (r(i, 41) - 0.5) * wide + sin(age * 2.4 + r(i, 42) * 6) * 13, from.y - q * high, turn: sin(age * 2 + Double(i)) * 0.3, opacity: opacity * min(1, q * 6) * min(1, (1 - q) * 2.5))
            p.fill(Self.heart(11 + r(i, 43) * 17), with: .color([Color(chatRGB: 0xFF5C86), Color(chatRGB: 0xFF9AB5), Color(chatRGB: 0xE8315F)][i % 3]))
        }
    }
    func caption(_ c: GraphicsContext, _ words: String, _ x: Double, _ y: Double, size: Double, color: Color = .white, shadow: Color = Color(chatRGB: 0xC22B5C), opacity: Double = 1, scale: Double = 1, turn: Double = 0) {
        // White means a light scene: there the letters take the strong colour and get a white rim, so they stay readable over any message.
        let light = color == .white, text = Text(words).font(.system(size: size, weight: .heavy, design: .rounded))
        var p = moved(c, x, y, turn: turn, x: scale, y: scale, opacity: opacity)
        if light { var rim = p; rim.addFilter(.shadow(color: .white, radius: 2.5)); rim.addFilter(.shadow(color: .white, radius: 3)); rim.drawLayer { l in for k in 0..<8 { let a = Double(k) / 8 * 2 * .pi; l.draw(text.foregroundStyle(.white), at: CGPoint(x: cos(a) * 2.2, y: sin(a) * 2.2)) } } }
        else { p.addFilter(.shadow(color: shadow.opacity(0.9), radius: 5, y: 2)) }
        p.draw(text.foregroundStyle(light ? shadow : color), at: .zero)
    }
}
