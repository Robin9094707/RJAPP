// Draws every alternate app icon by hand, in a normal, a dark and a tinted version, plus small pictures for the page "App-Symbol".
// swiftc -O Scripts/draw_app_icons.swift -o /tmp/draw-icons && /tmp/draw-icons .
import AppKit
import CoreGraphics
import CoreImage

enum Look: String, CaseIterable { case light = "", dark = "-dark", tinted = "-tinted" }
let S: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])! }
func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

func heart(_ c: CGPoint, _ w: CGFloat) -> CGPath {
    let p = CGMutablePath(), u = w / 100
    func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { at(c.x + x * u, c.y + y * u) }
    p.move(to: q(0, -26))
    p.addCurve(to: q(-27, -43), control1: q(-4, -37), control2: q(-15, -43))
    p.addCurve(to: q(-50, -17), control1: q(-41, -43), control2: q(-50, -31))
    p.addCurve(to: q(-4, 42), control1: q(-50, 8), control2: q(-27, 25))
    p.addQuadCurve(to: q(4, 42), control: q(0, 45))
    p.addCurve(to: q(50, -17), control1: q(27, 25), control2: q(50, 8))
    p.addCurve(to: q(27, -43), control1: q(50, -31), control2: q(41, -43))
    p.addCurve(to: q(0, -26), control1: q(15, -43), control2: q(4, -37))
    p.closeSubpath(); return p
}
/// An own speech bubble: an ellipse whose tail sweeps out of the lower corner.
func bubble(_ r: CGRect, left: Bool = true) -> CGPath {
    let body = CGPath(ellipseIn: r, transform: nil), tail = CGMutablePath()
    let d: CGFloat = left ? 1 : -1, x = left ? r.minX : r.maxX, w = r.width, h = r.height
    tail.move(to: at(x + d * w * 0.13, r.maxY - h * 0.27))
    tail.addCurve(to: at(x + d * w * 0.055, r.maxY + h * 0.075), control1: at(x + d * w * 0.17, r.maxY - h * 0.1), control2: at(x + d * w * 0.13, r.maxY + h * 0.02))
    tail.addCurve(to: at(x + d * w * 0.40, r.maxY - h * 0.03), control1: at(x + d * w * 0.19, r.maxY + h * 0.10), control2: at(x + d * w * 0.31, r.maxY + h * 0.05))
    tail.addLine(to: at(x + d * w * 0.45, r.midY)); tail.closeSubpath()
    return body.union(tail)
}
func round(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
func turned(_ path: CGPath, _ angle: CGFloat, around c: CGPoint) -> CGPath { var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: angle * .pi / 180).translatedBy(x: -c.x, y: -c.y); return path.copy(using: &t)! }
func star(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    let p = CGMutablePath(); p.move(to: at(c.x, c.y - r))
    for i in 1...4 { let a = CGFloat(i) * .pi / 2 - .pi / 2; p.addQuadCurve(to: at(c.x + cos(a) * r, c.y + sin(a) * r), control: c) }
    p.closeSubpath(); return p
}

