import SwiftUI

enum ChatEffect: String, CaseIterable, Identifiable {
    case slam, loud, gentle, ink
    case confetti, hearts, balloons, fireworks, lasers, echo, spotlight, stars
    case kisses, roses, heartbeat, together
    case snow, bubbles, aurora, butterflies, sunrise
    var id: String { rawValue }
    static let bubble: [Self] = [.slam, .loud, .gentle, .ink]
    static let screen: [Self] = [.confetti, .hearts, .balloons, .fireworks, .lasers, .echo, .spotlight, .stars, .snow, .bubbles, .aurora]
    static let love: [Self] = [.kisses, .roses, .heartbeat, .together, .butterflies, .sunrise]
    /// Servers before 13.0.1 would refuse a message with one of these.
    static let fresh: Set<Self> = [.snow, .bubbles, .aurora, .butterflies, .sunrise]
    var fullScreen: Bool { !Self.bubble.contains(self) }
    var title: String {
        switch self {
        case .slam: "Knall"; case .loud: "Laut"; case .gentle: "Sanft"; case .ink: "Geheimtinte"
        case .confetti: "Konfetti"; case .hearts: "Herzen"; case .balloons: "Ballons"; case .fireworks: "Feuerwerk"; case .lasers: "Laser"; case .echo: "Echo"; case .spotlight: "Scheinwerfer"; case .stars: "Sternschnuppen"
        case .kisses: "Kussregen"; case .roses: "Rosenblätter"; case .heartbeat: "Herzschlag"; case .together: "Wir zwei"
        case .snow: "Schneefall"; case .bubbles: "Seifenblasen"; case .aurora: "Nordlicht"; case .butterflies: "Schmetterlinge"; case .sunrise: "Sonnenaufgang"
        }
    }
    var symbol: String {
        switch self {
        case .slam: "burst.fill"; case .loud: "speaker.wave.3.fill"; case .gentle: "leaf.fill"; case .ink: "eye.slash.fill"
        case .confetti: "party.popper.fill"; case .hearts: "heart.fill"; case .balloons: "balloon.2.fill"; case .fireworks: "fireworks"; case .lasers: "rays"; case .echo: "square.stack.3d.up.fill"; case .spotlight: "light.max"; case .stars: "sparkles"
        case .kisses: "mouth.fill"; case .roses: "camera.macro"; case .heartbeat: "waveform.path.ecg"; case .together: "infinity"
        case .snow: "snowflake"; case .bubbles: "bubbles.and.sparkles.fill"; case .aurora: "water.waves"; case .butterflies: "sparkles"; case .sunrise: "sunrise.fill"
        }
    }
    var seconds: Double { switch self { case .heartbeat: 4.2; case .spotlight: 3.6; case .fireworks: 5.4; case .together: 5.2; case .snow, .aurora, .sunrise: 5.6; default: 4.8 } }
}

/// Draws a whole effect from nothing but the elapsed time, so it costs nothing before and after.
struct ChatScreenEffect: View {
    let effect: ChatEffect
    var text = ""
    /// Sent silently: it can be seen, but nothing vibrates.
    var quiet = false
    let finished: () -> Void
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            Canvas(rendersAsynchronously: false) { context, size in
                if calm { drawCalm(&context, size, t) } else { draw(&context, size, t) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true).ignoresSafeArea()
        .task { haptics(); try? await Task.sleep(for: .seconds(calm ? 1.8 : effect.seconds)); if !Task.isCancelled { finished() } }
    }
    private func haptics() {
        guard !calm, !quiet else { return }
        switch effect {
        case .heartbeat: Task { for _ in 0..<4 { Haptics.impact(.heavy); try? await Task.sleep(for: .seconds(0.22)); Haptics.impact(.medium); try? await Task.sleep(for: .seconds(0.78)) } }
        case .fireworks: Task { for i in 0..<6 { try? await Task.sleep(for: .seconds(i == 0 ? 0.75 : 0.62)); Haptics.impact(.medium) } }
        case .confetti: Haptics.success()
        default: Haptics.impact(.soft)
        }
    }
    /// The same "random" number for the same particle in every frame.
    private func r(_ i: Int, _ k: Int) -> Double { let v = sin(Double(i) * 12.9898 + Double(k) * 78.233 + 4.1) * 43758.5453; return v - floor(v) }
    private func fade(_ t: Double, _ end: Double, _ length: Double = 0.7) -> Double { max(0, min(1, (end - t) / length)) * min(1, t / 0.15) }

