import SwiftUI

/// The twenty effects of 13.14. Each is drawn from the elapsed time alone.
extension EffectPainter {
    func drawFresh(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = Double(s.width), h = Double(s.height), end = seconds, v = fade(t, end), mid = CGPoint(x: w / 2, y: h * 0.42)
        let rose = Color(chatRGB: 0xFF8FB0), deep = Color(chatRGB: 0xE85A86)
        switch effect {

        // MARK: Love

        case .cupid:
            let hit = 1.25, size = min(w * 0.5, 210), after = max(0, t - hit), shake = exp(-4 * after) * sin(after * 26) * (after > 0 ? 1 : 0)
            veil(c, s, [Color(chatRGB: 0xFFD3DF), Color(chatRGB: 0xFF9DB7)], 0.35 * v)
            let fly = min(1, max(0, (t - 0.85) / (hit - 0.85))), from = CGPoint(x: -w * 0.75, y: -h * 0.16), x = mid.x + from.x * (1 - fly), y = mid.y + from.y * (1 - fly), turn = atan2(-from.y, -from.x)
            func arrow(_ c: GraphicsContext, tip: Bool) {
                let p = moved(c, x, y, turn: turn + shake * 0.06, opacity: v), long = size * 0.92
                let gold = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(chatRGB: 0xFFE9A8), Color(chatRGB: 0xE0A12E)]), startPoint: CGPoint(x: 0, y: -4), endPoint: CGPoint(x: 0, y: 4))
                if tip {
                    p.fill(Path(roundedRect: CGRect(x: size * 0.3, y: -3.5, width: long - size * 0.3, height: 7), cornerRadius: 3), with: gold)
                    glossyHeart(moved(p, long + 12, 0, turn: .pi / 2), 42, Color(chatRGB: 0xFFE07A), Color(chatRGB: 0xE59A25))
                } else {
                    p.fill(Path(roundedRect: CGRect(x: -long, y: -3.5, width: long, height: 7), cornerRadius: 3), with: gold)
                    for k in 0..<4 { for side in [-1.0, 1.0] { let at = -long + Double(k) * 12; p.stroke(EffectShapes.line([CGPoint(x: at + 10, y: 0), CGPoint(x: at - 10, y: side * 17)]), with: .color(k % 2 == 0 ? .white : Color(chatRGB: 0xFFC2D2)), style: StrokeStyle(lineWidth: 7, lineCap: .round)) } }
                }
            }
            if t > 0.85 { arrow(c, tip: false) }
            let grow = pop(t, 0.6) * (1 + 0.14 * shake)
            var big = moved(c, mid.x, mid.y, turn: shake * 0.08, x: grow, y: grow, opacity: v); big.addFilter(.shadow(color: Color(chatRGB: 0xE8315F).opacity(0.5), radius: 22)); big.drawLayer { glossyHeart($0, size) }
            if t > 0.85 { arrow(c, tip: true) }
            for i in 0..<44 where after > 0 {
                let a = r(i, 0) * 2 * .pi, out = 1 - exp(-2.4 * after), reach = w * (0.25 + 0.5 * r(i, 1)), life = max(0, 1 - after / 3.2)
                let p = moved(c, mid.x + cos(a) * reach * out, mid.y + sin(a) * reach * 0.9 * out + 42 * after * after, turn: after * (r(i, 2) - 0.5) * 3, opacity: life * v)
                p.fill(Self.heart(9 + r(i, 3) * 19), with: .color([Color(chatRGB: 0xFF5C86), Color(chatRGB: 0xFFD27A), Color(chatRGB: 0xFFA3B8)][i % 3]))
            }

        case .iloveyou:
            veil(c, s, [Color(chatRGB: 0x2B0718), Color(chatRGB: 0x5A1233)], 0.84 * v)
            for i in 0..<46 { let a = 1.2 + r(i, 2) * 2.6; c.fill(EffectShapes.round(r(i, 0) * w, r(i, 1) * h, a, a), with: .color(Color(chatRGB: 0xFFC7D6).opacity(v * (0.25 + 0.7 * abs(sin(t * (1 + r(i, 3) * 2) + Double(i))))))) }
            let rows = ["Ich", "liebe", "dich"], big = min(w * 0.235, h * 0.15)
            for (k, word) in rows.enumerated() {
                let q = ease((t - 0.25 - Double(k) * 0.75) / 0.85); guard q > 0 else { continue }
                let y = mid.y + (Double(k) - 1) * big * 1.06
                let line = c.resolve(Text(word).font(.system(size: big, weight: .bold, design: .serif)).italic().foregroundStyle(.linearGradient(colors: [Color(chatRGB: 0xFFF0F4), Color(chatRGB: 0xFF8FB0)], startPoint: .top, endPoint: .bottom))), box = line.measure(in: CGSize(width: w * 2, height: h)), left = mid.x - box.width / 2 - 20, reach = (box.width + 40) * q
                // Written from left to right, with a light at the tip of the pen.
                var pen = c; pen.opacity = v; pen.clip(to: Path(CGRect(x: left, y: y - box.height, width: reach, height: box.height * 2))); pen.addFilter(.shadow(color: Color(chatRGB: 0xFF4F86), radius: 14)); pen.drawLayer { $0.draw(line, at: CGPoint(x: mid.x, y: y)) }
                if q < 1 { let p = moved(c, left + reach, y + sin(q * 22) * big * 0.24, turn: t * 3, opacity: v); p.fill(EffectShapes.spark(54), with: .color(.white)); p.fill(EffectShapes.round(0, 0, 60, 60), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFB3C9).opacity(0.8), .clear]), center: .zero, startRadius: 0, endRadius: 30)) }
            }
            let a = t - 2.7
            if a > 0 { let beat = 1 + 0.08 * max(0, sin(a * 2 * .pi * 1.1)), p = moved(c, mid.x, mid.y + big * 2.35, x: pop(a) * beat, y: pop(a) * beat, opacity: v); glossyHeart(p, big * 0.95); risingHearts(c, a, from: CGPoint(x: mid.x, y: h * 0.95), wide: w, high: h * 0.85, count: 24, opacity: v) }

        case .forever:
            veil(c, s, [Color(chatRGB: 0x120A2E), Color(chatRGB: 0x3A1246)], 0.84 * v)
            let size = min(w * 0.4, h * 0.34)
            func point(_ a: Double) -> CGPoint { let d = 1 + pow(sin(a), 2); return CGPoint(x: mid.x + size * cos(a) / d, y: mid.y + size * 1.15 * sin(a) * cos(a) / d) }
            let full = ease(t / 2), steps = 120
            let way = Path { p in p.move(to: point(-.pi / 2)); for k in 1...steps { p.addLine(to: point(-.pi / 2 + 2 * .pi * full * Double(k) / Double(steps))) } }
            let paint = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(chatRGB: 0xFF6E92), Color(chatRGB: 0xFFC2D8), Color(chatRGB: 0x9A7BFF)]), startPoint: CGPoint(x: mid.x - size, y: mid.y), endPoint: CGPoint(x: mid.x + size, y: mid.y))
            var blur = c; blur.opacity = 0.75 * v; blur.addFilter(.blur(radius: 15)); blur.drawLayer { $0.stroke(way, with: paint, style: StrokeStyle(lineWidth: 26, lineCap: .round)) }
            var line = c; line.opacity = v; line.stroke(way, with: paint, style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round)); line.stroke(way, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            // Two hearts run along it for ever.
            for k in 0..<2 {
                for trail in 0..<9 { let a = -.pi / 2 + 2 * .pi * full * (k == 0 ? 1 : t < 2 ? 0 : 1) + max(0, t - 2) * 2.1 + Double(k) * .pi - Double(trail) * 0.07; guard t > 2 || k == 0 else { continue }; let at = point(a), p = moved(c, at.x, at.y, opacity: v * (1 - Double(trail) / 9)); if trail == 0 { glossyHeart(p, 34, .white, k == 0 ? Color(chatRGB: 0xFF6E92) : Color(chatRGB: 0xA78BFF)) } else { p.fill(EffectShapes.round(0, 0, 11 - Double(trail), 11 - Double(trail)), with: .color(.white.opacity(0.5))) } }
            }
            for i in 0..<40 { let age = (t * 0.6 + r(i, 0)).truncatingRemainder(dividingBy: 1), at = point(r(i, 1) * 2 * .pi), p = moved(c, at.x + (r(i, 2) - 0.5) * 90 * age, at.y - age * 80, opacity: v * full * sin(age * .pi)); p.fill(EffectShapes.spark(5 + r(i, 3) * 11), with: .color(i % 2 == 0 ? Color(chatRGB: 0xFFD3E0) : Color(chatRGB: 0xD5C7FF))) }
            if t > 2.1 { let q = ease((t - 2.1) / 0.8); var p = c; p.opacity = q * v; p.addFilter(.shadow(color: Color(chatRGB: 0x9A7BFF), radius: 10)); p.draw(Text("Für immer wir zwei").font(.system(size: min(30, w * 0.075), weight: .semibold, design: .serif)).italic().foregroundStyle(.white), at: CGPoint(x: mid.x, y: mid.y + size * 0.78 + 12 * (1 - q))) }

        case .heartrain:
            // They fall, bounce once and pile up at the bottom.
            let count = 74, columns = 9
            for i in 0..<count {
                let size = 34 + r(i, 1) * 30, age = t - Double(i) * 0.034 - r(i, 0) * 0.15; guard age > 0 else { continue }
                let x = w * (Double(i % columns) + 0.5 + (r(i, 2) - 0.5) * 0.8) / Double(columns), floor = h - 16 - Double(i / columns) * 27 - r(i, 3) * 8, drop = floor + 60, fall = 0.5 * h * 2.1 * age * age
                var y = fall - 60, squash = 0.0
                if fall > drop { let b = age - sqrt(2 * drop / (h * 2.1)), hop = 130 + r(i, 5) * 60.0, air = 2 * hop / (h * 2.1); y = b < air ? floor - (hop * b - 0.5 * h * 2.1 * b * b) : floor; squash = exp(-9 * b) * 0.28 }
                glossyHeart(moved(c, x, y, turn: (r(i, 4) - 0.5) * 1.3 + (fall > drop ? 0 : sin(age * 5) * 0.2), x: 1 + squash, y: 1 - squash, opacity: fade(t, end, 0.9)), size, [Color(chatRGB: 0xFF8BA8), Color(chatRGB: 0xFFB9C9), Color(chatRGB: 0xFF7A7A)][i % 3], [Color(chatRGB: 0xE02757), Color(chatRGB: 0xFF6E92), Color(chatRGB: 0xC8193F)][i % 3])
            }

        case .magnet:
            let clack = 1.7, size = min(w * 0.3, 128), q = min(1, t / clack), pull = pow(q, 4), after = max(0, t - clack), ring = after > 0 ? exp(-3.2 * after) * cos(after * 19) : 0
            veil(c, s, [Color(chatRGB: 0xFFE0EA), Color(chatRGB: 0xE4DCFF)], 0.5 * v)
            let gap = size * 0.43 + (w * 0.5 - size * 0.25) * (1 - pull) * 0.72 + ring * 9
            if after == 0 {
                for k in 0..<5 { let lift = (Double(k) - 2) * 34 * (1 - pull * 0.5); var line = Path(); line.move(to: CGPoint(x: mid.x - gap, y: mid.y)); line.addCurve(to: CGPoint(x: mid.x + gap, y: mid.y), control1: CGPoint(x: mid.x - gap * 0.4, y: mid.y + lift * 1.6), control2: CGPoint(x: mid.x + gap * 0.4, y: mid.y + lift * 1.6)); c.stroke(line, with: .color(Color(chatRGB: 0xC46BFF).opacity((0.25 + 0.5 * pull) * v)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [7, 9], dashPhase: -t * 50)) }
            } else {
                let flash = max(0, 1 - after / 0.35); if flash > 0 { c.fill(EffectShapes.round(mid.x, mid.y, w, w), with: .radialGradient(Gradient(colors: [.white.opacity(flash), .clear]), center: mid, startRadius: 0, endRadius: w / 2)) }
                for k in 0..<3 { let o = after - Double(k) * 0.16; if o > 0, o < 1 { c.stroke(EffectShapes.round(mid.x, mid.y, size * 1.5 + o * w * 0.9, size * 1.5 + o * w * 0.9), with: .color(Color(chatRGB: k % 2 == 0 ? 0xFF6E92 : 0x9A7BFF).opacity((1 - o) * 0.7)), lineWidth: 4) } }
                risingHearts(c, after, from: CGPoint(x: mid.x, y: mid.y - size * 0.3), wide: size * 2.4, high: h * 0.36, count: 24, every: 1.7, opacity: v)
            }
            for side in [-1.0, 1.0] {
                let p = moved(c, mid.x + side * gap, mid.y + sin(t * 3 + side) * 5 * (1 - pull), turn: -side * (0.16 * pull + 0.05 * sin(t * 11) * (after > 0 ? 0 : pull)), x: 1 - ring * 0.1, y: 1 + ring * 0.1, opacity: v * min(1, t / 0.3))
                glossyHeart(p, size, side < 0 ? Color(chatRGB: 0xFF9AB5) : Color(chatRGB: 0xBBA4FF), side < 0 ? Color(chatRGB: 0xE8315F) : Color(chatRGB: 0x6E4BE8)); face(moved(p, 0, -size * 0.05), size * 0.62, after > 0 ? .happy : .awake, ink: Color(chatRGB: 0x4A1630))
            }

        // MARK: Cuddling

        case .snuggle:
            veil(c, s, [Color(chatRGB: 0xFFE8D8), Color(chatRGB: 0xFFC2CF)], 0.62 * v)
            let size = min(w * 0.46, h * 0.34), q = ease(t / 1.25), after = max(0, t - 1.15), press = after > 0 ? 0.09 * (1 - exp(-4 * after)) + 0.07 * exp(-3 * after) * sin(after * 15) : 0, floor = mid.y + size * 0.55
            c.fill(EffectShapes.round(mid.x, floor, size * 2.3, size * 0.2), with: .color(Color(chatRGB: 0x9A3F5A).opacity(0.16 * v)))
            c.fill(EffectShapes.round(mid.x, mid.y, size * 3.4, size * 3.4), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFF6D9).opacity(0.85 * v * q), .clear]), center: mid, startRadius: 0, endRadius: size * 1.7))
            for side in [-1.0, 1.0] {
                let sway = sin(t * 1.9) * 0.045 * min(1, after), hop = abs(sin(min(t, 1.25) * 8)) * 16 * (1 - q)
                let p = moved(c, mid.x + side * (size * 0.42 + w * 0.6 * (1 - q)), floor - hop, turn: -side * 0.13 * q + sway, x: 1 - press, y: 1 + press * 0.8, opacity: v)
                pudgy(p, size, side < 0 ? rose : Color(chatRGB: 0xB9A4FF), side < 0 ? deep : Color(chatRGB: 0x8468E0), after > 0.15 ? .asleep : .awake)
                // An arm around the other one.
                if after > 0 { let long = size * 0.34 * ease(after / 0.5); p.stroke(EffectShapes.curve(CGPoint(x: -side * size * 0.3, y: -size * 0.36), CGPoint(x: -side * (size * 0.3 + long * 0.6), y: -size * 0.27), CGPoint(x: -side * (size * 0.3 + long), y: -size * 0.38)), with: .color(side < 0 ? Color(chatRGB: 0xF27A9F) : Color(chatRGB: 0x9A80EE)), style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round)) }
            }
            if after > 0 { let b = 1 + 0.1 * max(0, sin(t * 6)); glossyHeart(moved(c, mid.x, floor - size * 1.16 - 6 * sin(t * 2), x: pop(after) * b, y: pop(after) * b, opacity: v), size * 0.3); risingHearts(c, after, from: CGPoint(x: mid.x, y: floor - size * 0.9), wide: size * 2, high: h * 0.34, count: 16, opacity: v) }

        case .blanket:
            // Two are already lying there, the knitted blanket is pulled up over them.
            let up = ease((t - 0.5) / 1.5) * (1 - ease((t - end + 0.7) / 0.7)), rise = ease(t / 0.8) * (1 - ease((t - end + 0.6) / 0.6)), edge = h - h * 0.4 * up, size = min(w * 0.44, h * 0.3)
            veil(c, s, [Color(chatRGB: 0x2A2350), Color(chatRGB: 0x6B4A6E)], 0.6 * v)
            for side in [-1.0, 1.0] { let breath = 1 + 0.018 * sin(t * 2 + side); pudgy(moved(c, mid.x + side * size * 0.43, h * 0.6 + (1 - rise) * h * 0.5 + size * 0.34, turn: -side * 0.15, x: breath, y: 2 - breath, opacity: v), size, side < 0 ? rose : Color(chatRGB: 0xFFD7A8), side < 0 ? deep : Color(chatRGB: 0xE9A765), up > 0.75 ? .asleep : .awake, belly: false) }
            func top(_ x: Double) -> Double { edge + sin(x / w * 9 + t * 1.3) * 7 + sin(x / w * 4) * 9 }
            let cloth = Path { p in p.move(to: CGPoint(x: 0, y: h + 20)); for k in 0...30 { let x = w * Double(k) / 30; p.addLine(to: CGPoint(x: x, y: top(x))) }; p.addLine(to: CGPoint(x: w, y: h + 20)); p.closeSubpath() }
            if up > 0.01 {
                var wool = c; wool.opacity = min(1, v * 1.5); wool.addFilter(.shadow(color: .black.opacity(0.35), radius: 12, y: -3))
                wool.drawLayer { l in
                    l.fill(cloth, with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xF7A6B4), Color(chatRGB: 0xD9607F)]), startPoint: CGPoint(x: 0, y: edge), endPoint: CGPoint(x: 0, y: h)))
                    l.clip(to: cloth)
                    let cell = 17.0, across = Int(w / cell) + 1, down = Int(h * 0.42 / 13) + 2
                    var light = Path(), white = Path()
                    for row in 0..<down { for col in 0..<across {
                        let x = Double(col) * cell + cell / 2, y = top(x) + 32 + Double(row) * 13
                        // Little hearts are knitted into it.
                        let a = col % 9, b = row % 11, heart = ["011011000", "111111100", "111111100", "011111000", "001110000", "000100000"], inside = b < 6 && Array(heart[b])[a] == "1"
                        let stitch = Path { $0.move(to: CGPoint(x: x - 6, y: y - 5)); $0.addLine(to: CGPoint(x: x, y: y + 4)); $0.addLine(to: CGPoint(x: x + 6, y: y - 5)) }
                        if inside { white.addPath(stitch) } else { light.addPath(stitch) }
                    } }
                    l.stroke(light, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 4.6, lineCap: .round, lineJoin: .round)); l.stroke(white, with: .color(Color(chatRGB: 0xFFF3E6)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    let seam = Path { p in for k in 0...30 { let x = w * Double(k) / 30, q = CGPoint(x: x, y: top(x) + 9); if k == 0 { p.move(to: q) } else { p.addLine(to: q) } } }
                    l.stroke(seam, with: .color(Color(chatRGB: 0xFFE3DA)), lineWidth: 19); l.stroke(seam, with: .color(Color(chatRGB: 0xE79AA8)), style: StrokeStyle(lineWidth: 11, lineCap: .round, dash: [2, 13]))
                }
            }
            if t > 2.1 { for k in 0..<4 { let q = ((t - 2.1) / 2.4 + Double(k) / 4).truncatingRemainder(dividingBy: 1); caption(c, "z", mid.x + size * 0.5 + q * 60 + sin(q * 7) * 10, h * 0.6 - size * 0.62 - q * h * 0.24, size: 20 + q * 24, color: Color(chatRGB: 0xE7DEFF), shadow: Color(chatRGB: 0x4A3A80), opacity: v * sin(q * .pi), turn: 0.2) } }

        case .bearhug:
            let size = min(w * 0.58, h * 0.36), up = pop(t, 0.7), hug = ease((t - 0.65) / 0.55), after = max(0, t - 1.1), squeeze = after > 0 ? 0.045 * max(0, sin(after * 2 * .pi / 0.9 + 1.2)) : 0
            let fur = Color(chatRGB: 0xC98B5B), dark = Color(chatRGB: 0x9A6038), cream = Color(chatRGB: 0xFFE6C9), y = mid.y - size * 0.08 + (1 - up) * h * 0.7
            veil(c, s, [Color(chatRGB: 0xFFF0DA), Color(chatRGB: 0xFFD0B0)], 0.55 * v)
            let p = moved(c, mid.x, y, x: 1 + squeeze, y: 1 - squeeze, opacity: v)
            p.fill(EffectShapes.round(0, size * 0.62, size * 1.24, size * 1.1), with: .radialGradient(Gradient(colors: [fur, dark]), center: CGPoint(x: 0, y: size * 0.4), startRadius: 0, endRadius: size * 0.8)); p.fill(EffectShapes.round(0, size * 0.66, size * 0.8, size * 0.76), with: .color(cream.opacity(0.85)))
            for side in [-1.0, 1.0] { p.fill(EffectShapes.round(side * size * 0.36, -size * 0.37, size * 0.3, size * 0.3), with: .color(dark)); p.fill(EffectShapes.round(side * size * 0.36, -size * 0.36, size * 0.17, size * 0.17), with: .color(Color(chatRGB: 0xFFB9A8))) }
            p.fill(EffectShapes.round(0, -size * 0.06, size * 0.98, size * 0.84), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xE3AC7B), fur, dark]), center: CGPoint(x: -size * 0.14, y: -size * 0.26), startRadius: 0, endRadius: size * 0.72))
            p.fill(EffectShapes.round(0, size * 0.1, size * 0.42, size * 0.31), with: .color(cream)); p.fill(EffectShapes.round(0, size * 0.03, size * 0.14, size * 0.1), with: .color(Color(chatRGB: 0x4A2A1A)))
            for side in [-1.0, 1.0] { p.stroke(EffectShapes.curve(CGPoint(x: side * size * 0.27, y: -size * 0.08), CGPoint(x: side * size * 0.2, y: hug > 0.5 ? -size * 0.19 : -size * 0.02), CGPoint(x: side * size * 0.13, y: -size * 0.08)), with: .color(Color(chatRGB: 0x4A2A1A)), style: StrokeStyle(lineWidth: size * 0.032, lineCap: .round)); p.fill(EffectShapes.round(side * size * 0.33, size * 0.07, size * 0.17, size * 0.1), with: .color(Color(chatRGB: 0xFF8A80).opacity(0.5))) }
            p.stroke(EffectShapes.curve(CGPoint(x: -size * 0.08, y: size * 0.12), CGPoint(x: 0, y: size * 0.21), CGPoint(x: size * 0.08, y: size * 0.12)), with: .color(Color(chatRGB: 0x4A2A1A)), style: StrokeStyle(lineWidth: size * 0.025, lineCap: .round))
            // What is being hugged, then the arms over it.
            let beat = 1 + 0.07 * max(0, sin(t * 7)); glossyHeart(moved(p, 0, size * 0.62, x: pop(t - 0.35) * beat, y: pop(t - 0.35) * beat), size * 0.52)
            for side in [-1.0, 1.0] {
                let hand = CGPoint(x: side * (size * 0.17 + (1 - hug) * size * 0.75), y: size * (0.7 - (1 - hug) * 0.75)), arm = EffectShapes.curve(CGPoint(x: side * size * 0.56, y: size * 0.36), CGPoint(x: side * size * (0.76 + 0.2 * (1 - hug)), y: size * 0.72), hand)
                p.stroke(arm, with: .color(dark), style: StrokeStyle(lineWidth: size * 0.25, lineCap: .round)); p.stroke(arm, with: .color(fur), style: StrokeStyle(lineWidth: size * 0.21, lineCap: .round))
                for k in -1...1 { p.fill(EffectShapes.round(hand.x - side * size * 0.03, hand.y + Double(k) * size * 0.055, size * 0.045, size * 0.04), with: .color(Color(chatRGB: 0xFFB9A8))) }
            }
            if after > 0 { risingHearts(c, after, from: CGPoint(x: mid.x, y: mid.y - size * 0.35), wide: size * 1.9, high: h * 0.34, count: 18, every: 1.9, opacity: v) }

        case .cocoa:
            let size = min(w * 0.5, h * 0.32), up = pop(t, 0.7), base = mid.y + size * 0.75 + (1 - up) * h * 0.7, rim = -size * 0.82
            veil(c, s, [Color(chatRGB: 0xFFF2E0), Color(chatRGB: 0xE9C3A2)], 0.6 * v)
            // Steam that curls into hearts.
            for i in 0..<7 {
                let q = ((t - 0.5) / 2.6 + r(i, 0)).truncatingRemainder(dividingBy: 1); guard t > 0.5 else { continue }
                var p = moved(c, mid.x + (Double(i) - 3) * size * 0.13 + sin(q * 7 + Double(i)) * 15, base + rim - q * h * 0.36, turn: sin(q * 5 + Double(i)) * 0.3, x: 0.5 + q, y: 0.5 + q, opacity: v * sin(q * .pi) * 0.85); p.addFilter(.blur(radius: 1.5 + q * 3)); p.stroke(Self.heart(size * 0.22), with: .color(.white), lineWidth: 5)
            }
            let p = moved(c, mid.x, base, turn: sin(t * 2) * 0.018, opacity: v), cup = Color(chatRGB: 0xFF8FA8), shade = Color(chatRGB: 0xD95C7E)
            p.fill(EffectShapes.round(0, 4, size * 1.5, size * 0.18), with: .color(.black.opacity(0.12))); p.stroke(EffectShapes.round(size * 0.56, -size * 0.42, size * 0.38, size * 0.44), with: .color(shade), lineWidth: size * 0.1)
            let mug = Path { $0.move(to: CGPoint(x: -size * 0.54, y: rim)); $0.addLine(to: CGPoint(x: size * 0.54, y: rim)); $0.addCurve(to: CGPoint(x: size * 0.26, y: 0), control1: CGPoint(x: size * 0.54, y: -size * 0.3), control2: CGPoint(x: size * 0.46, y: 0)); $0.addLine(to: CGPoint(x: -size * 0.26, y: 0)); $0.addCurve(to: CGPoint(x: -size * 0.54, y: rim), control1: CGPoint(x: -size * 0.46, y: 0), control2: CGPoint(x: -size * 0.54, y: -size * 0.3)) }
            p.fill(mug, with: .linearGradient(Gradient(colors: [cup.mix(with: .white, by: 0.25), cup, shade]), startPoint: CGPoint(x: -size * 0.5, y: 0), endPoint: CGPoint(x: size * 0.55, y: 0)))
            p.fill(EffectShapes.round(0, rim, size * 1.08, size * 0.27), with: .color(Color(chatRGB: 0xFFD0DA))); p.fill(EffectShapes.round(0, rim + size * 0.012, size * 0.97, size * 0.21), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0x9A5A36), Color(chatRGB: 0x6B3A22)]), center: CGPoint(x: 0, y: rim), startRadius: 0, endRadius: size * 0.5))
            face(moved(p, 0, -size * 0.45), size * 0.56, .happy, ink: Color(chatRGB: 0x6B2138), cheeks: Color(chatRGB: 0xFF4F7A))
            // Marshmallows drop in and bob.
            for i in 0..<5 {
                let age = t - 0.9 - Double(i) * 0.26; guard age > 0 else { continue }
                let fall = min(1, age / 0.36), x = (Double(i) - 2) * size * 0.18, y = rim - size * 0.07 - (1 - fall * fall) * h * 0.5 + (fall == 1 ? sin(t * 2.6 + Double(i) * 1.7) * 3 - 10 * exp(-5 * (age - 0.36)) * sin((age - 0.36) * 14) : 0), m = moved(p, x, y + abs(Double(i) - 2) * -2, turn: (r(i, 2) - 0.5) * 0.5)
                m.fill(Path(roundedRect: CGRect(x: -size * 0.095, y: -size * 0.085, width: size * 0.19, height: size * 0.17), cornerRadius: size * 0.05), with: .linearGradient(Gradient(colors: [.white, Color(chatRGB: 0xFFE3EA)]), startPoint: CGPoint(x: 0, y: -size * 0.08), endPoint: CGPoint(x: 0, y: size * 0.08))); face(moved(m, 0, -size * 0.01), size * 0.15, .happy)
            }

        case .purr:
            let perch = spot.flatMap { $0.minY > h * 0.34 ? $0 : nil }, size = min(w * 0.58, h * 0.36), cx = perch.map { min(w - size * 0.62, max(size * 0.62, $0.midX)) } ?? mid.x, rest = perch.map { $0.minY - size * 0.47 } ?? h * 0.7, up = pop(t, 0.65) * (1 - ease((t - end + 0.55) / 0.5)), hum = t > 0.8 ? sin(t * 62) * 1.3 : 0, y = rest + (1 - up) * size * 1.5, fur = Color(chatRGB: 0xFFB469), dark = Color(chatRGB: 0xE8863A)
            veil(c, s, [Color(chatRGB: 0xFFF1DC).opacity(0.3), Color(chatRGB: 0xFFD2B0)], 0.5 * v)
            if t > 0.8 { for k in 0..<4 { let q = ((t - 0.8) * 0.8 + Double(k) / 4).truncatingRemainder(dividingBy: 1); for side in [-1.0, 1.0] { var arc = Path(); arc.addArc(center: CGPoint(x: cx, y: y - size * 0.1), radius: size * (0.56 + 0.5 * q), startAngle: .degrees(side < 0 ? 155 : -25), endAngle: .degrees(side < 0 ? 205 : 25), clockwise: false); c.stroke(arc, with: .color(dark.opacity((1 - q) * 0.7 * v)), style: StrokeStyle(lineWidth: 5, lineCap: .round)) } } }
            // Peeks over the edge of the message and puts both paws on it.
            var behind = c; if let perch { behind.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: perch.minY + 1))) }
            let p = moved(behind, cx + hum, y, turn: sin(t * 1.4) * 0.03, opacity: min(1, v * 1.6))
            p.stroke(EffectShapes.curve(CGPoint(x: size * 0.44, y: size * 0.9), CGPoint(x: size * 0.98, y: size * 0.4), CGPoint(x: size * (0.72 + 0.1 * sin(t * 2.4)), y: -size * 0.14)), with: .color(dark), style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round))
            p.fill(EffectShapes.round(0, size * 0.85, size * 1.16, size * 1.1), with: .color(fur))
            for side in [-1.0, 1.0] {
                p.fill(Path { $0.move(to: CGPoint(x: side * size * 0.5, y: -size * 0.04)); $0.addQuadCurve(to: CGPoint(x: side * size * 0.43, y: -size * 0.57), control: CGPoint(x: side * size * 0.56, y: -size * 0.42)); $0.addQuadCurve(to: CGPoint(x: side * size * 0.1, y: -size * 0.34), control: CGPoint(x: side * size * 0.24, y: -size * 0.5)) }, with: .color(fur))
                p.fill(Path { $0.move(to: CGPoint(x: side * size * 0.43, y: -size * 0.18)); $0.addQuadCurve(to: CGPoint(x: side * size * 0.4, y: -size * 0.46), control: CGPoint(x: side * size * 0.48, y: -size * 0.36)); $0.addQuadCurve(to: CGPoint(x: side * size * 0.2, y: -size * 0.32), control: CGPoint(x: side * size * 0.28, y: -size * 0.42)) }, with: .color(Color(chatRGB: 0xFFB9B4)))
            }
            p.fill(EffectShapes.round(0, 0, size * 1.08, size * 0.84), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFD7A0), fur, dark]), center: CGPoint(x: -size * 0.15, y: -size * 0.24), startRadius: 0, endRadius: size * 0.82))
            for k in -1...1 { p.stroke(EffectShapes.line([CGPoint(x: Double(k) * size * 0.1, y: -size * 0.39), CGPoint(x: Double(k) * size * 0.08, y: -size * 0.25)]), with: .color(dark), style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round)) }
            for side in [-1.0, 1.0] { p.fill(EffectShapes.round(side * size * 0.085, size * 0.16, size * 0.22, size * 0.18), with: .color(Color(chatRGB: 0xFFF3E2))); for k in -1...1 { p.stroke(EffectShapes.line([CGPoint(x: side * size * 0.24, y: size * (0.13 + 0.045 * Double(k))), CGPoint(x: side * size * 0.58, y: size * (0.1 + 0.1 * Double(k)))]), with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round)) } }
            p.fill(EffectShapes.round(0, size * 0.09, size * 0.1, size * 0.066), with: .color(Color(chatRGB: 0xFF7F93))); face(moved(p, 0, -size * 0.06), size * 0.82, .happy, ink: Color(chatRGB: 0x5A3118), cheeks: Color(chatRGB: 0xFF7A6B))
            let paws = moved(c, cx + hum, y, opacity: min(1, v * 1.6) * (perch == nil ? 1 : min(1, max(0, up * 3 - 2))))
            for side in [-1.0, 1.0] { let knead = sin(t * 5 + (side > 0 ? .pi : 0)) * size * 0.025; paws.fill(EffectShapes.round(side * size * 0.27, size * 0.5 + knead, size * 0.28, size * 0.2), with: .color(Color(chatRGB: 0xFFF3E2))); for k in -1...1 { paws.stroke(EffectShapes.line([CGPoint(x: side * size * 0.27 + Double(k) * size * 0.055, y: size * 0.5 + knead), CGPoint(x: side * size * 0.27 + Double(k) * size * 0.055, y: size * 0.56 + knead)]), with: .color(dark.opacity(0.7)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round)) } }
            if t > 0.9 { for k in 0..<3 { let q = ((t - 0.9) / 2.2 + Double(k) / 3).truncatingRemainder(dividingBy: 1); caption(c, ["Schnurr", "Prrr", "Schnurr 💗"][k], min(w * 0.8, max(w * 0.2, cx + [-0.24, 0.26, 0.02][k] * w)) + sin(q * 9) * 9, y - size * 0.55 - q * h * 0.26, size: 21, color: .white, shadow: dark, opacity: v * sin(q * .pi), turn: [-0.14, 0.13, 0.03][k]) } }

        case .goodnight:
            let q = ease(t / 1.4), size = min(w * 0.4, h * 0.28), at = CGPoint(x: mid.x, y: mid.y + (1 - q) * h * 0.3)
            veil(c, s, [Color(chatRGB: 0x0B1038), Color(chatRGB: 0x2B2465), Color(chatRGB: 0x6A4A8E)], 0.9 * v)
            for i in 0..<80 { let a = 1.2 + r(i, 2) * 2.6, glow = v * (0.3 + 0.7 * abs(sin(t * (0.8 + r(i, 3) * 2) + Double(i)))); if i % 9 == 0 { moved(c, r(i, 0) * w, r(i, 1) * h * 0.85, opacity: glow).fill(EffectShapes.spark(13 + r(i, 4) * 10), with: .color(Color(chatRGB: 0xFFF2C2))) } else { c.fill(EffectShapes.round(r(i, 0) * w, r(i, 1) * h * 0.9, a, a), with: .color(.white.opacity(glow))) } }
            c.fill(EffectShapes.round(at.x, at.y, size * 3, size * 3), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFEDB3).opacity(0.5 * v), .clear]), center: at, startRadius: size * 0.3, endRadius: size * 1.5))
            let p = moved(c, at.x, at.y, turn: -0.16 + sin(t * 1.3) * 0.05, opacity: v)
            p.fill(EffectShapes.round(0, 0, size, size), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFFBE8), Color(chatRGB: 0xFFE08A), Color(chatRGB: 0xF2B950)]), center: CGPoint(x: -size * 0.16, y: -size * 0.2), startRadius: 0, endRadius: size * 0.66)); for (x, y, a) in [(0.3, -0.24, 0.1), (-0.3, 0.3, 0.12), (0.2, 0.36, 0.07)] { p.fill(EffectShapes.round(size * x, size * y, size * a, size * a), with: .color(Color(chatRGB: 0xE9AE48).opacity(0.5))) }
            face(moved(p, 0, size * 0.03), size * 0.72, .asleep, ink: Color(chatRGB: 0x8A5A1E), cheeks: Color(chatRGB: 0xFF9A6B))
            // A night cap.
            p.fill(Path { $0.move(to: CGPoint(x: -size * 0.43, y: -size * 0.27)); $0.addQuadCurve(to: CGPoint(x: size * 0.62, y: -size * 0.5), control: CGPoint(x: -size * 0.02, y: -size * 1.05)); $0.addQuadCurve(to: CGPoint(x: size * 0.41, y: -size * 0.3), control: CGPoint(x: size * 0.45, y: -size * 0.56)); $0.addQuadCurve(to: CGPoint(x: -size * 0.43, y: -size * 0.27), control: CGPoint(x: 0, y: -size * 0.5)) }, with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x8FA8FF), Color(chatRGB: 0x5B6CF0)]), startPoint: CGPoint(x: 0, y: -size * 0.8), endPoint: CGPoint(x: 0, y: -size * 0.2))); p.stroke(EffectShapes.curve(CGPoint(x: -size * 0.45, y: -size * 0.25), CGPoint(x: 0, y: -size * 0.5), CGPoint(x: size * 0.43, y: -size * 0.28)), with: .color(.white), style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round)); p.fill(EffectShapes.round(size * 0.64, -size * (0.45 - 0.03 * sin(t * 2.6)), size * 0.18, size * 0.18), with: .color(.white))
            for k in 0..<4 { let q = (t / 2.6 + Double(k) / 4).truncatingRemainder(dividingBy: 1); caption(c, "z", at.x + size * 0.6 + q * 62, at.y - size * 0.3 - q * h * 0.2, size: 18 + q * 26, color: Color(chatRGB: 0xDFE4FF), shadow: Color(chatRGB: 0x3A3A90), opacity: v * sin(q * .pi), turn: 0.2) }
            for i in 0..<5 { let x = (r(i, 7) * 1.4 + t * 0.035 * (1 + r(i, 8))).truncatingRemainder(dividingBy: 1.4) * w - w * 0.2; var cloud = moved(c, x, h * (0.62 + 0.09 * Double(i)), opacity: 0.85 * v); cloud.addFilter(.shadow(color: Color(chatRGB: 0x1B1650).opacity(0.5), radius: 12)); cloud.fill(EffectShapes.cloud(w * (0.5 + 0.35 * r(i, 9))), with: .color(Color(chatRGB: 0xCFC7F5).mix(with: Color(chatRGB: 0x8C7BC4), by: 0.2 * Double(i)))) }
            if t > 1.2 { var p = c; p.opacity = ease((t - 1.2) / 0.8) * v; p.addFilter(.shadow(color: Color(chatRGB: 0x1B1650), radius: 8)); p.draw(Text("Schlaf schön").font(.system(size: min(34, w * 0.085), weight: .semibold, design: .rounded)).foregroundStyle(Color(chatRGB: 0xFFF2CF)), at: CGPoint(x: mid.x, y: at.y + size * 0.88)) }

        // MARK: Funny

        case .pummel:
            let full = min(w * 0.56, h * 0.4), floor = spot.map { min(h * 0.8, max(full * 1.45, $0.minY - 3)) } ?? h * 0.62, size = min(full, (floor - 112) / 1.24), cx = spot.map { min(w - size * 0.6, max(size * 0.6, $0.midX)) } ?? mid.x, g = h * 2.6, first = sqrt(2 * (floor + size) / g)
            veil(c, s, [Color(chatRGB: 0xFFEAF0), Color(chatRGB: 0xFFC6D6)], 0.62 * v)
            // Falls, bounces three times and wobbles on, softer each time.
            var y = floor, squash = 0.0
            if t < first { y = -size + 0.5 * g * t * t; squash = -0.1 * t / first } else {
                var at = first, hop = h * 0.19, done = false
                for _ in 0..<3 { let speed = sqrt(2 * g * 0.42 * hop), air = 2 * speed / (g * 0.42); if t < at + air { let b = t - at; y = floor - (speed * b - 0.5 * g * 0.42 * b * b); squash = 0.3 * exp(-11 * b) - 0.05 * sin(b / air * .pi); done = true; break }; at += air; hop *= 0.3 }
                if !done { let b = t - at; squash = 0.17 * exp(-1.1 * b) * cos(b * 12) + 0.025 * sin(t * 7) }
            }
            let high = max(0, floor - y) / (h * 0.2)
            if spot == nil { c.fill(EffectShapes.round(mid.x, floor + 6, size * (1.15 - 0.4 * min(1, high)), size * 0.15), with: .color(Color(chatRGB: 0xB03A62).opacity(0.22 * v))) }
            pudgy(moved(c, cx, y, turn: y < floor ? 0 : sin(t * 3.5) * 0.045 * min(1, max(0, t - 2)), x: 1 + squash, y: 1 - squash * 0.9, opacity: v), size, rose, deep, t < 1.4 ? .awake : .happy)
            for i in 0..<5 { let age = t - 1.2 - Double(i) * 0.14; guard age > 0 else { continue }; let hop = abs(sin(age * 5.4)), land = pow(1 - hop, 4) * 0.24, p = moved(c, w * (Double(i) + 0.5) / 5, max(h * 0.86, (spot?.maxY ?? 0) + 92) - hop * 42, x: pop(age) * (1 + land), y: pop(age) * (1 - land), opacity: v); pudgy(p, min(62, w * 0.16), [Color(chatRGB: 0xFFD1A8), rose, Color(chatRGB: 0xC9B6FF), Color(chatRGB: 0xFFE08A), Color(chatRGB: 0xA8DCFF)][i], [Color(chatRGB: 0xF2A765), deep, Color(chatRGB: 0x9478E8), Color(chatRGB: 0xF0B73C), Color(chatRGB: 0x5FAEE8)][i], .happy) }
            if t > 1.5 { caption(c, "Mein Pummelchen", mid.x, floor - size * 1.16, size: min(34, w * 0.085), shadow: deep, opacity: v, scale: pop(t - 1.5), turn: sin(t * 3) * 0.03); risingHearts(c, t - 1.5, from: CGPoint(x: cx, y: floor - size * 0.8), wide: size * 2, high: h * 0.34, count: 18, opacity: v) }

        case .bacon:
            veil(c, s, [Color(chatRGB: 0xFFF1E4), Color(chatRGB: 0xFFC9B8)], 0.6 * v)
            func strip(_ c: GraphicsContext, _ path: Path, _ width: Double) {
                for (share, color) in [(1.0, 0xA83A32), (0.86, 0xE0655A), (0.56, 0xFFE3CF), (0.34, 0xD24B45), (0.12, 0xFFD3BC)] as [(Double, UInt32)] { c.stroke(path, with: .color(Color(chatRGB: color)), style: StrokeStyle(lineWidth: width * share, lineCap: .butt, lineJoin: .round)) }
            }
            for i in 0..<16 {
                let age = t - r(i, 0) * 1.6; guard age > 0 else { continue }
                let long = 92 + r(i, 1) * 50, p = moved(c, w * r(i, 2), -90 + age * h * (0.24 + 0.16 * r(i, 3)), turn: sin(age * 2.4 + Double(i)) * 0.6 + r(i, 4) * 3, opacity: v)
                strip(p, Path { q in for k in 0...16 { let a = Double(k) / 16, at = CGPoint(x: sin(a * 9 + age * 7) * 8, y: (a - 0.5) * long); if k == 0 { q.move(to: at) } else { q.addLine(to: at) } } }, 25)
            }
            // One long strip lies down as a heart.
            let size = min(w * 0.66, h * 0.42), full = ease((t - 0.3) / 1.5), beat = 1 + (t > 1.8 ? 0.06 * max(0, sin(t * 7)) : 0)
            if full > 0 {
                let p = moved(c, mid.x, mid.y, turn: sin(t * 2) * 0.03, x: beat, y: beat, opacity: v)
                strip(p, Path { q in for k in 0...110 { let a = .pi + 2 * .pi * full * Double(k) / 110, x = 16 * pow(sin(a), 3) / 33 * size, y = -(13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a) + 2.5) / 33 * size, wave = 1 + sin(a * 17 + t * 5) * 0.026; if k == 0 { q.move(to: CGPoint(x: x * wave, y: y * wave)) } else { q.addLine(to: CGPoint(x: x * wave, y: y * wave)) } } }, min(44, size * 0.17))
            }
            if t > 1.5 {
                let a = t - 1.5, pig = moved(c, mid.x, mid.y + size * 0.02, x: pop(a), y: pop(a) * (1 + 0.04 * sin(t * 9)), opacity: v), z = size * 0.4
                for side in [-1.0, 1.0] { pig.fill(Path { $0.move(to: CGPoint(x: side * z * 0.42, y: -z * 0.16)); $0.addLine(to: CGPoint(x: side * z * 0.5, y: -z * 0.58)); $0.addLine(to: CGPoint(x: side * z * 0.14, y: -z * 0.4)) }, with: .color(Color(chatRGB: 0xF07FA0))) }
                pig.fill(EffectShapes.round(0, 0, z * 1.08, z * 0.94), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFDCE5), Color(chatRGB: 0xFFA9C0)]), center: CGPoint(x: -z * 0.15, y: -z * 0.2), startRadius: 0, endRadius: z * 0.7)); face(moved(pig, 0, -z * 0.1), z * 0.82, .happy)
                pig.fill(EffectShapes.round(0, z * 0.12, z * 0.38, z * 0.27), with: .color(Color(chatRGB: 0xFF8AA8))); for side in [-1.0, 1.0] { pig.fill(EffectShapes.round(side * z * 0.08, z * 0.12, z * 0.065, z * 0.11), with: .color(Color(chatRGB: 0xB8456A))) }
                caption(c, "Jeder Speck an dir ist süß", mid.x, mid.y + size * 0.67, size: min(25, w * 0.062), shadow: Color(chatRGB: 0xB8433C), opacity: v * ease((a - 0.3) / 0.5), turn: -0.02)
            }

        case .poke:
            let size = min(w * 0.72, h * 0.46), floor = h * 0.62, up = pop(t, 0.7), pokes = [0.9, 2.1, 3.3], last = pokes.last { $0 <= t }, b = last.map { t - $0 } ?? 9
            veil(c, s, [Color(chatRGB: 0xFFF0EA), Color(chatRGB: 0xFFD0DA)], 0.62 * v)
            // Every poke runs through the whole belly.
            let ring = exp(-2.3 * b) * cos(b * 17) * 0.11
            c.fill(EffectShapes.round(mid.x + w * 0.1, floor + 6, size * 1.2, size * 0.14), with: .color(Color(chatRGB: 0xB03A62).opacity(0.2 * v)))
            let p = moved(c, mid.x + w * 0.1, floor + (1 - up) * h * 0.6, turn: ring * 0.25, x: 1 - ring, y: 1 + ring * 0.8, opacity: v)
            pudgy(p, size, Color(chatRGB: 0xFFC9B0), Color(chatRGB: 0xF08D7E), b < 0.9 ? .happy : .awake)
            let near = pokes.map { at -> Double in let d = t - at; return d < -0.45 || d > 0.5 ? 0 : d < 0 ? ease(1 + d / 0.45) : ease(1 - d / 0.5) }.max() ?? 0
            var hand = moved(c, mid.x + w * 0.1 - size * 0.56 - 26 - (1 - near) * 86 + (b < 0.12 ? 16 : 0), floor - size * 0.3, opacity: v * min(1, t / 0.5)); hand.addFilter(.shadow(color: .black.opacity(0.2), radius: 5, y: 3)); hand.draw(Text("👉").font(.system(size: 78)), at: .zero)
            if let last, b < 1, let k = pokes.firstIndex(of: last) {
                let q = b / 1; caption(c, ["Boing!", "Hihi!", "So weich!"][k], mid.x + [0.2, -0.16, 0.06][k] * w, floor - size * 1.06 - q * 46, size: min(38, w * 0.095), shadow: Color(chatRGB: 0xE0607A), opacity: v * min(1, (1 - q) * 3), scale: pop(b, 0.35), turn: [0.12, -0.1, 0.04][k])
                for i in 0..<9 { let a = -.pi / 2 + (Double(i) - 4) * 0.34, o = 1 - exp(-4 * b); moved(c, mid.x + w * 0.1 - size * 0.46 + cos(a) * 110 * o, floor - size * 0.3 + sin(a) * 120 * o + 80 * b * b, turn: a, opacity: v * (1 - q)).fill(Self.heart(13 + r(i, k) * 9), with: .color(i % 2 == 0 ? Color(chatRGB: 0xFF5C86) : Color(chatRGB: 0xFFB36B))) }
            }

        case .pillows:
            let g = h * 0.9
            for i in 0..<48 { let age = t - 0.95 - r(i, 0) * 1.5; guard age > 0 else { continue }; let out = 1 - exp(-3 * age), a = r(i, 1) * 2 * .pi, x = w * 0.5 + cos(a) * w * 0.55 * out * (0.3 + 0.7 * r(i, 2)) + sin(age * 2.6 + Double(i)) * 24, y = mid.y + sin(a) * h * 0.2 * out + age * h * 0.085, p = moved(c, x, y, turn: sin(age * 2.6 + Double(i)) * 0.9 + r(i, 3) * 3, opacity: fade(t, end, 1)), long = 22 + r(i, 4) * 16
                p.fill(Path { $0.move(to: CGPoint(x: 0, y: -long / 2)); $0.addQuadCurve(to: CGPoint(x: 0, y: long / 2), control: CGPoint(x: long * 0.42, y: 0)); $0.addQuadCurve(to: CGPoint(x: 0, y: -long / 2), control: CGPoint(x: -long * 0.42, y: 0)) }, with: .color(.white)); p.stroke(EffectShapes.line([CGPoint(x: 0, y: -long / 2), CGPoint(x: 0, y: long * 0.68)]), with: .color(Color(chatRGB: 0xB9C6E8)), lineWidth: 1.2) }
            for i in 0..<9 {
                let age = t - Double(i) * 0.3, left = i % 2 == 0; guard age > 0 else { continue }
                let speed = w * (0.95 + 0.25 * r(i, 1)), hit = 0.55 / (speed / w), b = max(0, age - hit), go = min(age, hit), x = (left ? -0.12 * w : 1.12 * w) + (left ? 1 : -1) * (go * speed * 1.05 - b * speed * 0.42), y = h * (0.42 + 0.2 * r(i, 2)) - h * 0.36 * age + 0.5 * g * age * age, size = min(w * 0.3, 122), squash = b > 0 ? 0.26 * exp(-8 * b) * cos(b * 20) : 0
                let color = [Color(chatRGB: 0xFFB3C9), Color(chatRGB: 0xB9CCFF), Color(chatRGB: 0xFFE0A3), Color(chatRGB: 0xC9F0D4)][i % 4]
                var p = moved(c, x, y, turn: (left ? 1 : -1) * age * 3.4, x: 1 - squash, y: 1 + squash, opacity: fade(t, end, 0.9)); p.addFilter(.shadow(color: .black.opacity(0.18), radius: 7, y: 4))
                let a = size / 2, d = size * 0.36, soft = Path { $0.move(to: CGPoint(x: -a, y: -d)); $0.addQuadCurve(to: CGPoint(x: a, y: -d), control: CGPoint(x: 0, y: -d * 0.62)); $0.addQuadCurve(to: CGPoint(x: a, y: d), control: CGPoint(x: a * 0.72, y: 0)); $0.addQuadCurve(to: CGPoint(x: -a, y: d), control: CGPoint(x: 0, y: d * 0.62)); $0.addQuadCurve(to: CGPoint(x: -a, y: -d), control: CGPoint(x: -a * 0.72, y: 0)) }
                p.drawLayer { l in l.stroke(soft, with: .color(color), style: StrokeStyle(lineWidth: size * 0.16, lineJoin: .round)); l.fill(soft, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.5), color]), startPoint: CGPoint(x: 0, y: -d), endPoint: CGPoint(x: 0, y: d))); if i % 3 == 0 { face(moved(l, 0, -4), size * 0.5, b > 0 ? .happy : .awake) } else { l.fill(Self.heart(size * 0.24), with: .color(.white.opacity(0.75))) } }
            }

        case .ducks:
            let water = h * 0.76
            func wave(_ base: Double, _ phase: Double) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: h)); for k in 0...36 { let x = w * Double(k) / 36; p.addLine(to: CGPoint(x: x, y: base + sin(x / w * 13 + phase) * 8)) }; p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath() } }
            let rise = (1 - ease(t / 0.6)) * h * 0.3
            c.fill(wave(water - 16 + rise, -t * 1.5), with: .color(Color(chatRGB: 0x9ADBFF).opacity(0.75 * v)))
            for i in 0..<6 {
                let size = i == 0 ? min(w * 0.33, 138) : min(w * 0.2, 82), x = -size + (t - 0.1) * w * 0.34 - Double(i) * size * 1.02 - (i > 0 ? size * 0.55 : 0), bob = sin(t * 5 + Double(i) * 0.9), p = moved(c, x + w * 0.1, water + 4 + bob * 5 + rise, turn: bob * 0.07, opacity: v), yellow = Color(chatRGB: 0xFFD93B), gold = Color(chatRGB: 0xF2AE1C)
                p.fill(Path { $0.move(to: CGPoint(x: -size * 0.36, y: -size * 0.26)); $0.addLine(to: CGPoint(x: -size * 0.6, y: -size * 0.46)); $0.addLine(to: CGPoint(x: -size * 0.2, y: -size * 0.4)) }, with: .color(gold))
                p.fill(EffectShapes.round(-size * 0.02, -size * 0.17, size * 0.96, size * 0.56), with: .linearGradient(Gradient(colors: [yellow, gold]), startPoint: CGPoint(x: 0, y: -size * 0.45), endPoint: CGPoint(x: 0, y: size * 0.1)))
                p.fill(Path { $0.move(to: CGPoint(x: size * 0.5, y: -size * 0.62)); $0.addQuadCurve(to: CGPoint(x: size * 0.74, y: -size * 0.53), control: CGPoint(x: size * 0.68, y: -size * 0.68)); $0.addQuadCurve(to: CGPoint(x: size * 0.46, y: -size * 0.46), control: CGPoint(x: size * 0.64, y: -size * 0.42)) }, with: .color(Color(chatRGB: 0xFF8A2B)))
                p.fill(EffectShapes.round(size * 0.28, -size * 0.58, size * 0.5, size * 0.48), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFF1A0), yellow]), center: CGPoint(x: size * 0.22, y: -size * 0.68), startRadius: 0, endRadius: size * 0.3)); p.fill(EffectShapes.round(size * 0.37, -size * 0.63, size * 0.075, size * 0.1), with: .color(Color(chatRGB: 0x3A2A10))); p.fill(EffectShapes.round(size * 0.385, -size * 0.65, size * 0.03, size * 0.035), with: .color(.white)); p.fill(EffectShapes.round(size * 0.24, -size * 0.52, size * 0.11, size * 0.07), with: .color(Color(chatRGB: 0xFF8A6B).opacity(0.5)))
                p.fill(EffectShapes.round(-size * 0.1, -size * (0.2 + 0.03 * abs(bob)), size * 0.44, size * 0.26), with: .color(gold.opacity(0.9)))
                if i == 0 { glossyHeart(moved(p, size * 0.24, -size * 0.93, x: 1 + 0.1 * bob, y: 1 + 0.1 * bob), size * 0.24) }
            }
            c.fill(wave(water + rise, t * 1.9), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x5CC0F7).opacity(0.9 * v), Color(chatRGB: 0x2A86DB).opacity(0.9 * v)]), startPoint: CGPoint(x: 0, y: water), endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<16 { let q = (t * 0.5 + r(i, 0)).truncatingRemainder(dividingBy: 1), a = 5 + r(i, 2) * 10; c.stroke(EffectShapes.round(w * r(i, 1), h - q * (h - water) * 1.6, a, a), with: .color(.white.opacity(0.7 * v * sin(q * .pi))), lineWidth: 1.6) }
            for k in 0..<3 { let b = t - 0.9 - Double(k) * 1.1; if b > 0, b < 1 { caption(c, "Quak!", w * [0.3, 0.68, 0.42][k], water - h * 0.22 - b * 32, size: 26, color: .white, shadow: Color(chatRGB: 0xE39A12), opacity: v * min(1, (1 - b) * 3), scale: pop(b, 0.3), turn: [-0.12, 0.1, 0.03][k]) } }

        case .snacks:
            let signs = ["🍩", "🍕", "🧁", "🍪", "🍫", "🍟", "🥨", "🍓", "🍰", "🧇", "🥐", "🍿"].map { c.resolve(Text($0).font(.system(size: 50))) }
            for i in 0..<44 {
                let age = t - r(i, 0) * 2; guard age > 0 else { continue }
                let g = h * 1.5, floor = h * (0.9 + 0.07 * r(i, 1)), land = sqrt(2 * (floor + 60) / g), size = 0.7 + 0.75 * r(i, 2); var y = 0.5 * g * age * age - 60, squash = 0.0
                if age > land { let b = age - land, hop = h * (0.55 + 0.2 * r(i, 3)), air = 2 * hop / g; y = b < air ? floor - (hop * b - 0.5 * g * b * b) : floor + (b - air) * h * 0.9; squash = 0.25 * exp(-12 * b) }
                moved(c, w * r(i, 4) + sin(age * 2 + Double(i)) * 10, y, turn: age * (r(i, 5) - 0.5) * 4, x: size * (1 + squash), y: size * (1 - squash), opacity: fade(t, end, 0.7)).draw(signs[i % signs.count], at: .zero)
            }
            if t > 0.5 { caption(c, "Nom nom nom", mid.x, mid.y, size: min(40, w * 0.1), shadow: Color(chatRGB: 0xE0783A), opacity: v, scale: pop(t - 0.5) * (1 + 0.05 * sin(t * 12)), turn: sin(t * 6) * 0.05) }

        // MARK: Screen

        case .disco:
            veil(c, s, [Color(chatRGB: 0x12062B), Color(chatRGB: 0x2B0A45)], 0.82 * v)
            let down = pop(t, 0.9), size = min(w * 0.36, h * 0.27), ball = CGPoint(x: mid.x, y: -size + (h * 0.24 + size) * down)
            var beams = c; beams.blendMode = .plusLighter
            for k in 0..<10 { let a = t * 0.55 + Double(k) / 10 * 2 * .pi, wide = 0.085, color = Color(hue: (Double(k) / 10 + t * 0.06).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 1); beams.fill(Path { $0.move(to: ball); $0.addLine(to: CGPoint(x: ball.x + cos(a - wide) * h * 1.2, y: ball.y + sin(a - wide) * h * 1.2)); $0.addLine(to: CGPoint(x: ball.x + cos(a + wide) * h * 1.2, y: ball.y + sin(a + wide) * h * 1.2)) }, with: .radialGradient(Gradient(colors: [color.opacity(0.5 * v), color.opacity(0)]), center: ball, startRadius: size * 0.3, endRadius: h * 0.85)) }
            for i in 0..<70 { let a = r(i, 0) * 2 * .pi + t * (0.35 + 0.2 * r(i, 3)), reach = h * (0.14 + 0.75 * r(i, 1)), dot = 7 + 15 * r(i, 2), color = Color(hue: r(i, 4), saturation: 0.6, brightness: 1); beams.fill(EffectShapes.round(ball.x + cos(a) * reach * 0.8, ball.y + sin(a) * reach, dot, dot * 0.72), with: .color(color.opacity(v * (0.25 + 0.5 * abs(sin(t * 3 + Double(i))))))) }
            c.stroke(EffectShapes.line([CGPoint(x: ball.x, y: -10), CGPoint(x: ball.x, y: ball.y - size / 2)]), with: .color(.white.opacity(0.6 * v)), lineWidth: 2.4)
            let circle = EffectShapes.round(ball.x, ball.y, size, size); c.fill(circle, with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xF3EEFF).opacity(v), Color(chatRGB: 0x8C7BC4).opacity(v), Color(chatRGB: 0x3A2A66).opacity(v)]), center: CGPoint(x: ball.x - size * 0.16, y: ball.y - size * 0.2), startRadius: 0, endRadius: size * 0.68))
            var tiles = c; tiles.clip(to: circle)
            for row in 0..<9 { let lat = (Double(row) + 0.5) / 9 * .pi - .pi / 2, rr = cos(lat) * size / 2, y = ball.y + sin(lat) * size / 2; for col in 0..<12 { let lon = (Double(col) / 12 + t * 0.1).truncatingRemainder(dividingBy: 1) * .pi - .pi / 2, x = ball.x + sin(lon) * rr, width = cos(lon) * rr * 0.25, glint = pow(abs(sin(Double(row * 7 + col * 3) + t * 4)), 6); tiles.fill(Path(roundedRect: CGRect(x: x - width / 2, y: y - size * 0.045, width: width, height: size * 0.09), cornerRadius: 2), with: .color(Color(hue: r(row * 12 + col, 1), saturation: 0.45, brightness: 1).opacity(v * (0.14 + 0.8 * glint)))) } }
            for k in 0..<4 { let a = t * 2 + Double(k) * 1.7, p = moved(c, ball.x + cos(Double(k) * 1.9) * size * 0.3, ball.y + sin(Double(k) * 2.3) * size * 0.3, turn: a, opacity: v * abs(sin(a))); p.fill(EffectShapes.spark(38), with: .color(.white)) }

        case .rainbow:
            let out = min(w * 0.47, h * 0.4), center = CGPoint(x: mid.x, y: mid.y + out * 0.42), q = ease((t - 0.25) / 1.5), band = out * 0.062
            veil(c, s, [Color(chatRGB: 0xA9DCFF), Color(chatRGB: 0xFFF3E0)], 0.6 * v)
            for (k, color) in [0xFF5C5C, 0xFF9F43, 0xFFE04D, 0x5CD67A, 0x4CB5FF, 0x8C7BFF, 0xFF8FD0].enumerated() { let arc = Path { $0.addArc(center: center, radius: out - Double(k) * band, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * max(0.001, q)), clockwise: false) }; c.stroke(arc, with: .color(Color(chatRGB: UInt32(color)).opacity(0.92 * v)), lineWidth: band + 0.8) }
            if q > 0, q < 1 { let a = .pi + .pi * q, rr = out - band * 3, p = moved(c, center.x + cos(a) * rr, center.y + sin(a) * rr, turn: t * 4, opacity: v); p.fill(EffectShapes.spark(72), with: .color(.white)) }
            for side in [-1.0, 1.0] { let k = side < 0 ? pop(t) : pop(t - 1.5); guard k > 0 else { continue }; var p = moved(c, center.x + side * (out - band * 3), center.y + 24 + sin(t * 2 + side) * 4, x: k, y: k, opacity: v); p.addFilter(.shadow(color: Color(chatRGB: 0x7FA8D0).opacity(0.5), radius: 9, y: 5)); p.drawLayer { l in l.fill(EffectShapes.cloud(out * 0.72), with: .color(.white)); face(moved(l, 0, -out * 0.15), out * 0.27, .happy) } }
            if t > 1.7 { let a = t - 1.7; glossyHeart(moved(c, center.x, center.y - out * 0.2, x: pop(a) * (1 + 0.07 * sin(t * 6)), y: pop(a) * (1 + 0.07 * sin(t * 6)), opacity: v), out * 0.34) }
            for i in 0..<34 { let p = moved(c, r(i, 0) * w, h * r(i, 1), turn: t, opacity: v * max(0, sin(t * (1.2 + r(i, 2)) + Double(i) * 2)) * 0.9); p.fill(EffectShapes.spark(8 + r(i, 3) * 15), with: .color(Color(hue: r(i, 4), saturation: 0.45, brightness: 1))) }

        case .meadow:
            let ground = ease(t / 0.9), low = h * 0.9
            veil(c, s, [Color(chatRGB: 0xCDEBFF).opacity(0.5), Color(chatRGB: 0xFFF4DA)], 0.45 * v)
            func hill(_ base: Double, _ phase: Double) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: h)); for k in 0...24 { let x = w * Double(k) / 24; p.addLine(to: CGPoint(x: x, y: h - (h - base - sin(x / w * 4 + phase) * 15) * ground)) }; p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath() } }
            c.fill(hill(low - 32, 1), with: .color(Color(chatRGB: 0x9ADB7E).opacity(0.9 * v)))
            for i in (0..<30).sorted(by: { r($0, 1) < r($1, 1) }) {
                let age = t - 0.35 - r(i, 0) * 1.3; guard age > 0 else { continue }
                let x = w * (Double(i) + r(i, 2)) / 30, foot = low + 20 + r(i, 1) * 44, tall = h * (0.13 + 0.3 * r(i, 3)) * ease(age / 1.1), wind = sin(t * 1.5 + x / w * 4) * 12 * tall / (h * 0.3), head = CGPoint(x: x + wind, y: foot - tall), bloom = pop(age - 0.75, 0.6), size = 30 + 28 * r(i, 4)
                c.stroke(EffectShapes.curve(CGPoint(x: x, y: foot), CGPoint(x: x + wind * 0.2, y: foot - tall * 0.6), head), with: .color(Color(chatRGB: 0x4FA352).opacity(v)), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
                let leaf = moved(c, x + wind * 0.25, foot - tall * 0.45, turn: i % 2 == 0 ? -0.7 : 0.7 + .pi, opacity: v); leaf.fill(EffectShapes.round(11, 0, 24, 9), with: .color(Color(chatRGB: 0x6BC26A)))
                guard bloom > 0 else { continue }
                let colors: (UInt32, UInt32) = [(0xFF8FB5, 0xFFE26B), (0xFFFFFF, 0xFFC93B), (0xB89CFF, 0xFFE9A8), (0xFF7A6B, 0xFFD36B), (0xFFD84D, 0xC9782B)][i % 5], p = moved(c, head.x, head.y, turn: wind * 0.02 + Double(i), x: bloom, y: bloom, opacity: v)
                p.fill(EffectShapes.flower(size, petals: 5 + i % 4), with: .color(Color(chatRGB: colors.0))); p.fill(EffectShapes.round(0, 0, size * 0.34, size * 0.34), with: .color(Color(chatRGB: colors.1)))
            }
            c.fill(hill(low + 12, 3), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x7CCB63).opacity(v), Color(chatRGB: 0x3F9A4B).opacity(v)]), startPoint: CGPoint(x: 0, y: low), endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<7 { let age = t - 1.4 - r(i, 5) * 1.2; guard age > 0 else { continue }; symbol(c, Text(i % 3 == 0 ? "🐝" : "🦋").font(.system(size: 24)), w * r(i, 6) + sin(age * 1.6 + Double(i)) * 62, h * (0.72 - 0.06 * age - 0.3 * r(i, 7)) + cos(age * 2.3) * 20, turn: sin(age * 3) * 0.3, opacity: v * min(1, age * 2)) }
        default: break
        }
    }

    // MARK: Made up by one of the two

    /// A painted picture keeps its shape on every screen: three wide, four high, in the middle.
    static func sheet(_ s: CGSize) -> CGRect {
        // On a phone above the field for writing and clear of the workshop's tools, on a watch as large as it gets.
        let phone = s.height > s.width * 1.6, high = min(Double(s.height) * (phone ? 0.52 : 0.92), Double(s.width) * 0.94 / 0.75), wide = high * 0.75
        return CGRect(x: (Double(s.width) - wide) / 2, y: phone ? Double(s.height) * 0.14 : (Double(s.height) - high) / 2, width: wide, height: high)
    }
    /// The lines up to a share of their whole length, so the picture can be painted once more.
    static func paint(_ c: GraphicsContext, _ lines: [CustomEffect.Line], in box: CGRect, share: Double = 1) {
        let total = lines.reduce(0) { $0 + $1.points.count / 2 }; var left = Double(total) * share
        for line in lines {
            guard left > 0 else { return }
            let count = line.points.count / 2, part = min(Double(count), left); left -= Double(count)
            func at(_ k: Int) -> CGPoint { CGPoint(x: box.minX + Double(line.points[k * 2]) / 1000 * box.width, y: box.minY + Double(line.points[k * 2 + 1]) / 1000 * box.height) }
            let last = max(1, Int(part.rounded(.up)) - 1)
            let path = Path { p in p.move(to: at(0)); if last < 2 { p.addLine(to: at(min(1, count - 1))) } else { for k in 1..<last { let a = at(k), b = at(k + 1 < count ? k + 1 : k); p.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a) }; p.addLine(to: at(min(last, count - 1))) } }
            c.stroke(path, with: .color(Color(chatHex: line.color) ?? .pink), style: StrokeStyle(lineWidth: max(1.5, Double(line.width) / 1000 * box.width), lineCap: .round, lineJoin: .round))
        }
    }
    func drawCustom(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double, _ look: CustomEffect) {
        let w = Double(s.width), h = Double(s.height), end = seconds, v = fade(t, end), paints = look.paints
        if look.backdrop == "tint" { veil(c, s, paints.map { $0.mix(with: .white, by: 0.25) } + (paints.count == 1 ? paints : []), 0.5 * v) }
        if look.backdrop == "dark" { veil(c, s, [paints[0].mix(with: .black, by: 0.86), paints[paints.count - 1].mix(with: .black, by: 0.7)], 0.86 * v) }
        if !look.signs.isEmpty { fly(c, w, h, t, look, paints, v) }
        if let lines = look.lines, !lines.isEmpty {
            let box = Self.sheet(s), share = ease(t / min(2.4, end * 0.55)), beat = 1 + 0.02 * sin(max(0, t - 2) * 5)
            var p = c; p.opacity = v; p.translateBy(x: box.midX, y: box.midY); p.scaleBy(x: beat, y: beat); p.translateBy(x: -box.midX, y: -box.midY); p.addFilter(.shadow(color: (look.backdrop == "dark" ? paints[0] : .black).opacity(look.backdrop == "dark" ? 0.9 : 0.25), radius: look.backdrop == "dark" ? 10 : 4, y: look.backdrop == "dark" ? 0 : 2))
            p.drawLayer { Self.paint($0, lines, in: box, share: share) }
        }
    }
    private func fly(_ c: GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ look: CustomEffect, _ paints: [Color], _ v: Double) {
        let big = 18 + 62 * look.size, quick = 0.45 + 1.3 * look.speed, count = look.motion == "zoom" ? min(6, max(1, look.signs.count)) : Int(8 + 62 * look.amount), mid = CGPoint(x: w / 2, y: h * 0.42)
        let signs = look.signs.map { $0.hasPrefix("#") ? nil : c.resolve(Text($0).font(.system(size: big, weight: .heavy, design: .rounded)).foregroundStyle(paints[0])) }
        func put(_ i: Int, _ x: Double, _ y: Double, turn: Double = 0, scale: Double = 1, opacity: Double = 1) {
            let p = moved(c, x, y, turn: turn, x: scale, y: scale, opacity: opacity * v), k = i % look.signs.count, color = paints[i % paints.count]
            if let sign = signs[k] { p.draw(sign, at: .zero); return }
            switch look.signs[k] {
            case "#star": p.fill(EffectShapes.star(big), with: .color(color))
            case "#flower": p.fill(EffectShapes.flower(big), with: .color(color)); p.fill(EffectShapes.round(0, 0, big * 0.3, big * 0.3), with: .color(.white.opacity(0.9)))
            case "#dot": p.fill(EffectShapes.round(0, 0, big * 0.7, big * 0.7), with: .color(color))
            case "#spark": p.fill(EffectShapes.spark(big * 1.2), with: .color(color))
            default: glossyHeart(p, big, color.mix(with: .white, by: 0.3), color)
            }
        }
        for i in 0..<count {
            let size = 0.65 + 0.7 * r(i, 1)
            switch look.motion {
            case "rise", "rain":
                let travel = 3.4 / quick, age = t - r(i, 0) * seconds * 0.7; guard age > 0 else { continue }
                let q = age / travel * (0.75 + 0.5 * r(i, 2)); guard q < 1.15 else { continue }
                let y = look.motion == "rain" ? -big + q * (h + big * 2) : h + big - q * (h + big * 2)
                put(i, w * r(i, 3) + sin(age * 2 + Double(i)) * 20, y, turn: sin(age * 1.9 + Double(i)) * 0.45, scale: size)
            case "burst":
                // Again and again from the middle.
                let wave = Double(i % 3) * 0.85 / quick, age = t - 0.15 - wave; guard age > 0 else { continue }
                let out = 1 - exp(-2.6 * quick * age), a = r(i, 0) * 2 * .pi, reach = max(w, h * 0.7) * (0.15 + 0.5 * r(i, 2))
                put(i, mid.x + cos(a) * reach * out, mid.y + sin(a) * reach * out + 60 * age * age * quick, turn: age * (r(i, 4) - 0.5) * 4, scale: size * min(1, age * 6), opacity: max(0, 1 - age / 2.8))
            case "orbit":
                let a = Double(i) / Double(count) * 2 * .pi + t * quick * (i % 2 == 0 ? 1 : -0.7), grow = ease(t / 0.9), reach = min(w * 0.46, h * 0.44) * (i % 2 == 0 ? 1 : 0.62) * grow
                put(i, mid.x + cos(a) * reach, mid.y + sin(a) * reach, turn: sin(t * 2 + Double(i)) * 0.3, scale: size * grow)
            case "wave":
                let q = (Double(i) / Double(count) + t * quick * 0.16).truncatingRemainder(dividingBy: 1), row = Double(i % 3) - 1
                put(i, -big + q * (w + big * 2), mid.y + row * h * 0.16 + sin(q * 9 + t * 2 + row) * h * 0.07, turn: cos(q * 9 + t * 2) * 0.3, scale: size, opacity: min(1, t * 2))
            default:
                // Few and really large, one after the other.
                let each = seconds / Double(count), age = t - Double(i) * each; guard age > 0, age < each + 0.3 else { continue }
                let beat = 1 + 0.09 * sin(age * 7 * quick); put(i, mid.x, mid.y, turn: sin(age * 3) * 0.08, scale: pop(age, 0.5) * beat * (big < 50 ? 4 : 3) * (1 + max(0, age - each) * 2), opacity: 1 - max(0, age - each) / 0.3)
            }
        }
    }
}