final class Pen {
    let g: CGContext, look: Look
    init(_ look: Look) {
        self.look = look
        g = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x: 0, y: S); g.scaleBy(x: 1, y: -1); g.setAllowsAntialiasing(true); g.interpolationQuality = .high
    }
    func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops ?? colors.indices.map { CGFloat($0) / CGFloat(max(1, colors.count - 1)) })! }
    func inside(_ path: CGPath, _ draw: () -> Void) { g.saveGState(); g.addPath(path); g.clip(); draw(); g.restoreGState() }
    func linear(_ colors: [CGColor], _ a: CGPoint, _ b: CGPoint, _ stops: [CGFloat]? = nil) { g.drawLinearGradient(gradient(colors, stops), start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
    func glow(_ c: CGPoint, _ r: CGFloat, _ color: CGColor) { g.drawRadialGradient(gradient([color, color.copy(alpha: color.alpha * 0.45)!, color.copy(alpha: 0)!], [0, 0.45, 1]), startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: []) }
    func ground(_ light: [Int], _ dark: [Int], slant: Bool = true) {
        let colors = look == .light ? light : dark
        linear(colors.map { rgb($0) }, at(slant ? 120 : S / 2, 0), at(slant ? 904 : S / 2, S))
    }
    func fill(_ path: CGPath, _ color: CGColor) { g.addPath(path); g.setFillColor(color); g.fillPath() }
    func line(_ path: CGPath, _ width: CGFloat, _ color: CGColor) { g.addPath(path); g.setStrokeColor(color); g.setLineWidth(width); g.setLineCap(.round); g.setLineJoin(.round); g.strokePath() }
    func shadow(_ path: CGPath, _ color: CGColor, _ blur: CGFloat, _ down: CGFloat) { g.saveGState(); g.setShadow(offset: CGSize(width: 0, height: -down), blur: blur, color: color); fill(path, color.copy(alpha: 1)!); g.restoreGState() }
    /// A solid, glossy thing: colour from top to bottom, light inside the upper rim, a soft shine and a fine edge.
    func gloss(_ path: CGPath, _ colors: [Int], shade: CGColor = rgb(0, 0.28), shine: CGFloat = 0.5, drop: CGFloat = 34) {
        let b = path.boundingBox
        if drop > 0 { shadow(path, shade, drop * 1.7, drop * 0.6) }
        inside(path) {
            linear(colors.map { rgb($0) }, at(b.midX, b.minY), at(b.midX, b.maxY))
            glow(at(b.midX, b.maxY + b.height * 0.05), b.width * 0.62, rgb(0xFFFFFF, 0.22 * shine * 2))
            // light that falls in from above, cut by a wide curve
            let cut = CGPath(ellipseIn: CGRect(x: b.minX - b.width * 0.18, y: b.minY - b.height * 0.52, width: b.width * 1.36, height: b.height * 0.98), transform: nil)
            inside(cut) { linear([rgb(0xFFFFFF, 0.78 * shine), rgb(0xFFFFFF, 0.1 * shine)], at(b.midX, b.minY), at(b.midX, b.minY + b.height * 0.46)) }
            rim(path, b, 0.9 * shine + 0.2)
        }
    }
    func rim(_ path: CGPath, _ b: CGRect, _ strength: CGFloat, width: CGFloat = 16) {
        g.saveGState(); g.addPath(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)); g.clip()
        linear([rgb(0xFFFFFF, min(1, strength)), rgb(0xFFFFFF, 0.12), rgb(0xFFFFFF, min(1, strength * 0.6))], at(b.minX, b.minY), at(b.maxX, b.maxY)); g.restoreGState()
    }
    /// Clear glass: what lies beneath shines through brighter, the edge catches the light.
    func glass(_ path: CGPath, tint: CGColor = rgb(0xFFFFFF, 0.2), edge: CGFloat = 26, drop: CGColor = rgb(0x30104A, 0.3)) {
        let b = path.boundingBox
        g.saveGState(); g.addRect(CGRect(x: 0, y: 0, width: S, height: S)); g.addPath(path); g.clip(using: .evenOdd)
        g.setShadow(offset: CGSize(width: 0, height: -22), blur: 60, color: drop); fill(path, rgb(0xFFFFFF)); g.restoreGState()
        inside(path) {
            g.setFillColor(tint); g.fill(b)
            linear([rgb(0xFFFFFF, 0.5), rgb(0xFFFFFF, 0.04), rgb(0xFFFFFF, 0.02), rgb(0xFFFFFF, 0.3)], at(b.minX, b.minY), at(b.maxX, b.maxY), [0, 0.42, 0.62, 1])
            rim(path, b, 1, width: edge)
            g.saveGState(); g.setBlendMode(.plusLighter); rim(turned(path, 0, around: at(b.midX, b.midY)), b, 0.45, width: edge * 2.3); g.restoreGState()
        }
    }
    func spark(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ alpha: CGFloat = 1) { glow(at(x, y), r * 1.5, rgb(0xFFFFFF, 0.35 * alpha)); fill(star(at(x, y), r), rgb(0xFFFFFF, alpha)) }
    func image() -> CGImage {
        let raw = g.makeImage()!
        guard look == .tinted else { return raw }
        // iOS colours the tinted version itself, so it only needs light and shade on black.
        let grey = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        let soft = CIImage(cgImage: raw).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.16, kCIInputBrightnessKey: 0.0]).applyingFilter("CIGammaAdjust", parameters: ["inputPower": 0.72])
        grey.draw(CIContext().createCGImage(soft, from: CGRect(x: 0, y: 0, width: S, height: S))!, in: CGRect(x: 0, y: 0, width: S, height: S)); return grey.makeImage()!
    }
}

