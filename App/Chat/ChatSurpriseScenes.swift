import SwiftUI

/// The twelve scenes for a surprise. Each is a small world of its own that carries the words.
enum SurpriseEffect: String, CaseIterable, Identifiable {
    case lanterns, letter, constellation, blossom, rocket, polaroid, candles, tide, carousel, galaxy, firefly, ribbon
    var id: String { rawValue }
    var title: String { switch self {
    case .lanterns: "Laternen"; case .letter: "Liebesbrief"; case .constellation: "Sternbild"; case .blossom: "Kirschblüte"; case .rocket: "Rakete"; case .polaroid: "Polaroid"
    case .candles: "Kerzenherz"; case .tide: "In den Sand"; case .carousel: "Karussell"; case .galaxy: "Galaxie"; case .firefly: "Glühwürmchen"; case .ribbon: "Seidenband" } }
    var detail: String { switch self {
    case .lanterns: "Leuchtende Laternen steigen über einen stillen See"; case .letter: "Ein Umschlag öffnet sich, der Brief gleitet heraus"; case .constellation: "Sterne verbinden sich zu einem Herz"
    case .blossom: "Ein Zweig blüht auf, Blüten treiben vorbei"; case .rocket: "Sie startet und zerspringt in ein Funkenherz"; case .polaroid: "Dein Profilbild entwickelt sich langsam"
    case .candles: "Kerze für Kerze geht ein Herz an"; case .tide: "Eine Welle zieht sich zurück und lässt Worte da"; case .carousel: "Lichter und Herzen drehen sich im Abendrot"
    case .galaxy: "Hunderte Sterne wirbeln zueinander"; case .firefly: "Sie suchen sich auf der Wiese und finden ein Herz"; case .ribbon: "Ein Band schwingt sich zur Schleife" } }
    var symbol: String { switch self {
    case .lanterns: "lamp.ceiling.fill"; case .letter: "envelope.open.fill"; case .constellation: "sparkles"; case .blossom: "camera.macro"; case .rocket: "paperplane.fill"; case .polaroid: "photo.artframe"
    case .candles: "flame.fill"; case .tide: "water.waves"; case .carousel: "circle.hexagongrid.fill"; case .galaxy: "hurricane"; case .firefly: "lightbulb.fill"; case .ribbon: "gift.fill" } }
    /// The sky of the scene, top to bottom.
    var sky: [UInt32] { switch self {
    case .lanterns: [0x080D2B, 0x2B2358, 0x8A4668]; case .letter: [0xFFD9E2, 0xF9A8C0, 0xD9678F]; case .constellation: [0x050818, 0x0F1A44, 0x2A2C6E]; case .blossom: [0xDDF0FF, 0xFFE9F1, 0xFFC9DC]
    case .rocket: [0x070A24, 0x1B1E56, 0x5B3A86]; case .polaroid: [0xF3E6D8, 0xE8CDB9, 0xC99A86]; case .candles: [0x120608, 0x2A0E12, 0x4A1A16]; case .tide: [0xF6E2B8, 0xEFD3A0, 0xE3BE86]
    case .carousel: [0x2A1B52, 0x8C3F78, 0xF08A6B]; case .galaxy: [0x04030F, 0x120A33, 0x2A0F45]; case .firefly: [0x0B2038, 0x16475A, 0x3E7A62]; case .ribbon: [0x2A0A1E, 0x5E1436, 0xA82A57] } }
    /// When the words begin, and where they stand (share of the height).
    var words: (start: Double, y: Double) { switch self {
    case .lanterns: (1.4, 0.36); case .letter: (2.5, 0.38); case .constellation: (2.9, 0.68); case .blossom: (2.0, 0.66); case .rocket: (2.9, 0.68); case .polaroid: (3.4, 0.76)
    case .candles: (3.0, 0.74); case .tide: (2.7, 0.55); case .carousel: (1.7, 0.74); case .galaxy: (2.8, 0.72); case .firefly: (3.3, 0.66); case .ribbon: (2.7, 0.72) } }
    var ink: Color { switch self { case .letter: Color(chatRGB: 0x6B2440); case .blossom: Color(chatRGB: 0x7A2A4E); case .tide: Color(chatRGB: 0x7A5228); case .polaroid: Color(chatRGB: 0x5A3A30); default: .white } }
    var bright: Bool { [.letter, .blossom, .tide, .polaroid].contains(self) }
    var design: Font.Design { switch self { case .letter, .polaroid, .constellation, .candles: .serif; default: .rounded } }
    /// Long words get the time they need.
    func seconds(_ text: String) -> Double { words.start + 4.4 + min(12, Double(text.count) * 0.055) }
}

/// Draws every glyph a little later than the one before.
private struct WordsRise: TextRenderer {
    let t: Double
    let pace: Double
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var index = 0.0
        for line in layout { for run in line { for glyph in run {
            let p = min(1, max(0, (t - index * pace) / 0.55)), soft = 1 - pow(1 - p, 3); index += 1
            guard p > 0 else { continue }
            var copy = context; copy.opacity = soft; copy.translateBy(x: 0, y: (1 - soft) * 14)
            if p < 1 { copy.addFilter(.blur(radius: (1 - soft) * 5)) }
            copy.draw(glyph)
        } } }
    }
}

