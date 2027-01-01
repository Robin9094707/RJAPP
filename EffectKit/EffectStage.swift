import SwiftUI
#if os(watchOS)
import WatchKit
#endif

/// Where the message stands that an effect belongs to. Written by its row, read in every picture; nobody observes it.
@MainActor final class EffectSpot {
    static let shared = EffectSpot()
    private(set) var id: String?
    private var told: CGRect?
    /// On the iPhone the list knows where a row is, also while it moves.
    var find: ((String) -> CGRect?)?
    var rect: CGRect? { get { id.flatMap { find?($0) } ?? told } set { told = newValue } }
    /// The row moves by itself from now on and tells where it is.
    func begin(_ id: String, light: EffectLight, seconds: Double) {
        self.id = id; rect = nil
        NotificationCenter.default.post(name: .effectShines, object: id, userInfo: ["light": light.rawValue, "seconds": seconds])
    }
    func end(_ id: String) { if self.id == id { self.id = nil; rect = nil } }
}
extension Notification.Name { static let effectShines = Notification.Name("rjlove.effect-shines") }

/// The effect over the whole screen. The message it came with stays readable and is lit in the colours of the effect.
struct ChatScreenEffect: View {
    let effect: ChatEffect
    var custom: CustomEffect?
    var text = ""
    /// Sent silently: it can be seen, but nothing vibrates.
    var quiet = false
    var tint = Color(chatRGB: 0x0A7AFF)
    /// Which message it belongs to, or a fixed place for a preview.
    var message: String?
    var place: CGRect?
    /// The watch draws the same picture smaller.
    var scale = 1.0
    let finished: () -> Void
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var calm
    private var painter: EffectPainter { EffectPainter(effect: effect, custom: custom, text: text, tint: tint) }
    private var light: EffectLight { custom?.bubbleLight ?? effect.light }
    var body: some View {
        let painter = painter, glow = custom?.paints ?? effect.glow
        TimelineView(.animation(minimumInterval: scale < 1 ? 1 / 30 : nil)) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            let spot = (place ?? (message != nil && message == EffectSpot.shared.id ? EffectSpot.shared.rect : nil)).map { CGRect(x: $0.minX / scale, y: $0.minY / scale, width: $0.width / scale, height: $0.height / scale) }
            Canvas(rendersAsynchronously: false) { context, size in
                context.scaleBy(x: scale, y: scale)
                let wide = CGSize(width: size.width / scale, height: size.height / scale)
                if calm { painter.drawCalm(&context, wide, t); return }
                var aimed = painter; aimed.spot = spot
                context.drawLayer { aimed.draw(&$0, wide, t) }
                if let spot { shine(&context, spot, t, painter.seconds, glow) }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true).ignoresSafeArea()
        .task {
            if let message, !calm { EffectSpot.shared.begin(message, light: light, seconds: painter.seconds) }
            haptics()
            try? await Task.sleep(for: .seconds(calm ? 1.8 : painter.seconds)); if let message { EffectSpot.shared.end(message) }
            if !Task.isCancelled { finished() }
        }
    }

    /// Everything that lies over the message is wiped away softly, then light in the colours of the effect runs around it.
    private func shine(_ c: inout GraphicsContext, _ rect: CGRect, _ t: Double, _ end: Double, _ colors: [Color]) {
        guard rect.width > 4, t > 0, t < end else { return }
        let v = min(1, t / 0.4) * min(1, (end - t) / 0.6), pose = light.pose(t, of: end)
        let box = CGRect(x: rect.midX - rect.width * pose.x / 2, y: rect.midY - rect.height * pose.y / 2 + pose.lift, width: rect.width * pose.x, height: rect.height * pose.y)
        let shape = Path(roundedRect: box.insetBy(dx: -2, dy: -2), cornerRadius: min(21, box.height / 2 + 2), style: .continuous)
        var wipe = c; wipe.opacity = v * 0.94; wipe.blendMode = .destinationOut; wipe.addFilter(.blur(radius: 5)); wipe.drawLayer { $0.fill(shape, with: .color(.black)) }
        guard light != .none else { return }
        let pulse = 0.75 + 0.25 * sin(t * (light == .beat ? 2 * .pi : 3.2))
        let paint = GraphicsContext.Shading.conicGradient(Gradient(colors: colors + [colors[0]]), center: CGPoint(x: box.midX, y: box.midY), angle: .radians(t * 1.7))
        c.drawLayer { l in l.opacity = v * pulse; l.addFilter(.blur(radius: 11)); l.stroke(shape, with: paint, lineWidth: 11) }
        c.drawLayer { l in l.opacity = v; l.stroke(shape, with: paint, lineWidth: 2.6) }
        guard light == .shine || light == .glow else { return }
        for i in 0..<12 {
            // Small lights along the edge, each in its own rhythm.
            let along = (Double(i) / 12 + t * 0.05).truncatingRemainder(dividingBy: 1), part = shape.trimmedPath(from: 0, to: max(0.001, along)), point = part.currentPoint ?? .zero, size = (light == .shine ? 9 : 5.5) * abs(sin(t * 2.6 + Double(i) * 1.9))
            c.drawLayer { l in l.opacity = v; l.translateBy(x: point.x, y: point.y); l.fill(EffectShapes.spark(size * 2), with: .color(.white)); l.blendMode = .plusLighter; l.fill(Path(ellipseIn: CGRect(x: -size, y: -size, width: size * 2, height: size * 2)), with: .radialGradient(Gradient(colors: [colors[i % colors.count].opacity(0.8), .clear]), center: .zero, startRadius: 0, endRadius: size)) }
        }
    }