let M = at(512, 512)
var icons: [(String, (Pen) -> Void)] = []
func icon(_ name: String, _ draw: @escaping (Pen) -> Void) { icons.append((name, draw)) }
let night = [0x1B1A22, 0x0B0A0F]

// Liebe
icon("Heart") { p in
    p.ground([0xFF8A73, 0xF9336B, 0xC4126A], [0x3A0E22, 0x14060E]); p.glow(at(250, 150), 620, rgb(0xFFE0C8, p.look == .light ? 0.55 : 0.1))
    p.gloss(heart(at(512, 530), 640), p.look == .light ? [0xFFFFFF, 0xFFD9E3] : [0xFF7E9C, 0xE0174F], shade: rgb(0x7A0636, 0.5), shine: p.look == .light ? 0.35 : 0.5)
}
icon("Pair") { p in
    p.ground([0xFFE9E3, 0xFFC4D3, 0xF6A5C8], night); p.glow(at(800, 180), 560, rgb(0xFFFFFF, p.look == .light ? 0.7 : 0.06))
    p.gloss(turned(heart(at(630, 440), 500), 12, around: at(630, 440)), [0xB58CFF, 0x6B3FD8], shade: rgb(0x3A1480, 0.4))
    p.gloss(turned(heart(at(400, 600), 520), -10, around: at(400, 600)), [0xFF7F9F, 0xE8194F], shade: rgb(0x7A0636, 0.45))
}
icon("Letter") { p in
    p.ground([0xFF9FB4, 0xE9467D], [0x35101F, 0x12060B]); p.glow(at(512, 80), 700, rgb(0xFFF1E6, p.look == .light ? 0.5 : 0.08))
    let r = CGRect(x: 172, y: 282, width: 680, height: 480), paper = round(r, 74); p.shadow(paper, rgb(0x6A0F35, 0.45), 60, 24)
    p.inside(paper) {
        p.linear([rgb(0xFFFFFF), rgb(0xFFE6E4)], at(512, 282), at(512, 762))
        let low = CGMutablePath(); low.move(to: at(150, 790)); low.addLine(to: at(430, 520)); low.addQuadCurve(to: at(594, 520), control: at(512, 450)); low.addLine(to: at(874, 790)); low.closeSubpath()
        p.g.saveGState(); p.g.setShadow(offset: CGSize(width: 0, height: 8), blur: 26, color: rgb(0xB0456A, 0.35)); p.fill(low, rgb(0xFFF3F0)); p.g.restoreGState()
        let flap = CGMutablePath(); flap.move(to: at(150, 262)); flap.addLine(to: at(874, 262)); flap.addLine(to: at(874, 320)); flap.addLine(to: at(570, 566)); flap.addQuadCurve(to: at(454, 566), control: at(512, 612)); flap.addLine(to: at(150, 320)); flap.closeSubpath()
        p.g.saveGState(); p.g.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: rgb(0xA03058, 0.45)); p.fill(flap, rgb(0xFFFBFA)); p.g.restoreGState()
    }
    p.gloss(heart(at(512, 560), 236), [0xFF6C8E, 0xD80F49], shade: rgb(0x7A0636, 0.5), drop: 20)
}
// Nachrichten
icon("Premium") { p in
    p.ground(p.look == .light ? [0x7DF08B, 0x2BD14F, 0x06A637] : [], [0x12301B, 0x061109], slant: false)
    p.glow(at(512, 20), 760, rgb(0xFFFFFF, p.look == .light ? 0.5 : 0.07)); p.glow(at(512, 1040), 560, rgb(p.look == .light ? 0xC8FFC2 : 0x2BD14F, p.look == .light ? 0.42 : 0.22))
    let b = bubble(CGRect(x: 150, y: 188, width: 724, height: 590))
    var t = CGAffineTransform(translationX: 512, y: 500).scaledBy(x: 1.09, y: 1.1).translatedBy(x: -512, y: -500); if p.look != .tinted { p.glass(b.copy(using: &t)!, tint: rgb(0xFFFFFF, p.look == .light ? 0.2 : 0.05), edge: 9, drop: rgb(0x00400F, 0.35)) }
    if p.look == .light { p.gloss(b, [0xFFFFFF, 0xF4FFF4, 0xCFF6D4], shade: rgb(0x00561B, 0.5), shine: 0.55, drop: 40) }
    else { p.gloss(b, [0x8DFA9A, 0x2DD653, 0x079A35], shade: rgb(0, 0.6), shine: 0.55, drop: 40) }
    let h = heart(at(512, 494), 262)
    if p.look == .light { p.gloss(h, [0x6BE97C, 0x12B541], shade: rgb(0x00561B, 0.35), shine: 0.5, drop: 14) } else { p.gloss(h, [0xFFFFFF, 0xDDF9E1], shade: rgb(0x00400F, 0.5), shine: 0.4, drop: 16) }
    p.spark(778, 232, 46, 0.95); p.spark(842, 322, 22, 0.8)
}
icon("Talk") { p in
    p.ground([0xF4F1FF, 0xDDE6FF], night)
    p.gloss(bubble(CGRect(x: 346, y: 150, width: 552, height: 440), left: false), [0x6FC2FF, 0x1673F5], shade: rgb(0x0B2E78, 0.4))
    p.gloss(bubble(CGRect(x: 124, y: 400, width: 560, height: 440)), [0xFF8FB0, 0xEA2460], shade: rgb(0x7A0636, 0.45))
    p.gloss(heart(at(404, 632), 200), [0xFFFFFF, 0xFFE3EA], shade: rgb(0x7A0636, 0.3), shine: 0.2, drop: 10)
}
// Glas
func mist(_ p: Pen, _ base: [Int], _ spots: [(CGFloat, CGFloat, CGFloat, Int)]) {
    p.ground(base, [0x17131F, 0x08070C]); if p.look != .tinted { for s in spots { p.glow(at(s.0, s.1), s.2, rgb(s.3, p.look == .light ? 0.9 : 0.5)) } }
}
icon("GlassHeart") { p in
    mist(p, [0xFFD4C2, 0xE7B5F5], [(180, 240, 480, 0xFF9A76), (860, 300, 460, 0xFF5E9E), (720, 900, 560, 0x8B6BFF), (160, 880, 460, 0xFFC36B)]); p.glass(heart(at(512, 530), 680))
    p.spark(716, 330, 40, 0.9)
}
icon("GlassRings") { p in
    mist(p, [0xC9F3FF, 0xA9C8FF], [(150, 180, 480, 0x62E0E8), (880, 260, 500, 0x4F8DFF), (520, 980, 560, 0x7C6BFF)])
    func ring(_ x: CGFloat) -> CGPath { let m = CGMutablePath(); m.addEllipse(in: CGRect(x: x - 232, y: 280, width: 464, height: 464)); m.addEllipse(in: CGRect(x: x - 138, y: 374, width: 276, height: 276)); return m.normalized(using: .evenOdd) }
    p.glass(ring(374), tint: rgb(0xFFFFFF, 0.24), edge: 16); p.glass(ring(650), tint: rgb(0xFFFFFF, 0.24), edge: 16)
    p.glow(at(512, 512), 90, rgb(0xFFFFFF, 0.5))
}
icon("SoapBubble") { p in
    mist(p, [0xBFE6FF, 0xF3D9FF], [(200, 820, 520, 0xB8A2FF), (880, 200, 480, 0xFFB9DA), (220, 160, 420, 0x8BE3FF)])
    let b = CGPath(ellipseIn: CGRect(x: 182, y: 182, width: 660, height: 660), transform: nil); p.glass(b, tint: rgb(0xFFFFFF, 0.1), edge: 18)
    p.inside(b) { for (x, y, r, c) in [(300.0, 800.0, 300.0, 0xFF6FB5), (760.0, 760.0, 320.0, 0x59D0FF), (800.0, 320.0, 240.0, 0xFFE27A), (240.0, 420.0, 220.0, 0xA98BFF)] { p.glow(at(x, y), r, rgb(c, 0.42)) }; p.fill(turned(CGPath(ellipseIn: CGRect(x: 272, y: 262, width: 210, height: 104), transform: nil), -36, around: at(377, 314)), rgb(0xFFFFFF, 0.75)) }
    p.gloss(heart(at(524, 556), 290), [0xFF86A8, 0xEE2D69], shade: rgb(0x7A0636, 0.35), drop: 22)
}
// Dunkel
icon("Neon") { p in
    p.ground([0x1A1026, 0x07050B], [0x120B1B, 0x030205]); p.glow(M, 620, rgb(0xFF2D86, 0.28)); let h = heart(at(512, 530), 600)
    for (w, a) in [(92.0, 0.10), (62.0, 0.18), (42.0, 0.4)] { p.line(h, w, rgb(0xFF2D86, a)) }; p.line(h, 26, rgb(0xFF7DB6)); p.line(h, 11, rgb(0xFFF2F8))
}
icon("RoseGold") { p in
    p.ground([0x3B1A2B, 0x180A12], [0x241019, 0x0B0508]); p.glow(at(300, 160), 600, rgb(0xE79A86, 0.22))
    p.gloss(heart(at(512, 530), 620), [0xFFE3D2, 0xE9A48E, 0xA85A50], shade: rgb(0, 0.6), shine: 0.55)
    p.line(heart(at(512, 528), 470), 9, rgb(0xFFF3EA, 0.75)); p.spark(742, 300, 58)
}
icon("Constellation") { p in
    p.ground([0x253172, 0x0B1034], [0x10163A, 0x04050F], slant: false); p.glow(at(760, 860), 600, rgb(0x7A4BD0, 0.45)); p.glow(at(200, 260), 420, rgb(0x3E7BE0, 0.35))
    for i in 0..<70 { let x = CGFloat((i * i * 97 + i * 397 + 61) % 1009), y = CGFloat((i * i * 53 + i * 151 + 127) % 1013); p.fill(CGPath(ellipseIn: CGRect(x: x, y: y, width: 3 + CGFloat(i % 4) * 2, height: 3 + CGFloat(i % 4) * 2), transform: nil), rgb(0xFFFFFF, 0.2 + CGFloat(i % 5) * 0.1)) }
    let dots = [at(512, 392), at(380, 280), at(236, 340), at(226, 500), at(354, 656), at(512, 790), at(676, 650), at(800, 494), at(784, 334), at(646, 280)]
    let way = CGMutablePath(); way.addLines(between: dots); way.closeSubpath(); p.line(way, 10, rgb(0xBFD0FF, 0.65))
    for (i, d) in dots.enumerated() { p.glow(d, 78, rgb(0xCFE0FF, 0.7)); p.fill(star(d, i % 3 == 0 ? 62 : 44), rgb(0xFFFFFF)) }
}
// Jahreszeiten
icon("Spring") { p in
    p.ground([0xDDF6D8, 0xA8E0C0], [0x14281E, 0x07100C]); p.glow(at(220, 160), 560, rgb(0xFFFFFF, p.look == .light ? 0.7 : 0.05))
    for i in 0..<5 { let c = at(512, 318), petal = heart(c, 318); var t = CGAffineTransform(translationX: 0, y: 0); let wide = petal.copy(using: &t)!; p.gloss(turned(wide, CGFloat(i) * 72, around: at(512, 524)), [0xFFD9E6, 0xFF8FB6], shade: rgb(0x9A2C5C, 0.3), shine: 0.3, drop: 18) }
    p.gloss(CGPath(ellipseIn: CGRect(x: 432, y: 444, width: 160, height: 160), transform: nil), [0xFFE27A, 0xF7A11C], shade: rgb(0x8A3A10, 0.4), drop: 12)
}
icon("Summer") { p in
    p.ground([0xFFC04F, 0xFF7A59, 0xF0447E], [0x33162B, 0x120812], slant: false)
    p.glow(at(512, 470), 560, rgb(0xFFF2B0, p.look == .light ? 0.75 : 0.25)); p.gloss(CGPath(ellipseIn: CGRect(x: 282, y: 226, width: 460, height: 460), transform: nil), [0xFFF6C4, 0xFFC531], shade: rgb(0xC23A10, 0.35), shine: 0.4)
    for (i, c) in [[0x46C8E8, 0x1E8FD0], [0x2AA2DC, 0x1260B4], [0x176FC0, 0x0B3B86]].enumerated() {
        let y = 590 + CGFloat(i) * 128, w = CGMutablePath(); w.move(to: at(-60, 1100)); w.addLine(to: at(-60, y)); let s = CGFloat(i % 2 == 0 ? 1 : -1)
        for k in 0..<4 { let x = -60 + CGFloat(k) * 290; w.addCurve(to: at(x + 290, y), control1: at(x + 96, y - 62 * s), control2: at(x + 194, y + 62 * s)) }; w.addLine(to: at(1100, 1100)); w.closeSubpath()
        p.g.saveGState(); p.g.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: rgb(0x0A2A60, 0.3)); p.fill(w, rgb(c[0])); p.g.restoreGState(); p.inside(w) { p.linear([rgb(c[0]), rgb(c[1])], at(512, y - 50), at(512, y + 190)) }; p.line(w, 6, rgb(0xFFFFFF, 0.35))
    }
}
icon("Autumn") { p in
    p.ground([0xFFE3B0, 0xF5A65B], [0x33190B, 0x110804]); p.glow(at(820, 180), 560, rgb(0xFFF6DC, p.look == .light ? 0.7 : 0.05))
    let leaf = CGMutablePath(); leaf.move(to: at(512, 150)); leaf.addCurve(to: at(512, 800), control1: at(890, 300), control2: at(810, 700)); leaf.addCurve(to: at(512, 150), control1: at(214, 700), control2: at(134, 300)); leaf.closeSubpath()
    let whole = turned(leaf, 28, around: M); p.line(turned({ let s = CGMutablePath(); s.move(to: at(512, 780)); s.addQuadCurve(to: at(490, 930), control: at(512, 860)); return s }(), 28, around: M), 34, rgb(0x8C2E12))
    p.gloss(whole, [0xFF9A3D, 0xE2491F, 0xB3251B], shade: rgb(0x6A1D08, 0.5)); let veins = CGMutablePath(); veins.move(to: at(512, 250)); veins.addLine(to: at(512, 790))
    for (y, w) in [(390.0, 118.0), (510.0, 150.0), (630.0, 124.0)] { for s in [-1.0, 1.0] { veins.move(to: at(512, y + 70)); veins.addQuadCurve(to: at(512 + s * w, y - 34), control: at(512 + s * w * 0.55, y + 34)) } }
    p.line(turned(veins, 28, around: M), 15, rgb(0xFFE0A8, 0.8))
}
icon("Winter") { p in
    p.ground([0xE4F4FF, 0x8FC0F2, 0x5A8BE0], [0x14233F, 0x060B16], slant: false); p.glow(at(300, 140), 640, rgb(0xFFFFFF, p.look == .light ? 0.65 : 0.06))
    let flake = CGMutablePath()
    for i in 0..<6 { let arm = CGMutablePath(); arm.move(to: M); arm.addLine(to: at(512, 176)); for (y, w) in [(262.0, 82.0), (366.0, 64.0)] { arm.move(to: at(512 - w, y - w * 0.72)); arm.addLine(to: at(512, y)); arm.addLine(to: at(512 + w, y - w * 0.72)) }; flake.addPath(turned(arm, CGFloat(i) * 60, around: M)) }
    let solid = flake.copy(strokingWithWidth: 46, lineCap: .round, lineJoin: .round, miterLimit: 4).normalized(using: .winding)
    p.gloss(solid, [0xFFFFFF, 0xE3F1FF], shade: rgb(0x17458F, 0.5), shine: 0.3, drop: 26); p.gloss(heart(at(512, 520), 190), [0xFF8FB0, 0xE8265E], shade: rgb(0x17458F, 0.4), drop: 12)
}
// Verspielt
icon("Cloud") { p in
    p.ground([0xC8B6FF, 0x8FB8FF], [0x221B40, 0x0B0916]); p.glow(at(780, 180), 480, rgb(0xFFD7F0, p.look == .light ? 0.8 : 0.1))
    var c = round(CGRect(x: 160, y: 470, width: 704, height: 290), 145); for r in [CGRect(x: 230, y: 330, width: 300, height: 300), CGRect(x: 420, y: 236, width: 360, height: 360)] { c = c.union(CGPath(ellipseIn: r, transform: nil)) }
    p.gloss(c, [0xFFFFFF, 0xDCE4FF], shade: rgb(0x38308A, 0.45), shine: 0.3, drop: 38)
    for x in [414.0, 610.0] { p.fill(CGPath(ellipseIn: CGRect(x: x - 27, y: 536, width: 54, height: 70), transform: nil), rgb(0x3A3366)); p.fill(CGPath(ellipseIn: CGRect(x: x - 12, y: 548, width: 22, height: 22), transform: nil), rgb(0xFFFFFF)) }
    for x in [332.0, 692.0] { p.glow(at(x, 634), 62, rgb(0xFF6F9F, 0.75)) }
    let smile = CGMutablePath(); smile.move(to: at(466, 628)); smile.addQuadCurve(to: at(558, 628), control: at(512, 690)); p.line(smile, 17, rgb(0x3A3366)); p.spark(262, 276, 44); p.spark(206, 372, 22, 0.85)
}
icon("Pixel") { p in
    p.ground([0x5B3FD6, 0x2B1B8A], [0x1A1240, 0x090616]); let rows = [".XX...XX.", "XXXX.XXXX", "XXXXXXXXX", "XXXXXXXXX", ".XXXXXXX.", "..XXXXX..", "...XXX...", "....X...."], u: CGFloat = 76, x0 = 512 - 4.5 * u, y0 = 524 - 4 * u
    for shade in [true, false] { for (j, row) in rows.enumerated() { for (i, cell) in row.enumerated() where cell == "X" {
        let r = CGRect(x: x0 + CGFloat(i) * u, y: y0 + CGFloat(j) * u, width: u, height: u); if shade { p.fill(CGPath(rect: r.offsetBy(dx: 0, dy: 30), transform: nil), rgb(0x0E0738, 0.55)); continue }
        let bright = (i, j) == (1, 1) || (i, j) == (2, 1) || (i, j) == (1, 2); p.fill(CGPath(rect: r.insetBy(dx: -0.5, dy: -0.5), transform: nil), bright ? rgb(0xFFF0F5) : rgb(j < 3 ? 0xFF6F9C : j < 5 ? 0xF23B76 : 0xC91C5B))
    } } }
}