/// The scene with its words. Everything follows from the elapsed time.
struct SurpriseScene: View {
    let effect: SurpriseEffect
    let text: String
    var color: String?
    /// Whose picture appears in the polaroid.
    var mine = false
    var small = false
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var calm
    private var tint: [Color] { (color?.split(separator: ",").compactMap { Color(chatHex: String($0)) }).flatMap { $0.isEmpty ? nil : $0 } ?? [] }
    var body: some View {
        GeometryReader { room in
            TimelineView(.animation(minimumInterval: small ? 1 / 30 : 1 / 60, paused: calm && Date.now.timeIntervalSince(start) > 3)) { line in
                let t = max(0, line.date.timeIntervalSince(start)), size = room.size, shown = calm ? 60.0 : t
                ZStack {
                    LinearGradient(colors: effect.sky.map(Color.init(chatRGB:)), startPoint: .top, endPoint: .bottom)
                    if effect == .polaroid { SurprisePolaroid(t: calm ? 9 : t, size: size, mine: mine) }
                    else { Canvas(rendersAsynchronously: false) { context, area in SurpriseArt(effect: effect, tint: tint, t: calm ? 7 + min(0, t) : t).draw(&context, area) } }
                    words(t: shown, size: size)
                }.opacity(calm ? min(1, t / 0.5) : 1)
            }
        }.ignoresSafeArea().accessibilityElement(children: .ignore).accessibilityLabel(text.isEmpty ? "Überraschung: " + effect.title : text)
    }
    private func words(t: Double, size: CGSize) -> some View {
        let scale = size.width / 393, base = text.count > 220 ? 19.0 : text.count > 120 ? 22.0 : text.count > 50 ? 27.0 : 33.0, width = size.width * (effect == .letter ? 0.64 : 0.82)
        let ink: AnyShapeStyle = tint.isEmpty ? AnyShapeStyle(effect.ink) : AnyShapeStyle(LinearGradient(colors: tint.map { effect.bright ? $0.mix(with: .black, by: 0.25) : $0.mix(with: .white, by: 0.45) }, startPoint: .topLeading, endPoint: .bottomTrailing))
        return Text(text).font(.system(size: base * scale, weight: effect.design == .serif ? .semibold : .bold, design: effect.design)).italic(effect == .letter || effect == .polaroid)
            .multilineTextAlignment(.center).lineSpacing(3 * scale).minimumScaleFactor(0.4)
            .textRenderer(WordsRise(t: t - effect.words.start, pace: min(0.05, 2.2 / Double(max(1, text.count)))))
            .foregroundStyle(ink).shadow(color: effect.bright ? .white.opacity(0.7) : .black.opacity(0.6), radius: effect.bright ? 1 : 10 * scale, y: effect.bright ? 1 : 2)
            .frame(width: width, height: size.height * (effect == .letter ? 0.32 : 0.34)).position(x: size.width / 2, y: size.height * effect.words.y)
    }
}

/// A frame falls onto the table and the picture of the sender slowly appears in it.
private struct SurprisePolaroid: View {
    let t: Double
    let size: CGSize
    let mine: Bool
    var body: some View {
        let side = min(size.width * 0.66, size.height * 0.36), fall = min(1, max(0, (t - 0.5) / 0.7)), settle = 1 - pow(1 - fall, 3), develop = min(1, max(0, (t - 1.4) / 2.4))
        ZStack {
            Canvas { c, s in
                for i in 0..<16 {
                    let a = Double(i), x = s.width * (0.5 + 0.55 * sin(a * 2.4 + t * 0.07)), y = s.height * (a / 16) + sin(t * 0.5 + a) * 14, radius = s.width * (0.06 + 0.05 * (sin(a * 7) + 1))
                    c.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(.white.opacity(0.12 + 0.05 * sin(t + a))))
                }
            }
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(colors: [Color(chatRGB: 0xFF8FB0), Color(chatRGB: 0xB46BE0)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let image = mine ? AvatarStore.shared.mine : AvatarStore.shared.partner { Image(uiImage: image).resizable().scaledToFill() }
                    else { Image(systemName: "heart.fill").font(.system(size: side * 0.42)).foregroundStyle(.white) }
                }.frame(width: side * 0.88, height: side * 0.88).clipped()
                    .saturation(develop).contrast(0.55 + 0.45 * develop).blur(radius: (1 - develop) * 9).overlay(Color(chatRGB: 0x3A3530).opacity(1 - develop)).clipped()
                    .padding(.top, side * 0.06)
                Spacer(minLength: 0)
                Image(systemName: "heart.fill").font(.system(size: side * 0.09)).foregroundStyle(Color(chatRGB: 0xE8315F)).scaleEffect(develop < 1 ? 0.001 : 1 + 0.08 * sin(t * 4)).animation(.spring(duration: 0.5, bounce: 0.5), value: develop < 1)
                Spacer(minLength: 0)
            }.frame(width: side, height: side * 1.2).background(Color(chatRGB: 0xFFFDF8), in: RoundedRectangle(cornerRadius: side * 0.02))
                .shadow(color: .black.opacity(0.28), radius: 18 + (1 - settle) * 30, y: 10 + (1 - settle) * 40)
                .rotationEffect(.degrees(-4 + (1 - settle) * 26 + sin(t * 0.8) * 0.6)).scaleEffect(1.7 - 0.7 * settle).opacity(min(1, fall * 4))
                .position(x: size.width / 2, y: size.height * 0.36)
            // The flash of the camera.
            Color.white.opacity(max(0, 0.95 - abs(t - 0.28) * 4.5))
        }
    }
}