    private func haptics() {
        guard !calm, !quiet else { return }
        let beats: [Double] = switch effect {
        case .heartbeat: [0, 0.22, 1, 1.22, 2, 2.22, 3, 3.22]
        case .fireworks: [0.75, 1.37, 1.99, 2.61, 3.23, 3.85]
        case .pummel: [0.62, 1.32, 1.86, 2.25]
        case .poke: [0.9, 2.1, 3.3]
        case .cupid: [1.25]
        case .magnet: [1.7]
        case .pillows: [0.9, 1.5, 2.2]
        case .bearhug: [1.1, 2, 2.9]
        case .purr: stride(from: 0.8, to: 3.8, by: 0.25).map { $0 }
        default: [0]
        }
        Task { @MainActor in
            var now = 0.0
            for beat in beats { if beat > now { try? await Task.sleep(for: .seconds(beat - now)); now = beat }; if Task.isCancelled { return }; tick() }
        }
    }
    private func tick() {
        #if os(watchOS)
        // The watch already tapped for the message itself; a few single clicks are enough.
        WKInterfaceDevice.current().play(.click)
        #else
        switch effect { case .purr: Haptics.impact(.soft); case .pummel, .poke, .magnet, .cupid, .heartbeat: Haptics.impact(.heavy); case .confetti: Haptics.success(); default: Haptics.impact(.medium) }
        #endif
    }
}

/// Lets a bubble move with its effect. Only the picture moves: nothing around it is laid out again.
struct EffectDance: ViewModifier {
    let id: String
    /// Only messages with an effect over the whole screen get this; it never changes for a message.
    let active: Bool
    @State private var passed = 0.0
    @State private var light = EffectLight.none
    @State private var seconds = 1.0
    @State private var box = Box()
    private final class Box { var rect = CGRect.zero }
    private struct Move: GeometryEffect {
        var passed: Double; let light: EffectLight; let seconds: Double
        var animatableData: Double { get { passed } set { passed = newValue } }
        func effectValue(size: CGSize) -> ProjectionTransform {
            let pose = light.pose(passed, of: seconds)
            guard pose.x != 1 || pose.y != 1 || pose.turn != 0 || pose.lift != 0 else { return ProjectionTransform() }
            var t = CGAffineTransform(translationX: size.width / 2, y: size.height / 2 + pose.lift); t = t.rotated(by: pose.turn).scaledBy(x: pose.x, y: pose.y).translatedBy(x: -size.width / 2, y: -size.height / 2)
            return ProjectionTransform(t)
        }
    }
    func body(content: Content) -> some View {
        if active {
            content.modifier(Move(passed: passed, light: light, seconds: seconds))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [box] value in box.rect = value; if EffectSpot.shared.id == id { EffectSpot.shared.rect = value } }
                .onReceive(NotificationCenter.default.publisher(for: .effectShines)) { note in
                    guard note.object as? String == id else { return }
                    EffectSpot.shared.rect = box.rect
                    light = (note.userInfo?["light"] as? String).flatMap(EffectLight.init) ?? .glow; seconds = note.userInfo?["seconds"] as? Double ?? 4; passed = 0
                    Task { @MainActor in withAnimation(.linear(duration: seconds)) { passed = seconds } }
                }
        } else { content }
    }
}