    private func drawCalm(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        c.opacity = max(0, sin(min(1, t / 1.8) * .pi))
        c.draw(Text(Image(systemName: effect.symbol)).font(.system(size: 120)).foregroundStyle(LovePalette.pink), at: CGPoint(x: s.width / 2, y: s.height * 0.42))
    }
    private func symbol(_ c: GraphicsContext, _ text: Text, _ x: Double, _ y: Double, scale: Double = 1, turn: Double = 0, opacity: Double = 1) {
        var copy = c; copy.opacity = opacity; copy.translateBy(x: x, y: y); copy.rotate(by: .radians(turn)); copy.scaleBy(x: scale, y: scale); copy.draw(text, at: .zero)
    }
    private static let party: [Color] = [0xFF3B6B, 0xFFB02E, 0x34C77B, 0x2F9BFF, 0xA45CFF, 0xFFD84D].map(Color.init(chatRGB:))

    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = Double(s.width), h = Double(s.height), end = effect.seconds
        switch effect {
        case .confetti:
            for i in 0..<170 {
                let left = i % 2 == 0, age = t - r(i, 0) * 0.5; guard age > 0 else { continue }
                // Two cannons at the lower corners, then it sails down.
                let angle = (left ? -1.15 : -1.99) + (r(i, 1) - 0.5) * 0.75, power = h * (0.9 + r(i, 2) * 0.85), drag = 1 - exp(-1.9 * age)
                let x = (left ? -10 : w + 10) + cos(angle) * power * 0.62 * drag + sin(age * 3 + r(i, 3) * 6) * 14
                let y = h * 0.86 + sin(angle) * power * 0.62 * drag + 120 * age * age * (0.5 + r(i, 4) * 0.5)
                var p = c; p.opacity = fade(t, end); p.translateBy(x: x, y: y); p.rotate(by: .radians(age * (2 + r(i, 5) * 5))); p.scaleBy(x: 1, y: cos(age * (5 + r(i, 6) * 7)))
                let a = 6 + r(i, 7) * 7
                p.fill(i % 5 == 0 ? Path(ellipseIn: CGRect(x: -a / 2, y: -a / 2, width: a, height: a)) : Path(roundedRect: CGRect(x: -a / 2, y: -a * 0.32, width: a, height: a * 0.64), cornerRadius: 1.4), with: .color(Self.party[i % 6]))
            }
        case .hearts:
            // One large heart grows, bursts and leaves many small ones rising.
            let beat = min(1, t / 0.9), pop = max(0, t - 1.1)
            if pop < 0.35 {
                let size = 46 + 210 * (1 - pow(1 - beat, 3)) + sin(t * 14) * 6 + pop * 500
                c.drawLayer { l in l.opacity = 1 - pop / 0.35; l.addFilter(.shadow(color: Color(chatRGB: 0xE8315F).opacity(0.5), radius: 24)); l.translateBy(x: w / 2, y: h * 0.44); l.fill(Self.heart(size), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xFF7A9C), Color(chatRGB: 0xE8315F)]), startPoint: CGPoint(x: 0, y: -size / 2), endPoint: CGPoint(x: 0, y: size / 2))) }
            }
            for i in 0..<46 {
                let age = t - 1.1 - r(i, 0) * 0.35; guard age > 0 else { continue }
                let out = 1 - exp(-2.6 * age), direction = r(i, 1) * 2 * .pi, x = w / 2 + cos(direction) * w * 0.55 * out * (0.3 + r(i, 2)) + sin(age * 2 + r(i, 3) * 6) * 16, y = h * 0.44 + sin(direction) * h * 0.24 * out - age * (70 + r(i, 4) * 130)
                var p = c; p.opacity = fade(t, end, 1.1); p.translateBy(x: x, y: y); p.rotate(by: .radians(sin(age * 2 + Double(i)) * 0.35)); p.fill(Self.heart(14 + r(i, 5) * 30), with: .color([Color(chatRGB: 0xFF5C86), Color(chatRGB: 0xE8315F), Color(chatRGB: 0xFFA3B8)][i % 3]))
            }
        case .balloons:
            for i in 0..<17 {
                let age = t - r(i, 0) * 1.5; guard age > 0 else { continue }
                let size = 62 + r(i, 1) * 54, x = w * (0.04 + 0.92 * r(i, 2)) + sin(age * 1.5 + r(i, 3) * 6) * 22, y = h + 90 - age * (h * 0.27 + r(i, 4) * h * 0.13) * (1 + age * 0.12), color = Self.party[i % 6]
                var p = c; p.translateBy(x: x, y: y); p.rotate(by: .radians(sin(age * 1.5 + r(i, 3) * 6) * 0.09))
                var line = Path(); line.move(to: CGPoint(x: 0, y: size * 0.62)); line.addCurve(to: CGPoint(x: sin(age * 3) * 7, y: size * 1.55), control1: CGPoint(x: 9, y: size * 0.9), control2: CGPoint(x: -9, y: size * 1.2)); p.stroke(line, with: .color(.gray.opacity(0.55)), lineWidth: 1)
                let body = CGRect(x: -size / 2, y: -size * 0.6, width: size, height: size * 1.2)
                p.fill(Path { $0.move(to: CGPoint(x: -5, y: size * 0.67)); $0.addLine(to: CGPoint(x: 5, y: size * 0.67)); $0.addLine(to: CGPoint(x: 0, y: size * 0.55)) }, with: .color(color))
                p.fill(Path(ellipseIn: body), with: .radialGradient(Gradient(colors: [color.mix(with: .white, by: 0.55), color, color.mix(with: .black, by: 0.18)]), center: CGPoint(x: -size * 0.18, y: -size * 0.28), startRadius: 0, endRadius: size * 0.95))
                p.fill(Path(ellipseIn: CGRect(x: -size * 0.29, y: -size * 0.42, width: size * 0.17, height: size * 0.26)), with: .color(.white.opacity(0.5)))
            }
        case .fireworks:
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.black.opacity(0.72 * fade(t, end))))
            c.blendMode = .plusLighter
            for k in 0..<7 {
                let begin = Double(k) * 0.6, age = t - begin; guard age > 0 else { continue }
                let x = w * (0.16 + 0.68 * r(k, 0)), y = h * (0.16 + 0.32 * r(k, 1)), color = [Color(chatRGB: 0xFF5C86), Color(chatRGB: 0xFFD36B), Color(chatRGB: 0x7BD0FF), Color(chatRGB: 0xC49BFF), Color(chatRGB: 0x8DF0B4)][k % 5]
                if age < 0.6 {
                    let q = 1 - pow(1 - age / 0.6, 2), py = h - (h - y) * q
                    c.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: py, width: 5, height: 26)), with: .linearGradient(Gradient(colors: [.white, color.opacity(0)]), startPoint: CGPoint(x: x, y: py), endPoint: CGPoint(x: x, y: py + 26)))
                } else if age < 2.5 {
                    let a = age - 0.6, out = 1 - exp(-3.2 * a), life = max(0, 1 - a / 1.9)
                    if a < 0.18 { c.fill(Path(ellipseIn: CGRect(x: x - 90, y: y - 90, width: 180, height: 180)), with: .radialGradient(Gradient(colors: [.white.opacity(0.9 * (1 - a / 0.18)), .clear]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 90)) }
                    for i in 0..<74 {
                        let heart = k == 3 || k == 6, d = Double(i) / 74 * 2 * .pi, radius = heart ? 1 : 0.55 + 0.45 * r(i, k + 3), reach = min(w, h) * 0.36
                        // Two of them open as a heart.
                        let dx = heart ? 16 * pow(sin(d), 3) / 17 : cos(d) * radius, dy = heart ? -(13 * cos(d) - 5 * cos(2 * d) - 2 * cos(3 * d) - cos(4 * d)) / 17 : sin(d) * radius
                        for trail in 0..<4 {
                            let o = 1 - exp(-3.2 * max(0, a - Double(trail) * 0.035)), size = (3.6 - Double(trail) * 0.7) * (0.6 + life * 0.5)
                            let px = x + dx * reach * o, py = y + dy * reach * o + 46 * a * a
                            c.fill(Path(ellipseIn: CGRect(x: px - size / 2, y: py - size / 2, width: size, height: size)), with: .color((trail == 0 && out < 0.7 ? Color.white : color).opacity(life * (1 - Double(trail) * 0.24) * (life < 0.45 ? 0.5 + 0.5 * r(i, Int(t * 24)) : 1))))
                        }
                    }
                }
            }
        case .lasers:
            let v = fade(t, end); c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(.black.opacity(0.78 * v))); c.blendMode = .plusLighter
            for i in 0..<14 {
                let left = i % 2 == 0, angle = (left ? -0.75 : -2.39) + sin(t * (1.3 + r(i, 0) * 1.2) + r(i, 1) * 6) * 0.72, from = CGPoint(x: left ? -20 : w + 20, y: h * 0.94), to = CGPoint(x: from.x + cos(angle) * h * 1.5, y: from.y + sin(angle) * h * 1.5)
                var line = Path(); line.move(to: from); line.addLine(to: to)
                let color = Color(hue: (t * 0.12 + Double(i) / 14).truncatingRemainder(dividingBy: 1), saturation: 0.85, brightness: 1)
                c.stroke(line, with: .color(color.opacity(0.16 * v)), lineWidth: 20); c.stroke(line, with: .color(color.opacity(0.45 * v)), lineWidth: 6); c.stroke(line, with: .color(.white.opacity(0.85 * v)), lineWidth: 1.4)
            }
        case .echo:
            let words = Text(text.isEmpty ? "💗" : String(text.prefix(60))).font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
            let resolved = c.resolve(words), box = resolved.measure(in: CGSize(width: w * 0.62, height: 200))
            for i in 0..<34 {
                let age = t - Double(i) * 0.065; guard age > 0, age < 3 else { continue }
                let q = 1 - pow(1 - min(1, age / 2.6), 2), depth = 0.35 + 1.5 * r(i, 0), x = w * (0.62 + (r(i, 1) - 0.5) * 1.5 * q), y = h * 0.8 - q * h * (0.35 + 0.75 * r(i, 2))
                var p = c; p.opacity = max(0, 1 - pow(age / 3, 2.4)); p.translateBy(x: x, y: y); p.rotate(by: .radians((r(i, 3) - 0.5) * 0.5 * q)); p.scaleBy(x: depth, y: depth)
                p.fill(Path(roundedRect: CGRect(x: -box.width / 2 - 14, y: -box.height / 2 - 9, width: box.width + 28, height: box.height + 18), cornerRadius: 19), with: .color(ChatStore.shared.theme.tint)); p.draw(resolved, in: CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height))
            }
        case .spotlight:
            let v = fade(t, end, 0.8), center = CGPoint(x: w * 0.6 + cos(t * 1.4) * 34 * max(0, 1 - t / 2), y: h * 0.74 + sin(t * 1.7) * 20 * max(0, 1 - t / 2))
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.42), .init(color: .black.opacity(0.86 * v), location: 0.62), .init(color: .black.opacity(0.9 * v), location: 1)]), center: center, startRadius: 0, endRadius: w * 0.95))
        case .stars:
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x090B2A).opacity(0.86 * fade(t, end)), Color(chatRGB: 0x2A1B5C).opacity(0.86 * fade(t, end))]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<90 { let a = 1 + r(i, 2) * 2.2; c.fill(Path(ellipseIn: CGRect(x: r(i, 0) * w, y: r(i, 1) * h * 0.92, width: a, height: a)), with: .color(.white.opacity(fade(t, end) * (0.35 + 0.65 * abs(sin(t * (1 + r(i, 3) * 2) + Double(i))))))) }
            for i in 0..<13 {
                let age = t - r(i, 4) * 3.2; guard age > 0, age < 1.1 else { continue }
                let q = age / 1.1, x = w * (0.25 + r(i, 5) * 1.0) - q * w * 0.75, y = h * r(i, 6) * 0.45 + q * h * 0.32
                var line = Path(); line.move(to: CGPoint(x: x, y: y)); line.addLine(to: CGPoint(x: x + 120, y: y - 82))
                c.stroke(line, with: .linearGradient(Gradient(colors: [.white.opacity(sin(q * .pi)), .white.opacity(0)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + 120, y: y - 82)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }
        case .kisses:
            for i in 0..<30 {
                let age = t - r(i, 0) * 2.6; guard age > 0, age < 2.1 else { continue }
                // Lands, stays for a moment, fades: like lipstick on the glass.
                let land = min(1, age / 0.22), scale = 2.6 - 1.6 * (1 - pow(1 - land, 3))
                symbol(c, Text(i % 6 == 5 ? "😘" : "💋").font(.system(size: 40 + r(i, 1) * 52)), w * (0.08 + 0.84 * r(i, 2)), h * (0.1 + 0.78 * r(i, 3)), scale: scale, turn: (r(i, 4) - 0.5) * 1.1, opacity: land * min(1, (2.1 - age) / 0.7))
            }
        case .roses:
            for i in 0..<64 {
                let age = t - r(i, 0) * 1.9; guard age > 0 else { continue }
                let x = w * (-0.1 + 1.2 * r(i, 1)) + sin(age * 1.6 + r(i, 2) * 6) * 40, y = -40 + age * (h * 0.24 + r(i, 3) * h * 0.2), size = 15 + r(i, 4) * 20
                var p = c; p.opacity = fade(t, end, 1); p.translateBy(x: x, y: y); p.rotate(by: .radians(age * (0.7 + r(i, 5) * 1.6) + Double(i))); p.scaleBy(x: 1, y: 0.45 + 0.55 * abs(cos(age * (1.2 + r(i, 6) * 1.5))))
                let petal = Path { $0.move(to: CGPoint(x: 0, y: size / 2)); $0.addCurve(to: CGPoint(x: 0, y: -size * 0.38), control1: CGPoint(x: size * 0.82, y: size * 0.1), control2: CGPoint(x: size * 0.5, y: -size * 0.72)); $0.addCurve(to: CGPoint(x: 0, y: size / 2), control1: CGPoint(x: -size * 0.5, y: -size * 0.72), control2: CGPoint(x: -size * 0.82, y: size * 0.1)) }
                p.fill(petal, with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xFF6B86), Color(chatRGB: i % 3 == 0 ? 0xA80F33 : 0xD3224C)]), startPoint: CGPoint(x: 0, y: -size / 2), endPoint: CGPoint(x: 0, y: size / 2)))
            }
        case .heartbeat:
            let phase = t.truncatingRemainder(dividingBy: 1), beat = exp(-pow((phase - 0.06) / 0.07, 2)) + 0.65 * exp(-pow((phase - 0.3) / 0.08, 2)), v = fade(t, end)
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .radialGradient(Gradient(colors: [.clear, Color(chatRGB: 0xE8315F).opacity((0.18 + 0.34 * beat) * v)]), center: CGPoint(x: w / 2, y: h * 0.45), startRadius: w * 0.3, endRadius: h * 0.68))
            for ring in 0..<3 { let q = (phase + Double(ring) / 3).truncatingRemainder(dividingBy: 1); var p = c; p.opacity = (1 - q) * 0.4 * v; p.translateBy(x: w / 2, y: h * 0.45); p.stroke(Self.heart(150 + q * 330), with: .color(Color(chatRGB: 0xFF7A9C)), lineWidth: 3) }
            c.drawLayer { l in l.opacity = v; l.addFilter(.shadow(color: Color(chatRGB: 0xE8315F).opacity(0.6), radius: 26 + 20 * beat)); l.translateBy(x: w / 2, y: h * 0.45); l.scaleBy(x: 1 + 0.17 * beat, y: 1 + 0.17 * beat); l.fill(Self.heart(150), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xFF8BA8), Color(chatRGB: 0xE02757)]), startPoint: CGPoint(x: 0, y: -75), endPoint: CGPoint(x: 0, y: 75))) }
        case .together:
            // Two lights find each other on the way around a heart and light it up.
            let v = fade(t, end), q = min(1, t / 2.6), size = min(w, h) * 0.62, center = CGPoint(x: w / 2, y: h * 0.45)
            func point(_ a: Double) -> CGPoint { CGPoint(x: center.x + 16 * pow(sin(a), 3) / 34 * size, y: center.y - (13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)) / 34 * size) }
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .color(Color(chatRGB: 0x16060F).opacity(0.66 * v)))
            let eased = q * q * (3 - 2 * q)
            for side in [1.0, -1.0] {
                let color = side > 0 ? Color(chatRGB: 0xFF6E92) : Color(chatRGB: 0x9A7BFF)
                var path = Path(); path.move(to: point(.pi)); for k in 1...60 { path.addLine(to: point(.pi - side * .pi * eased * Double(k) / 60)) }
                c.stroke(path, with: .color(color.opacity(0.25 * v)), style: StrokeStyle(lineWidth: 18, lineCap: .round)); c.stroke(path, with: .color(color.opacity(v)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                let head = point(.pi - side * .pi * eased); if q < 1 { c.fill(Path(ellipseIn: CGRect(x: head.x - 30, y: head.y - 30, width: 60, height: 60)), with: .radialGradient(Gradient(colors: [.white.opacity(v), color.opacity(0)]), center: head, startRadius: 0, endRadius: 30)) }
            }
            if t > 2.6 {
                let a = t - 2.6; var glow = c; glow.opacity = min(1, a / 0.5) * v * 0.85; glow.translateBy(x: center.x, y: center.y + size * 0.03); glow.fill(Self.heart(size * 0.95), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xFF6E92), Color(chatRGB: 0x9A7BFF)]), startPoint: CGPoint(x: -size / 2, y: -size / 2), endPoint: CGPoint(x: size / 2, y: size / 2)))
                for i in 0..<60 { let d = r(i, 0) * 2 * .pi, o = 1 - exp(-1.8 * a), reach = size * (0.35 + 0.65 * r(i, 1)), dot = 2 + r(i, 2) * 5; c.fill(Path(ellipseIn: CGRect(x: center.x + cos(d) * reach * o, y: center.y + sin(d) * reach * o, width: dot, height: dot)), with: .color((i % 2 == 0 ? Color(chatRGB: 0xFFC2D1) : Color(chatRGB: 0xD5C7FF)).opacity(v * max(0, 1 - a / 2.4)))) }
            }
        case .snow:
            // Three depths: far flakes are small and slow, near ones large and soft.
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x3C5F9E).opacity(0.42 * fade(t, end)), Color(chatRGB: 0x9CC3F0).opacity(0.16 * fade(t, end))]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<150 {
                let depth = r(i, 0), speed = h * (0.12 + depth * 0.26), fall = (r(i, 1) * h * 1.2 + t * speed).truncatingRemainder(dividingBy: h * 1.2) - h * 0.1
                let x = r(i, 2) * w * 1.1 - w * 0.05 + sin(t * (0.6 + r(i, 3)) + r(i, 4) * 6) * (10 + depth * 26), size = 2.5 + depth * depth * 13, v = fade(t, end, 1.2) * (0.55 + 0.45 * depth) * min(1, t / 0.9)
                if i % 6 == 0, depth > 0.35 { symbol(c, Text(Image(systemName: "snowflake")).font(.system(size: 13 + depth * 17, weight: .light)).foregroundStyle(.white), x, fall, turn: t * (0.4 + r(i, 5)), opacity: v) }
                else { c.fill(Path(ellipseIn: CGRect(x: x, y: fall, width: size, height: size)), with: .radialGradient(Gradient(colors: [.white.opacity(v), .white.opacity(v * 0.7), .white.opacity(0)]), center: CGPoint(x: x + size / 2, y: fall + size / 2), startRadius: 0, endRadius: size / 2)) }
            }
        case .bubbles:
            for i in 0..<26 {
                let age = t - r(i, 0) * 2.1, life = 2 + r(i, 1) * 1.6; guard age > 0, age < life + 0.22 else { continue }
                let size = 28 + r(i, 2) * 74, x = w * (0.06 + 0.88 * r(i, 3)) + sin(age * 1.7 + r(i, 4) * 6) * 24, y = h * (0.78 + 0.3 * r(i, 5)) - min(age, life) * h * (0.17 + r(i, 6) * 0.12)
                if age > life {
                    // It bursts into a few drops.
                    let q = (age - life) / 0.22; for k in 0..<9 { let a = Double(k) / 9 * 2 * .pi, reach = size * (0.5 + 0.25 * q); c.fill(Path(ellipseIn: CGRect(x: x + cos(a) * reach - 1.8, y: y + sin(a) * reach - 1.8, width: 3.6, height: 3.6)), with: .color(Color(chatRGB: 0x9FC8FF).opacity(1 - q))) }; continue
                }
                let grown = size * min(1, 0.3 + age * 2.4), wobble = sin(age * 5 + Double(i)) * 0.035
                let box = CGRect(x: x - grown / 2 * (1 + wobble), y: y - grown / 2 * (1 - wobble), width: grown * (1 + wobble), height: grown * (1 - wobble)), v = fade(t, end), ring = Path(ellipseIn: box)
                c.fill(ring, with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.03 * v), location: 0), .init(color: Color(chatRGB: 0xA7D8FF).opacity(0.10 * v), location: 0.68), .init(color: Color(chatRGB: 0xE2A6FF).opacity(0.36 * v), location: 0.9), .init(color: Color(chatRGB: 0x8FF0E0).opacity(0.5 * v), location: 1)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: grown / 2))
                c.stroke(ring, with: .conicGradient(Gradient(colors: [0x7CC8FF, 0xE79BFF, 0xFFB3C9, 0xFFE59A, 0x8FF0D4, 0x7CC8FF].map { Color(chatRGB: $0).opacity(0.85 * v) }), center: CGPoint(x: x, y: y), angle: .radians(age * 1.2 + Double(i))), lineWidth: 1.4)
                c.fill(Path(ellipseIn: CGRect(x: x - grown * 0.29, y: y - grown * 0.33, width: grown * 0.2, height: grown * 0.13)), with: .color(.white.opacity(0.85 * v))); c.fill(Path(ellipseIn: CGRect(x: x + grown * 0.19, y: y + grown * 0.24, width: grown * 0.08, height: grown * 0.06)), with: .color(.white.opacity(0.55 * v)))
            }
        case .aurora:
            let v = fade(t, end, 1.1) * min(1, t / 0.8)
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x040B22).opacity(0.9 * v), Color(chatRGB: 0x0A2236).opacity(0.8 * v)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<70 { let a = 1 + r(i, 2) * 1.9; c.fill(Path(ellipseIn: CGRect(x: r(i, 0) * w, y: r(i, 1) * h * 0.8, width: a, height: a)), with: .color(.white.opacity(v * (0.3 + 0.6 * abs(sin(t * (0.8 + r(i, 3) * 1.6) + Double(i))))))) }
            // Softened as a whole, so the strips flow into one curtain.
            c.addFilter(.blur(radius: 9)); c.blendMode = .plusLighter
            c.drawLayer { c in
            c.blendMode = .plusLighter
            for band in 0..<3 {
                let b = Double(band), colors: [UInt32] = [[0x35F0A0, 0x1FB6C9], [0x5CF5C8, 0x6A6BFF], [0x9BFF9E, 0xD05BFF]][band], step = w / 44
                for k in 0...44 {
                    // Curtains of light: many thin upright strips along a slow wave.
                    let x = Double(k) * step, u = Double(k) / 44, base = h * (0.4 + 0.1 * b) + sin(u * 5 + t * (0.7 + 0.15 * b) + b * 2) * h * 0.06 + sin(u * 11 - t * 0.9 + b) * h * 0.02
                    let tall = h * (0.24 + 0.08 * sin(u * 7 + t * 1.3 + b * 3)), bright = v * (0.2 + 0.16 * sin(u * 17 + t * 2.1 + b * 5))
                    c.fill(Path(CGRect(x: x - step * 0.7, y: base - tall, width: step * 2.4, height: tall * 1.25)), with: .linearGradient(Gradient(stops: [.init(color: Color(chatRGB: colors[1]).opacity(0), location: 0), .init(color: Color(chatRGB: colors[1]).opacity(bright * 0.7), location: 0.4), .init(color: Color(chatRGB: colors[0]).opacity(bright), location: 0.78), .init(color: Color(chatRGB: colors[0]).opacity(0), location: 1)]), startPoint: CGPoint(x: x, y: base - tall), endPoint: CGPoint(x: x, y: base + tall * 0.25)))
                }
            }
            }
        case .butterflies:
            for i in 0..<20 {
                let age = t - r(i, 0) * 1.5; guard age > 0 else { continue }
                let left = i % 2 == 0, q = age * (0.24 + r(i, 1) * 0.12), size = 17 + r(i, 2) * 21
                let x = (left ? -0.12 + q * 1.35 : 1.12 - q * 1.35) * w + sin(age * 2.2 + r(i, 3) * 6) * 30, y = h * (0.92 - r(i, 4) * 0.62) - age * h * 0.075 + sin(age * 3.1 + r(i, 5) * 6) * 26
                let flap = 0.28 + 0.72 * abs(cos(age * (8 + r(i, 6) * 4) + Double(i))), pair: (UInt32, UInt32) = [(0xFF7BA5, 0xC93B7C), (0x9C8BFF, 0x5A45D6), (0x6FC6FF, 0x2B78E0), (0xFFC35C, 0xF07A3A)][i % 4]
                var p = c; p.opacity = fade(t, end, 0.9); p.translateBy(x: x, y: y); p.rotate(by: .radians((left ? 0.55 : -0.55) + sin(age * 2) * 0.22))
                for side in [1.0, -1.0] {
                    var wing = p; wing.scaleBy(x: side * flap, y: 1)
                    let upper = Path { $0.move(to: .zero); $0.addCurve(to: CGPoint(x: size, y: -size * 0.72), control1: CGPoint(x: size * 0.2, y: -size * 0.85), control2: CGPoint(x: size * 0.72, y: -size * 1.12)); $0.addCurve(to: .zero, control1: CGPoint(x: size * 1.18, y: -size * 0.12), control2: CGPoint(x: size * 0.5, y: size * 0.12)) }
                    let lower = Path { $0.move(to: .zero); $0.addCurve(to: CGPoint(x: size * 0.62, y: size * 0.68), control1: CGPoint(x: size * 0.55, y: size * 0.02), control2: CGPoint(x: size * 0.92, y: size * 0.34)); $0.addCurve(to: .zero, control1: CGPoint(x: size * 0.36, y: size * 0.92), control2: CGPoint(x: size * 0.08, y: size * 0.5)) }
                    let paint = GraphicsContext.Shading.radialGradient(Gradient(colors: [Color(chatRGB: pair.0).mix(with: .white, by: 0.35), Color(chatRGB: pair.0), Color(chatRGB: pair.1)]), center: .zero, startRadius: 0, endRadius: size * 1.15)
                    wing.fill(lower, with: paint); wing.fill(upper, with: paint); wing.stroke(upper, with: .color(Color(chatRGB: pair.1).opacity(0.8)), lineWidth: 0.9)
                    wing.fill(Path(ellipseIn: CGRect(x: size * 0.62, y: -size * 0.68, width: size * 0.17, height: size * 0.17)), with: .color(.white.opacity(0.8)))
                }
                p.fill(Path(roundedRect: CGRect(x: -1.4, y: -size * 0.4, width: 2.8, height: size * 0.86), cornerRadius: 1.4), with: .color(Color(chatRGB: 0x3A2740)))
            }
        case .sunrise:
            let v = fade(t, end, 1.1), q = min(1, t / 3.6), up = q * q * (3 - 2 * q), x = w / 2, y = h * (1.02 - 0.5 * up)
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0x2E2A6B).mix(with: Color(chatRGB: 0x6FB7F2), by: up).opacity(0.86 * v), Color(chatRGB: 0xC4567E).mix(with: Color(chatRGB: 0xFFC9A3), by: up).opacity(0.84 * v), Color(chatRGB: 0xFF9A4D).opacity(0.86 * v)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            var beams = c; beams.blendMode = .plusLighter; beams.translateBy(x: x, y: y); beams.rotate(by: .radians(t * 0.09))
            for k in 0..<14 { let a = Double(k) / 14 * 2 * .pi, wide = 0.075 + 0.03 * sin(t + Double(k)); beams.fill(Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: cos(a - wide) * h, y: sin(a - wide) * h)); $0.addLine(to: CGPoint(x: cos(a + wide) * h, y: sin(a + wide) * h)); $0.closeSubpath() }, with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFE3A0).opacity(0.36 * v * up), .clear]), center: .zero, startRadius: 40, endRadius: h * 0.75)) }
            c.fill(Path(ellipseIn: CGRect(x: x - 190, y: y - 190, width: 380, height: 380)), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFE9AE).opacity(0.85 * v), Color(chatRGB: 0xFFB35C).opacity(0.3 * v), .clear]), center: CGPoint(x: x, y: y), startRadius: 30, endRadius: 190))
            c.fill(Path(ellipseIn: CGRect(x: x - 62, y: y - 62, width: 124, height: 124)), with: .linearGradient(Gradient(colors: [Color(chatRGB: 0xFFF6D6).opacity(v), Color(chatRGB: 0xFFC24F).opacity(v)]), startPoint: CGPoint(x: x, y: y - 62), endPoint: CGPoint(x: x, y: y + 62)))
            for layer in 0..<2 {
                let l = Double(layer), top = h * (0.8 + 0.09 * l)
                let hill = Path { $0.move(to: CGPoint(x: 0, y: h)); $0.addLine(to: CGPoint(x: 0, y: top)); $0.addCurve(to: CGPoint(x: w, y: top + 12), control1: CGPoint(x: w * 0.32, y: top - 78 + 70 * l), control2: CGPoint(x: w * 0.68, y: top + 66 - 96 * l)); $0.addLine(to: CGPoint(x: w, y: h)); $0.closeSubpath() }
                c.fill(hill, with: .color(Color(chatRGB: layer == 0 ? 0x8C4A78 : 0x53315F).opacity(0.88 * v)))
            }
        default: break
        }
    }
    static func heart(_ size: Double) -> Path { ChatShapes.heart(size) }
}