// Saving

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."), assets = root.appendingPathComponent("App/Resources/Assets.xcassets")
func save(_ image: CGImage, _ url: URL, jpeg: Bool = false, side: Int = Int(S)) {
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: image.colorSpace!.model == .monochrome && !jpeg ? image.colorSpace! : space, bitmapInfo: image.colorSpace!.model == .monochrome && !jpeg ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!); try! rep.representation(using: jpeg ? .jpeg : .png, properties: jpeg ? [.compressionFactor: 0.9] : [:])!.write(to: url)
}
func write(_ json: Any, _ url: URL) { try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: url) }
func folder(_ name: String) -> URL { let url = assets.appendingPathComponent(name); try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true); return url }
let info: [String: Any] = ["author": "xcode", "version": 1]
func preview(_ name: String, _ light: CGImage, _ dark: CGImage) {
    let set = folder("IconPreview-\(name).imageset"); save(light, set.appendingPathComponent("light.jpg"), jpeg: true, side: 512); save(dark, set.appendingPathComponent("dark.jpg"), jpeg: true, side: 512)
    write(["images": [["idiom": "universal", "filename": "light.jpg"], ["idiom": "universal", "filename": "dark.jpg", "appearances": [["appearance": "luminosity", "value": "dark"]]]], "info": info], set.appendingPathComponent("Contents.json"))
}
var sheet: [[CGImage]] = []
for (name, draw) in icons {
    let set = folder("Icon-\(name).appiconset"); var entries: [[String: Any]] = [], pictures: [CGImage] = []
    for look in Look.allCases {
        let pen = Pen(look); draw(pen); let image = pen.image(), file = "Icon\(look.rawValue).png"; pictures.append(image); save(image, set.appendingPathComponent(file))
        var entry: [String: Any] = ["filename": file, "idiom": "universal", "platform": "ios", "size": "1024x1024"]; if look != .light { entry["appearances"] = [["appearance": "luminosity", "value": look == .dark ? "dark" : "tinted"]] }; entries.append(entry)
    }
    write(["images": entries, "info": info], set.appendingPathComponent("Contents.json")); preview(name, pictures[0], pictures[1]); sheet.append(pictures)
}
// The picture of the two stays what it is; only its small copy for the page is made here.
func load(_ name: String) -> CGImage { NSBitmapImageRep(data: try! Data(contentsOf: assets.appendingPathComponent("AppIcon.appiconset/\(name).png")))!.cgImage! }
preview("Default", load("Icon-1024"), load("Icon-1024-dark"))
// One sheet to look at all of them at once: big, and small as in the settings.
if CommandLine.arguments.count > 2 {
    let w = sheet.count * 200, c = CGContext(data: nil, width: w, height: 700, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(rgb(0x8A8A90)); c.fill(CGRect(x: 0, y: 0, width: w, height: 700)); c.interpolationQuality = .high
    for (i, pictures) in sheet.enumerated() { for (j, picture) in pictures.enumerated() { for (r, small) in [(CGRect(x: i * 200 + 10, y: 510 - j * 190, width: 180, height: 180), false), (CGRect(x: i * 200 + 14 + j * 62, y: 40, width: 44, height: 44), true)] { _ = small; c.saveGState(); c.addPath(round(r, r.width * 0.235)); c.clip(); c.draw(picture, in: r); c.restoreGState() } } }
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!); try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
print("\(icons.count) Symbole gezeichnet.")