/// Everything that is drawn by hand.
struct SurpriseArt {
    let effect: SurpriseEffect
    let tint: [Color]
    let t: Double
    /// One soft light, drawn once and then only scaled and coloured.
    #if os(watchOS)
    @MainActor private static let light: UIImage = {
        let colors = [1, 0.45, 0.1, 0].map { CGColor(gray: 1, alpha: $0) } as CFArray
        let c = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: colors, locations: [0, 0.22, 0.55, 1])!, startCenter: CGPoint(x: 64, y: 64), startRadius: 0, endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
        return UIImage(cgImage: c.makeImage()!).withRenderingMode(.alwaysTemplate)
    }()
    #else
    @MainActor private static let light = UIGraphicsImageRenderer(size: CGSize(width: 128, height: 128)).image { c in
        let colors = [UIColor.white, UIColor.white.withAlphaComponent(0.45), UIColor.white.withAlphaComponent(0.1), UIColor.white.withAlphaComponent(0)].map(\.cgColor) as CFArray
        c.cgContext.drawRadialGradient(CGGradient(colorsSpace: nil, colors: colors, locations: [0, 0.22, 0.55, 1])!, startCenter: CGPoint(x: 64, y: 64), startRadius: 0, endCenter: CGPoint(x: 64, y: 64), endRadius: 64, options: [])
    }.withRenderingMode(.alwaysTemplate)
    #endif
    private func r(_ i: Int, _ k: Int) -> Double { let v = sin(Double(i) * 12.9898 + Double(k) * 78.233 + 4.1) * 43758.5453; return v - floor(v) }
    private func ease(_ from: Double, _ length: Double) -> Double { let p = min(1, max(0, (t - from) / length)); return p * p * (3 - 2 * p) }
    private func out(_ from: Double, _ length: Double) -> Double { let p = min(1, max(0, (t - from) / length)); return 1 - pow(1 - p, 3) }
    private func hex(_ value: UInt32) -> Color { Color(chatRGB: value) }
    /// The outline of a heart around a middle, `a` from 0 to 1.
    private func heart(_ a: Double, _ x: Double, _ y: Double, _ size: Double) -> CGPoint {
        let v = a * 2 * .pi; return CGPoint(x: x + 16 * pow(sin(v), 3) / 33 * size, y: y - (13 * cos(v) - 5 * cos(2 * v) - 2 * cos(3 * v) - cos(4 * v) + 2.5) / 33 * size)
    }

    @MainActor func draw(_ c: inout GraphicsContext, _ s: CGSize) {
        let w = Double(s.width), h = Double(s.height), u = w / 393
        var soft = c.resolve(Image(uiImage: Self.light))
        func glow(_ x: Double, _ y: Double, _ size: Double, _ color: Color, _ opacity: Double) {
            guard opacity > 0.01, size > 0.5 else { return }
            var p = c; p.opacity = min(1, opacity); p.blendMode = .plusLighter; soft.shading = .color(color); p.draw(soft, in: CGRect(x: x - size, y: y - size, width: size * 2, height: size * 2))
        }
        func dot(_ x: Double, _ y: Double, _ radius: Double, _ color: Color) { c.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(color)) }
        func stars(_ count: Int, below: Double = 1) { for i in 0..<count { let twinkle = 0.35 + 0.65 * abs(sin(t * (0.6 + r(i, 3)) + r(i, 4) * 6)); dot(w * r(i, 0), h * below * r(i, 1), (0.5 + r(i, 2) * 1.3) * u, .white.opacity(twinkle * 0.85)) } }
        func petal(_ x: Double, _ y: Double, _ size: Double, _ turn: Double, _ flip: Double, _ color: Color) {
            var p = c; p.translateBy(x: x, y: y); p.rotate(by: .radians(turn)); p.scaleBy(x: 1, y: flip)
            p.fill(Path { q in q.move(to: CGPoint(x: 0, y: size)); q.addCurve(to: CGPoint(x: 0, y: -size * 0.8), control1: CGPoint(x: size * 0.95, y: size * 0.3), control2: CGPoint(x: size * 0.6, y: -size)); q.addCurve(to: CGPoint(x: 0, y: size), control1: CGPoint(x: -size * 0.6, y: -size), control2: CGPoint(x: -size * 0.95, y: size * 0.3)) }, with: .linearGradient(Gradient(colors: [.white, color]), startPoint: CGPoint(x: 0, y: -size), endPoint: CGPoint(x: 0, y: size)))
        }
        let accent = tint.first ?? hex(0xFF7FA6)
        switch effect {
        case .lanterns:
            stars(70, below: 0.55); let shore = h * 0.84
            c.fill(Path { p in p.move(to: CGPoint(x: 0, y: shore)); for k in 0...24 { let x = w * Double(k) / 24; p.addLine(to: CGPoint(x: x, y: shore - (22 + 26 * sin(Double(k) * 0.55) + 12 * sin(Double(k) * 1.7)) * u)) }; p.addLine(to: CGPoint(x: w, y: shore)); p.closeSubpath() }, with: .color(hex(0x1A1436)))
            c.fill(Path(CGRect(x: 0, y: shore, width: w, height: h - shore)), with: .linearGradient(Gradient(colors: [hex(0x5A3358), hex(0x14102E)]), startPoint: CGPoint(x: 0, y: shore), endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<34 {
                let depth = r(i, 0), age = t + 1.2 - Double(i) * 0.17; guard age > 0 else { continue }
                let size = (13 + 34 * depth * depth) * u, x = w * (0.04 + 0.92 * r(i, 1)) + sin(age * 0.7 + r(i, 2) * 6) * 16 * u, y = shore - 6 - age * h * (0.055 + 0.075 * depth), flame = 0.82 + 0.18 * sin(t * 9 + Double(i) * 2)
                guard y > -80 * u else { continue }
                glow(x, y, size * 3.1, hex(0xFF9B3D), 0.5 * flame); glow(x, 2 * shore - y, size * 1.7, hex(0xFF9B3D), 0.12 * flame * min(1, max(0, 1 - (shore - y) / (h * 0.45))))
                var p = c; p.translateBy(x: x, y: y); p.rotate(by: .radians(sin(age * 1.1 + Double(i)) * 0.07))
                p.fill(Path { q in q.move(to: CGPoint(x: -size * 0.36, y: size * 0.6)); q.addCurve(to: CGPoint(x: -size * 0.32, y: -size * 0.62), control1: CGPoint(x: -size * 0.72, y: size * 0.1), control2: CGPoint(x: -size * 0.66, y: -size * 0.45)); q.addQuadCurve(to: CGPoint(x: size * 0.32, y: -size * 0.62), control: CGPoint(x: 0, y: -size * 0.86)); q.addCurve(to: CGPoint(x: size * 0.36, y: size * 0.6), control1: CGPoint(x: size * 0.66, y: -size * 0.45), control2: CGPoint(x: size * 0.72, y: size * 0.1)); q.closeSubpath() }, with: .linearGradient(Gradient(colors: [hex(0xD4502A), hex(0xFF9A3F), hex(0xFFE9A3)]), startPoint: CGPoint(x: 0, y: -size * 0.8), endPoint: CGPoint(x: 0, y: size * 0.6)))
                p.fill(Path(ellipseIn: CGRect(x: -size * 0.34, y: size * 0.5, width: size * 0.68, height: size * 0.18)), with: .color(hex(0xFFF6D0)))
            }
        case .letter:
            for i in 0..<18 { let age = t * 0.5 + r(i, 0) * 9, y = h + 40 - (age * h * 0.12).truncatingRemainder(dividingBy: h + 80); var p = c; p.opacity = 0.34; p.translateBy(x: w * r(i, 1) + sin(age * 2) * 14, y: y); p.rotate(by: .radians(sin(age + Double(i)) * 0.4)); p.fill(ChatShapes.heart((12 + 22 * r(i, 2)) * u), with: .color(.white)) }
            let drop = out(0, 0.8), open = ease(0.95, 0.55), slide = ease(1.4, 1.0), ew = w * 0.82, eh = ew * 0.62, cx = w / 2, top = h * (0.62 + 0.1 * slide) - (1 - drop) * h * 0.8, left = cx - ew / 2
            var shade = c; shade.addFilter(.shadow(color: hex(0x7A1F45).opacity(0.4), radius: 18 * u, y: 12 * u)); shade.fill(Path(roundedRect: CGRect(x: left, y: top, width: ew, height: eh), cornerRadius: 12 * u), with: .color(hex(0xC94A78)))
            func flap() { let tip = top + eh * 0.62 * cos(open * .pi); c.fill(Path { p in p.move(to: CGPoint(x: left + 4, y: top + 4)); p.addLine(to: CGPoint(x: cx, y: tip)); p.addLine(to: CGPoint(x: left + ew - 4, y: top + 4)); p.closeSubpath() }, with: .color(open > 0.5 ? hex(0xB23C69) : hex(0xF07FA3))) }
            if open > 0.5 { flap() }
            if slide > 0 {
                let ph = h * 0.43 * (0.55 + 0.45 * slide), pw = ew * 0.9, target = h * 0.38 - ph / 2, y = (top + 16 * u) * (1 - slide) + target * slide
                var p = c; p.addFilter(.shadow(color: .black.opacity(0.18), radius: 10 * u, y: 5 * u)); p.fill(Path(roundedRect: CGRect(x: cx - pw / 2, y: y, width: pw, height: max(ph, top + eh * 0.5 - y)), cornerRadius: 7 * u), with: .linearGradient(Gradient(colors: [hex(0xFFFCF5), hex(0xFBEFE0)]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + ph)))
            }
            c.fill(Path { p in p.move(to: CGPoint(x: left, y: top + 10 * u)); p.addLine(to: CGPoint(x: cx, y: top + eh * 0.58)); p.addLine(to: CGPoint(x: left + ew, y: top + 10 * u)); p.addLine(to: CGPoint(x: left + ew, y: top + eh - 12 * u)); p.addQuadCurve(to: CGPoint(x: left + ew - 12 * u, y: top + eh), control: CGPoint(x: left + ew, y: top + eh)); p.addLine(to: CGPoint(x: left + 12 * u, y: top + eh)); p.addQuadCurve(to: CGPoint(x: left, y: top + eh - 12 * u), control: CGPoint(x: left, y: top + eh)); p.closeSubpath() }, with: .linearGradient(Gradient(colors: [hex(0xF591B0), hex(0xE56A93)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: top + eh)))
            c.stroke(Path { p in p.move(to: CGPoint(x: left + 8, y: top + eh - 6)); p.addLine(to: CGPoint(x: cx, y: top + eh * 0.52)); p.addLine(to: CGPoint(x: left + ew - 8, y: top + eh - 6)) }, with: .color(hex(0xC94A78).opacity(0.45)), lineWidth: 1.5 * u)
            if open <= 0.5 { flap() }
            let burst = max(0, t - 0.85), seal = 58 * u * (1 + burst * 0.8)
            if burst < 0.6 { var p = c; p.opacity = drop * (1 - burst / 0.6); p.translateBy(x: cx, y: top + eh * 0.6 - burst * 60); p.rotate(by: .radians(burst)); p.fill(ChatShapes.heart(seal), with: .color(hex(0xB3123F))) }
        case .constellation:
            for i in 0..<5 { glow(w * r(i, 5), h * r(i, 6), w * 0.5, [hex(0x3A4CC8), hex(0x7A3AB8)][i % 2], 0.16) }
            stars(150)
            let count = 16, cy = h * 0.34, size = w * 0.72, beat = 1 + 0.025 * sin(t * 2.6) * ease(3, 0.6)
            for i in 0..<count {
                let a = heart(Double(i) / Double(count), w / 2, cy, size * beat), b = heart(Double(i + 1) / Double(count), w / 2, cy, size * beat), at = 0.5 + Double(i) * 0.13, line = ease(at + 0.12, 0.22)
                if line > 0 { let end = CGPoint(x: a.x + (b.x - a.x) * line, y: a.y + (b.y - a.y) * line); c.stroke(Path { $0.move(to: a); $0.addLine(to: end) }, with: .color(accent.mix(with: .white, by: 0.5).opacity(0.75)), lineWidth: 1.4 * u) }
                let on = out(at, 0.35); if on > 0 { glow(a.x, a.y, (16 + 26 * (1 - min(1, (t - at) / 0.8))) * u, accent, on); dot(a.x, a.y, (2.2 + 0.8 * sin(t * 3 + Double(i))) * u * on, .white) }
            }
            glow(w / 2, cy, w * 0.55, accent, 0.28 * ease(2.8, 0.7) * (0.8 + 0.2 * sin(t * 2.6)))
            for k in 0..<4 { let age = t - 3.2 - Double(k) * 1.5; guard age > 0, age < 0.8 else { continue }; let x = w * (0.9 - 0.2 * r(k, 8)) - age * w * 0.9, y = h * (0.05 + 0.12 * r(k, 9)) + age * h * 0.22; c.stroke(Path { $0.move(to: CGPoint(x: x, y: y)); $0.addLine(to: CGPoint(x: x + 80 * u, y: y - 40 * u)) }, with: .linearGradient(Gradient(colors: [.white.opacity(1 - age / 0.8), .clear]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + 80 * u, y: y - 40 * u)), style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .round)) }
        case .blossom:
            glow(w * 0.8, h * 0.12, w * 0.6, hex(0xFFF1C9), 0.5)
            func branch(_ a: Double) -> CGPoint { CGPoint(x: w * (-0.05 + 1.0 * a), y: h * (0.08 + 0.26 * a - 0.1 * a * a + 0.012 * sin(a * 9)) + sin(t * 0.9 + a * 2) * 4 * a * u) }
            let grown = ease(0, 1.3)
            for k in 0..<40 where Double(k) / 40 < grown { let a = Double(k) / 40, p1 = branch(a), p2 = branch(min(grown, a + 1 / 40)); c.stroke(Path { $0.move(to: p1); $0.addLine(to: p2) }, with: .color(hex(0x6B4136)), style: StrokeStyle(lineWidth: (13 * (1 - a) + 2.4) * u, lineCap: .round)) }
            for k in 0..<7 { let a = 0.2 + Double(k) * 0.12, on = ease(0.35 + a, 0.6); guard on > 0 else { continue }; let p = branch(a), up = k % 2 == 0 ? -1.0 : 1.0; c.stroke(Path { $0.move(to: p); $0.addQuadCurve(to: CGPoint(x: p.x + 34 * u * on, y: p.y + up * 44 * u * on), control: CGPoint(x: p.x + 26 * u * on, y: p.y + up * 10 * u * on)) }, with: .color(hex(0x7A4C3F)), style: StrokeStyle(lineWidth: 3 * u, lineCap: .round)) }
            func flower(_ x: Double, _ y: Double, _ size: Double, _ on: Double, _ turn: Double) { guard on > 0 else { return }; for k in 0..<5 { let a = Double(k) / 5 * 2 * .pi + turn; petal(x + cos(a) * size * 0.55 * on, y + sin(a) * size * 0.55 * on, size * 0.62 * on, a - .pi / 2 + .pi, 1, hex(0xFF9DBF)) }; dot(x, y, size * 0.17 * on, hex(0xF2C14E)); for k in 0..<6 { let a = Double(k) / 6 * 2 * .pi + turn; dot(x + cos(a) * size * 0.3 * on, y + sin(a) * size * 0.3 * on, size * 0.045, hex(0xC9456F)) } }
            for i in 0..<26 { let a = 0.12 + 0.86 * r(i, 0), p = branch(a), up = i % 2 == 0 ? -1.0 : 1.0; flower(p.x + (r(i, 1) - 0.3) * 40 * u, p.y + up * (6 + 40 * r(i, 2)) * u, (13 + 9 * r(i, 3)) * u, out(0.5 + a * 1.3 + r(i, 4) * 0.4, 0.7), r(i, 5) * 6 + sin(t + Double(i)) * 0.06) }
            flower(w * 0.52, h * 0.42, 54 * u, out(1.3, 1.1), t * 0.08)
            for i in 0..<46 { let age = t - 0.9 - r(i, 0) * 3.4; guard age > 0 else { continue }; let fall = (age * h * (0.1 + 0.09 * r(i, 1))).truncatingRemainder(dividingBy: h * 1.1); petal(w * r(i, 2) + sin(age * 1.4 + r(i, 3) * 6) * 34 * u + age * 9 * u, fall - 20, (5 + 6 * r(i, 4)) * u, age * (0.8 + r(i, 5)), cos(age * 2.2 + Double(i)), hex(0xFFA9C6)) }
        case .rocket:
            stars(110); let flight = ease(0.35, 1.9), rx = w / 2 + sin(t * 9) * 2.4 * u * (1 - flight) + sin(flight * 3) * 20 * u, ry = h * 0.88 - flight * h * 0.56, boom = t - 2.25
            c.fill(Path(ellipseIn: CGRect(x: -w * 0.5, y: h * 0.9, width: w * 2, height: h * 0.5)), with: .linearGradient(Gradient(colors: [hex(0x3E63C9), hex(0x14214F)]), startPoint: CGPoint(x: 0, y: h * 0.9), endPoint: CGPoint(x: 0, y: h * 1.05)))
            for i in 0..<70 { let born = 0.2 + Double(i) * 0.03, age = t - born; guard age > 0, age < 1.5, born < 2.25 else { continue }; let q = min(1, max(0, (born - 0.35) / 1.9)), f = q * q * (3 - 2 * q), y = h * 0.88 - f * h * 0.56 + 40 * u + age * 60 * u, x = w / 2 + sin(f * 3) * 20 * u + (r(i, 1) - 0.5) * 60 * u * age; let radius = (6 + 20 * age) * u; dot(x, y, radius, (age < 0.25 ? hex(0xFFD36B) : hex(0xC9C4E8)).opacity(0.42 * (1 - age / 1.5))) }
            if boom < 0 {
                glow(rx, ry + 46 * u, (60 + 12 * sin(t * 30)) * u, hex(0xFF8A2E), 0.9)
                var p = c; p.translateBy(x: rx, y: ry); p.rotate(by: .radians(cos(flight * 3) * 0.12)); p.scaleBy(x: u, y: u)
                p.fill(Path { q in q.move(to: CGPoint(x: -9, y: 30)); q.addQuadCurve(to: CGPoint(x: 0, y: 66 + 10 * sin(t * 40)), control: CGPoint(x: -10, y: 50)); q.addQuadCurve(to: CGPoint(x: 9, y: 30), control: CGPoint(x: 10, y: 50)) }, with: .linearGradient(Gradient(colors: [hex(0xFFF3B0), hex(0xFF6A2A)]), startPoint: CGPoint(x: 0, y: 30), endPoint: CGPoint(x: 0, y: 70)))
                for side in [-1.0, 1.0] { p.fill(Path { q in q.move(to: CGPoint(x: side * 14, y: 6)); q.addQuadCurve(to: CGPoint(x: side * 30, y: 38), control: CGPoint(x: side * 30, y: 14)); q.addLine(to: CGPoint(x: side * 12, y: 28)); q.closeSubpath() }, with: .color(accent)) }
                p.fill(Path { q in q.move(to: CGPoint(x: 0, y: -48)); q.addCurve(to: CGPoint(x: 13, y: 31), control1: CGPoint(x: 23, y: -24), control2: CGPoint(x: 20, y: 12)); q.addLine(to: CGPoint(x: -13, y: 31)); q.addCurve(to: CGPoint(x: 0, y: -48), control1: CGPoint(x: -20, y: 12), control2: CGPoint(x: -23, y: -24)) }, with: .linearGradient(Gradient(colors: [.white, hex(0xD5D8EE)]), startPoint: CGPoint(x: -16, y: 0), endPoint: CGPoint(x: 18, y: 0)))
                p.translateBy(x: 0, y: -10); p.fill(ChatShapes.heart(19), with: .color(accent))
            } else {
                let grow = 1 - exp(-boom * 3.4), cy = h * 0.32
                glow(w / 2, cy, w * (0.3 + boom), .white, max(0, 1 - boom * 2.4)); glow(w / 2, cy, w * 0.6, accent, 0.3)
                for i in 0..<170 {
                    let ring = i % 3 == 0 ? 0.62 : i % 3 == 1 ? 1 : 0.84, p0 = heart(Double(i) / 170 + r(i, 2) * 0.01, 0, 0, w * 0.76 * ring), fade = 0.55 + 0.45 * sin(t * 7 + Double(i) * 1.7), sag = 7 * boom * u * r(i, 3)
                    let x = w / 2 + p0.x * grow, y = cy + p0.y * grow + sag, size = (1.3 + 1.5 * r(i, 4)) * u
                    if i % 4 == 0 { glow(x, y, size * 6, i % 8 == 0 ? hex(0xFFD36B) : accent, 0.55 * fade) }; dot(x, y, size, (i % 3 == 0 ? hex(0xFFE7A8) : accent.mix(with: .white, by: 0.35)).opacity(0.4 + 0.6 * fade))
                }
            }
        case .polaroid: break
        case .candles:
            let cy = h * 0.37, size = w * 0.84, count = 24, all = ease(3.1, 0.8)
            glow(w / 2, cy, w * 0.9, hex(0xFF7A2E), 0.1 + 0.26 * all)
            let order = (0..<count).map { k in (k, heart(Double(k) / Double(count), w / 2, cy, size)) }
            for (k, p) in order.sorted(by: { $0.1.y < $1.1.y }) {
                let turn = Double(min(k, count - k)) / Double(count / 2), at = 0.5 + turn * 2.4, on = out(at, 0.45), flick = sin(t * 11 + Double(k) * 3) * 0.6 + sin(t * 17 + Double(k)) * 0.4, height = (24 + 10 * r(k, 1)) * u, wide = 11 * u
                glow(p.x, p.y + 8 * u, 40 * u, hex(0xFF9A3F), 0.35 * on)
                c.fill(Path(ellipseIn: CGRect(x: p.x - wide * 1.5, y: p.y + height - 4 * u, width: wide * 3, height: 9 * u)), with: .color(.black.opacity(0.35)))
                c.fill(Path(roundedRect: CGRect(x: p.x - wide / 2, y: p.y, width: wide, height: height), cornerRadius: 3 * u), with: .linearGradient(Gradient(colors: [on > 0 ? hex(0xFFE3B8) : hex(0x8E6F66), hex(0x7A3B36)]), startPoint: CGPoint(x: 0, y: p.y), endPoint: CGPoint(x: 0, y: p.y + height)))
                guard on > 0 else { continue }
                let fh = (17 + 2.5 * flick) * u * on, lean = flick * 1.6 * u
                glow(p.x, p.y - fh * 0.5, (30 + 3 * flick) * u, hex(0xFFB44F), 0.8 * on)
                func flame(_ part: Double, _ color: Color) { c.fill(Path { q in q.move(to: CGPoint(x: p.x, y: p.y)); q.addCurve(to: CGPoint(x: p.x + lean, y: p.y - fh * part), control1: CGPoint(x: p.x + 6.4 * u * part, y: p.y - fh * 0.15), control2: CGPoint(x: p.x + 3 * u * part, y: p.y - fh * 0.6 * part)); q.addCurve(to: CGPoint(x: p.x, y: p.y), control1: CGPoint(x: p.x - 3 * u * part, y: p.y - fh * 0.6 * part), control2: CGPoint(x: p.x - 6.4 * u * part, y: p.y - fh * 0.15)) }, with: .color(color)) }
                flame(1, hex(0xFFA531)); flame(0.6, hex(0xFFF4C4))
            }
            for i in 0..<18 { let age = (t * 0.35 + r(i, 0)).truncatingRemainder(dividingBy: 1); dot(w * (0.12 + 0.76 * r(i, 1)) + sin(age * 6 + Double(i)) * 12 * u, h * (0.62 - 0.55 * age), 1.4 * u, hex(0xFFC56B).opacity(all * (1 - age) * 0.8)) }
        case .tide:
            for i in 0..<220 { dot(w * r(i, 0), h * r(i, 1), (0.5 + r(i, 2)) * u, (i % 3 == 0 ? Color.white : hex(0xA87B45)).opacity(0.28)) }
            func shell(_ x: Double, _ y: Double, _ size: Double, _ turn: Double, _ color: Color) { var p = c; p.addFilter(.shadow(color: .black.opacity(0.22), radius: 3 * u, x: 2 * u, y: 3 * u)); p.translateBy(x: x, y: y); p.rotate(by: .radians(turn)); p.fill(Path { q in q.move(to: CGPoint(x: 0, y: size * 0.7)); q.addCurve(to: CGPoint(x: 0, y: -size * 0.7), control1: CGPoint(x: -size * 1.3, y: 0), control2: CGPoint(x: -size * 0.8, y: -size * 0.8)); q.addCurve(to: CGPoint(x: 0, y: size * 0.7), control1: CGPoint(x: size * 0.8, y: -size * 0.8), control2: CGPoint(x: size * 1.3, y: 0)) }, with: .color(color)); for k in -2...2 { p.stroke(Path { $0.move(to: CGPoint(x: 0, y: size * 0.65)); $0.addLine(to: CGPoint(x: Double(k) * size * 0.3, y: -size * 0.5)) }, with: .color(.white.opacity(0.6)), lineWidth: 1.1 * u) } }
            // Two pairs of footprints, side by side.
            for k in 0..<6 { let y = h * (0.93 - Double(k) * 0.034), side = k % 2 == 0 ? -1.0 : 1.0; for (x, wide) in [(0.2, 1.0), (0.32, 0.82)] { c.fill(Path(ellipseIn: CGRect(x: w * x + side * 8 * u - 5 * u * wide, y: y, width: 10 * u * wide, height: 21 * u * wide)), with: .color(hex(0xA87B45).opacity(0.38))) } }
            shell(w * 0.82, h * 0.86, 17 * u, 0.4, hex(0xF4A6A0)); shell(w * 0.7, h * 0.91, 11 * u, -0.6, hex(0xF7D9C4))
            let rush = t < 1.7 ? out(0, 1.7) : 1 - ease(1.7, 1.5), rest = 0.2 + 0.03 * sin(t * 1.1), edge = h * (rest + (0.82 - rest) * rush)
            func wave(_ y: Double, _ k: Double) -> Path { Path { p in p.move(to: CGPoint(x: 0, y: -10)); p.addLine(to: CGPoint(x: 0, y: y)); for n in 0...40 { let a = Double(n) / 40; p.addLine(to: CGPoint(x: w * a, y: y + (sin(a * 7 + t * 1.3 + k) * 13 + sin(a * 17 - t * 1.9 + k * 2) * 5) * u)) }; p.addLine(to: CGPoint(x: w, y: -10)); p.closeSubpath() } }
            if t > 1.7 { c.fill(wave(h * (0.2 + 0.62 * (1 - ease(2.4, 3.4))), 0.4), with: .color(hex(0xB98F56).opacity(0.3))) }  // the sand is still wet
            c.fill(wave(edge + 12 * u, 0.8), with: .color(.white.opacity(0.55))); c.fill(wave(edge, 0), with: .linearGradient(Gradient(colors: [hex(0x1E8FB0), hex(0x4CC3CF), hex(0xBFF0EA)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: edge)))
            for i in 0..<60 { let a = r(i, 0); dot(w * a, edge + (sin(a * 7 + t * 1.3) * 13 + sin(a * 17 - t * 1.9) * 5) * u + (r(i, 1) - 0.5) * 16 * u, (1.4 + 3 * r(i, 2)) * u, .white.opacity(0.85)) }
            for i in 0..<16 { let y = edge * (0.12 + 0.75 * r(i, 3)), x = w * r(i, 4) + sin(t * 0.8 + Double(i)) * 20; c.stroke(Path { $0.move(to: CGPoint(x: x, y: y)); $0.addQuadCurve(to: CGPoint(x: x + 44 * u, y: y), control: CGPoint(x: x + 22 * u, y: y - 7 * u)) }, with: .color(.white.opacity(0.3)), lineWidth: 1.6 * u) }
        case .carousel:
            stars(40, below: 0.3); let cx = w / 2, top = h * 0.16, floor = h * 0.54, radius = w * 0.4 * out(0, 0.9), spin = t * 0.75
            glow(cx, h * 0.38, w * 0.8, hex(0xFFC27A), 0.34)
            c.fill(Path(ellipseIn: CGRect(x: cx - radius * 1.1, y: floor - 12 * u, width: radius * 2.2, height: 62 * u)), with: .linearGradient(Gradient(colors: [hex(0xF7D7A0), hex(0xA84A6A)]), startPoint: CGPoint(x: 0, y: floor), endPoint: CGPoint(x: 0, y: floor + 60 * u)))
            let riders = (0..<10).map { k -> (Int, Double, Double) in let a = Double(k) / 10 * 2 * .pi + spin; return (k, cos(a), sin(a)) }.sorted { $0.2 < $1.2 }
            func ride(_ k: Int, _ x: Double, _ z: Double) {
                let near = 0.72 + 0.28 * (z + 1) / 2, px = cx + x * radius * 0.92, base = floor + 16 * u + z * 17 * u, bob = sin(t * 2.4 + Double(k) * 1.9) * 13 * u, y = h * 0.4 + z * 13 * u + bob
                c.stroke(Path { $0.move(to: CGPoint(x: px, y: top + 74 * u + z * 9 * u)); $0.addLine(to: CGPoint(x: px, y: base)) }, with: .color(hex(0xFFE3A6).opacity(0.5 + 0.5 * near)), lineWidth: 2.8 * u * near)
                var p = c; p.opacity = 0.45 + 0.55 * near; p.addFilter(.shadow(color: .black.opacity(0.25), radius: 5 * u, y: 3 * u)); p.translateBy(x: px, y: y); p.scaleBy(x: near * (0.55 + 0.45 * abs(z)), y: near)
                p.fill(ChatShapes.heart(52 * u), with: .linearGradient(Gradient(colors: [[accent, hex(0xFFB84D), hex(0x8E7BFF), hex(0x4FC3D9), hex(0xFF7A6B)][k % 5].mix(with: .white, by: 0.25), [accent, hex(0xFFB84D), hex(0x8E7BFF), hex(0x4FC3D9), hex(0xFF7A6B)][k % 5]]), startPoint: CGPoint(x: 0, y: -26 * u), endPoint: CGPoint(x: 0, y: 26 * u)))
            }
            for (k, x, z) in riders where z < 0 { ride(k, x, z) }
            c.fill(Path(roundedRect: CGRect(x: cx - 24 * u, y: top + 60 * u, width: 48 * u, height: floor - top - 44 * u), cornerRadius: 10 * u), with: .linearGradient(Gradient(colors: [hex(0xF9E3BE), hex(0xD98A7A), hex(0xF9E3BE)]), startPoint: CGPoint(x: cx - 24 * u, y: 0), endPoint: CGPoint(x: cx + 24 * u, y: 0)))
            for (k, x, z) in riders where z >= 0 { ride(k, x, z) }
            let rim = top + 66 * u
            for k in 0..<12 { let a = Double(k) / 12 * 2 - 1, b = Double(k + 1) / 12 * 2 - 1, drift = (spin * 0.6).truncatingRemainder(dividingBy: 1 / 3.0), x1 = sin(min(1, max(-1, a + drift)) * .pi / 2), x2 = sin(min(1, max(-1, b + drift)) * .pi / 2); c.fill(Path { $0.move(to: CGPoint(x: cx, y: top)); $0.addLine(to: CGPoint(x: cx + x1 * radius * 1.15, y: rim + 14 * u * sqrt(max(0, 1 - x1 * x1)))); $0.addLine(to: CGPoint(x: cx + x2 * radius * 1.15, y: rim + 14 * u * sqrt(max(0, 1 - x2 * x2)))); $0.closeSubpath() }, with: .color(k % 2 == 0 ? hex(0xFFF3DC) : accent)) }
            for k in 0..<22 { let a = Double(k) / 21 * .pi, x = cx - cos(a) * radius * 1.15, y = rim + 14 * u * sin(a) + 3 * u, on = 0.45 + 0.55 * abs(sin(t * 4 + Double(k) * 1.57)); glow(x, y, 15 * u, hex(0xFFD98A), on); dot(x, y, 3 * u, hex(0xFFF6D6).opacity(0.5 + 0.5 * on)) }
            glow(cx, top - 5 * u, 26 * u, hex(0xFFE08A), 0.8); dot(cx, top - 4 * u, 6 * u, hex(0xFFE9AE))
        case .galaxy:
            stars(90); let cy = h * 0.37, join = ease(0.1, 2.4), tilt = 0.52
            glow(w / 2, cy, w * (0.3 + 0.35 * join), accent, 0.4 * join); glow(w / 2, cy, w * 0.2 * join, .white, 0.9 * join)
            for i in 0..<430 {
                let arm = Double(i % 3) / 3 * 2 * .pi, q = pow(r(i, 0), 0.7), angle = arm + q * 5.2 + (r(i, 1) - 0.5) * 0.75 - t * (0.65 - 0.35 * q), radius = q * w * 0.56, gx = w / 2 + cos(angle) * radius, gy = cy + sin(angle) * radius * tilt + (r(i, 2) - 0.5) * 16 * u * (1 - q)
                let from = CGPoint(x: w * (r(i, 3) * 1.6 - 0.3), y: h * (r(i, 4) * 1.4 - 0.2)), late = min(1, max(0, join * 1.5 - r(i, 5) * 0.5)), x = from.x + (gx - from.x) * late, y = from.y + (gy - from.y) * late, size = (0.7 + 1.7 * r(i, 6)) * u, color = i % 5 == 0 ? .white : i % 3 == 0 ? hex(0x8FB4FF) : i % 3 == 1 ? accent.mix(with: .white, by: 0.3) : hex(0xFFD9A0)
                if i % 14 == 0 { glow(x, y, size * 7, color, 0.6) }; dot(x, y, size, color.opacity(0.55 + 0.45 * sin(t * 2 + Double(i))))
            }
            let two = ease(2.0, 0.9); for side in [0.0, 1.0] { let a = -t * 1.2 + side * .pi, x = w / 2 + cos(a) * w * 0.3 * (2 - two), y = cy + sin(a) * w * 0.3 * tilt * (2 - two); glow(x, y, 34 * u, side == 0 ? hex(0xFFC46B) : accent, two); dot(x, y, 5 * u * two, .white) }
        case .firefly:
            stars(50, below: 0.4); glow(w * 0.78, h * 0.11, w * 0.34, hex(0xFFF4CF), 0.4); dot(w * 0.78, h * 0.11, 24 * u, hex(0xFFF7DD))
            for layer in 0..<3 { let base = h * (0.82 + 0.06 * Double(layer)), color = [hex(0x1C4B4A), hex(0x123637), hex(0x0A2226)][layer]
                c.fill(Path { p in p.move(to: CGPoint(x: 0, y: h)); for k in 0...20 { p.addLine(to: CGPoint(x: w * Double(k) / 20, y: base + sin(Double(k) * 0.6 + Double(layer) * 2) * 13 * u)) }; p.addLine(to: CGPoint(x: w, y: h)) }, with: .color(color))
                for i in 0..<46 { let x = w * (Double(i) + r(i, layer + 7)) / 46, tall = (34 + 62 * r(i, layer)) * u, sway = sin(t * 1.2 + x / 60 + Double(layer)) * 9 * u, y = base + 16 * u; c.fill(Path { $0.move(to: CGPoint(x: x - 2.2 * u, y: y)); $0.addQuadCurve(to: CGPoint(x: x + sway, y: y - tall), control: CGPoint(x: x, y: y - tall * 0.5)); $0.addQuadCurve(to: CGPoint(x: x + 2.2 * u, y: y), control: CGPoint(x: x + 3 * u, y: y - tall * 0.5)) }, with: .color(color)) } }
            let gather = ease(1.9, 1.6), cy = h * 0.35; glow(w / 2, cy, w * 0.5, hex(0xE9FF7A), 0.18 * gather * (0.75 + 0.25 * sin(t * 2.4)))
            for i in 0..<58 {
                let free = CGPoint(x: w * (0.5 + 0.5 * sin(t * (0.3 + 0.3 * r(i, 0)) + r(i, 1) * 6)), y: h * (0.5 + 0.34 * cos(t * (0.35 + 0.25 * r(i, 2)) + r(i, 3) * 6))), roam = i > 45 ? 0 : gather, goal = heart(Double(i) / 46, w / 2, cy, w * 0.7 * (1 + 0.02 * sin(t * 2.4)))
                let x = free.x + (goal.x - free.x) * roam + sin(t * 5 + Double(i)) * 2 * u, y = free.y + (goal.y - free.y) * roam + cos(t * 4 + Double(i)) * 2 * u, pulse = 0.45 + 0.55 * abs(sin(t * (1 + r(i, 4)) + r(i, 5) * 6)), on = min(1, max(0, t - r(i, 6))) * max(pulse, roam * 0.75)
                glow(x, y, 19 * u, hex(0xD9FF5E), on); dot(x, y, 2.2 * u, hex(0xFCFFD8).opacity(on))
            }
        case .ribbon:
            glow(w / 2, h * 0.36, w * 0.9, accent, 0.28)
            let progress = ease(0.1, 2.5), steps = 440, cy = h * 0.36
            // In from the left, once around a heart, and out to the right.
            func way(_ a: Double) -> CGPoint {
                let low = heart(0.5, w / 2, cy, w * 0.68), drift = sin(t * 1.3 + a * 9) * 3 * u
                if a < 0.2 { let q = a / 0.2; return CGPoint(x: -30 * u + (low.x + 30 * u) * q, y: h * 0.62 + (low.y - h * 0.62) * q * q + sin(q * .pi) * 30 * u + drift) }
                if a > 0.8 { let q = (a - 0.8) / 0.2; return CGPoint(x: low.x + (w + 30 * u - low.x) * q, y: low.y + (h * 0.6 - low.y) * (1 - (1 - q) * (1 - q)) + sin(q * .pi) * 26 * u + drift) }
                let p = heart(0.5 + (a - 0.2) / 0.6, w / 2, cy, w * 0.68); return CGPoint(x: p.x, y: p.y + drift)
            }
            for k in 0..<steps where Double(k) / Double(steps) < progress {
                let a = Double(k) / Double(steps), p1 = way(a), p2 = way(a + 1 / Double(steps)), twist = sin(a * 24 + t * 0.9), wide = (7 + 9 * abs(twist)) * u, bright = 0.5 + 0.5 * twist, long = max(0.01, hypot(p2.x - p1.x, p2.y - p1.y)), dx = (p2.x - p1.x) / long, dy = (p2.y - p1.y) / long
                // Across the way, a little longer than needed, so no line shows between two pieces.
                let nx = -dy * wide * 0.85, ny = dx * wide * 0.85, ax = p1.x - dx * 1.5, ay = p1.y - dy * 1.5, bx = p2.x + dx * 1.5, by = p2.y + dy * 1.5
                c.fill(Path { $0.move(to: CGPoint(x: ax + nx, y: ay + ny)); $0.addLine(to: CGPoint(x: bx + nx, y: by + ny)); $0.addLine(to: CGPoint(x: bx - nx, y: by - ny)); $0.addLine(to: CGPoint(x: ax - nx, y: ay - ny)); $0.closeSubpath() }, with: .color((bright > 0.5 ? accent.mix(with: .white, by: (bright - 0.5) * 0.95) : accent.mix(with: .black, by: (0.5 - bright) * 0.8))))
            }
            let head = way(progress); if progress < 1 { glow(head.x, head.y, 40 * u, .white, 0.8) }
            for i in 0..<34 { let at = r(i, 0), p = way(at), age = t - at * 2.5 - 0.2; guard age > 0 else { continue }; let blink = abs(sin(age * 1.6 + r(i, 1) * 6)), x = p.x + (r(i, 2) - 0.5) * 80 * u, y = p.y + (r(i, 3) - 0.5) * 80 * u; glow(x, y, 11 * u, hex(0xFFE3A6), blink * 0.8); dot(x, y, 1.3 * u, .white.opacity(blink)) }
        }
    }
}

/// Shapes the effects and the scenes share, also on the watch.
enum ChatShapes {
    static func heart(_ size: Double) -> Path {
        Path { p in
            for k in 0...72 { let a = Double(k) / 72 * 2 * .pi, point = CGPoint(x: 16 * pow(sin(a), 3) / 33 * size, y: -(13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a) + 2.5) / 33 * size); if k == 0 { p.move(to: point) } else { p.addLine(to: point) } }
            p.closeSubpath()
        }
    }
}