/// How a bubble arrives: it slams down, swells up or appears softly.
struct ChatArrival: ViewModifier {
    let effect: ChatEffect?
    let trigger: Int
    let mine: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    private struct Pose { var scale = 1.0, turn = 0.0, x = 0.0, y = 0.0, opacity = 1.0 }
    func body(content: Content) -> some View {
        if let effect, !calm, [.slam, .loud, .gentle].contains(effect) {
            content.keyframeAnimator(initialValue: Pose(), trigger: trigger) { view, pose in
                view.scaleEffect(pose.scale, anchor: mine ? .bottomTrailing : .bottomLeading).rotationEffect(.degrees(pose.turn)).offset(x: pose.x, y: pose.y).opacity(pose.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    switch effect {
                    case .slam: MoveKeyframe(2.3); CubicKeyframe(2.5, duration: 0.18); CubicKeyframe(0.92, duration: 0.13); SpringKeyframe(1, duration: 0.4, spring: .bouncy)
                    case .loud: MoveKeyframe(0.6); SpringKeyframe(1.75, duration: 0.45, spring: .bouncy); LinearKeyframe(1.75, duration: 0.55); SpringKeyframe(1, duration: 0.5, spring: .snappy)
                    default: MoveKeyframe(0.45); LinearKeyframe(0.5, duration: 0.9); CubicKeyframe(1, duration: 1.1)
                    }
                }
                KeyframeTrack(\.turn) {
                    if effect == .loud { LinearKeyframe(0, duration: 0.35); for k in 0..<9 { LinearKeyframe(k.isMultiple(of: 2) ? 3.2 : -3.2, duration: 0.07) }; LinearKeyframe(0, duration: 0.07) }
                    else if effect == .slam { MoveKeyframe(-7); LinearKeyframe(-7, duration: 0.18); CubicKeyframe(0, duration: 0.13) } else { LinearKeyframe(0, duration: 0.1) }
                }
                KeyframeTrack(\.opacity) {
                    if effect == .gentle { MoveKeyframe(0); CubicKeyframe(0.55, duration: 0.9); CubicKeyframe(1, duration: 1.1) } else { MoveKeyframe(0); LinearKeyframe(1, duration: 0.12) }
                }
            }
        } else { content }
    }
}

/// Invisible ink: glittering dust that a finger wipes away.
struct ChatInk: ViewModifier {
    // The positions never change. Only the small movements depend on the clock.
    private static let seeds: [CGPoint] = (0..<520).map { index in
        let a = sin(Double(index) * 12.9898) * 43758.5453
        let b = sin(Double(index) * 78.233) * 12543.123
        return CGPoint(x: a - floor(a), y: b - floor(b))
    }
    let active: Bool
    let dust: Color
    @State private var revealed = false
    @State private var hiding: Task<Void, Never>?
    @Environment(\.resting) private var resting
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content) -> some View {
        if active {
            content.blur(radius: revealed ? 0 : 14).opacity(revealed ? 1 : 0.25)
                .overlay {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: revealed || calm || resting)) { line in
                        Canvas(rendersAsynchronously: true) { c, s in
                            let t = line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                            let count = Int(min(520, s.width * s.height / 34))
                            // Batch equally bright dots, keeping the colour dynamic in dark mode.
                            var paths = Array(repeating: Path(), count: 16)
                            for i in 0..<count {
                                let seed = Self.seeds[i], phase = Double(i)
                                let x = seed.x * s.width + sin(t * 1.3 + phase) * 3
                                let y = seed.y * s.height + cos(t * 1.1 + phase) * 3
                                let d = 0.8 + abs(sin(t * 2 + phase * 1.7)) * 1.7
                                let level = Int((15 * abs(sin(t * 1.6 + phase))).rounded())
                                paths[level].addEllipse(in: CGRect(x: x, y: y, width: d, height: d))
                            }
                            for i in paths.indices where !paths[i].isEmpty {
                                c.fill(paths[i], with: .color(dust.opacity(0.35 + 0.04 * Double(i))))
                            }
                        }
                    }.opacity(revealed ? 0 : 1).allowsHitTesting(false)
                }
                .contentShape(Rectangle()).onTapGesture { show() }
                .animation(.easeInOut(duration: 0.5), value: revealed)
                .accessibilityElement(children: revealed ? .combine : .ignore).accessibilityLabel(revealed ? "" : "Nachricht mit Geheimtinte. Doppeltippen zum Lesen.").accessibilityAction { show() }
        } else { content }
    }
    private func show() { revealed.toggle(); Haptics.impact(.soft); hiding?.cancel(); if revealed { hiding = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { revealed = false } } } }
}
