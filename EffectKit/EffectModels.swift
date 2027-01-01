import SwiftUI

/// An effect one of the two made up and kept on the server.
struct OwnEffect: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var look: CustomEffect
    var updatedAt: String?
    enum CodingKeys: String, CodingKey { case id, look; case updatedAt = "updated_at" }
    /// How a favourite of this kind is called on the server.
    var key: String { "own:" + id }
}
struct EffectShelf: Codable, Equatable, Sendable {
    var own: [OwnEffect] = []
    var favorites: [String] = []
}

/// What can be chosen: a ready effect, or one of one's own.
struct EffectPick: Identifiable, Equatable {
    var effect: ChatEffect
    var own: OwnEffect?
    var id: String { own?.key ?? effect.rawValue }
    var title: String { own?.look.name ?? effect.title }
}
extension EffectShelf {
    /// In the order they were marked. What no longer exists is left out.
    var loved: [EffectPick] {
        favorites.compactMap { key in
            if key.hasPrefix("own:") { return own.first { $0.key == key }.map { EffectPick(effect: .custom, own: $0) } }
            return ChatEffect(rawValue: key).flatMap { $0 == .custom ? nil : EffectPick(effect: $0) }
        }
    }
    var mine: [EffectPick] { own.map { EffectPick(effect: .custom, own: $0) } }
}

/// The small picture of an effect: its sign, or what was painted.
struct EffectIcon: View {
    let effect: ChatEffect
    var look: CustomEffect?
    var size = 58.0
    var body: some View {
        if let look { custom(look) } else { Text(effect.sign).font(.system(size: size * 0.5)) }
    }
    @ViewBuilder private func custom(_ look: CustomEffect) -> some View {
        if let lines = look.lines, !lines.isEmpty {
            // Only the painted part, as large as it fits.
            let xs = lines.flatMap { line in stride(from: 0, to: line.points.count - 1, by: 2).map { Double(line.points[$0]) } }, ys = lines.flatMap { line in stride(from: 1, to: line.points.count, by: 2).map { Double(line.points[$0]) / 0.75 } }
            let left = xs.min() ?? 0, top = ys.min() ?? 0, span = max(120, (xs.max() ?? 1000) - left, (ys.max() ?? 1000) - top)
            Canvas { c, s in
                let side = s.width * 0.84, scale = side / span, x = s.width / 2 - ((xs.max() ?? 0) + left) / 2 * scale, y = s.height / 2 - ((ys.max() ?? 0) + top) / 2 * scale
                EffectPainter.paint(c, lines.map { var line = $0; line.width = max(Int(span * 0.055), $0.width); return line }, in: CGRect(x: x, y: y, width: 1000 * scale, height: 1000 * scale / 0.75))
            }.frame(width: size * 0.8, height: size * 0.8)
        } else if let sign = look.signs.first {
            if let shape = CustomEffect.shapes.first(where: { $0.id == sign }) { Image(systemName: shape.symbol).font(.system(size: size * 0.42)).foregroundStyle(look.paints[0]) }
            else { Text(sign).font(.system(size: size * 0.46, weight: .heavy, design: .rounded)).foregroundStyle(look.paints[0]).lineLimit(1).minimumScaleFactor(0.3).padding(.horizontal, 3) }
        } else { Image(systemName: "paintpalette.fill").font(.system(size: size * 0.4)) }
    }
}

/// What is playing over the chat right now.
struct ChatEffectShow: Equatable {
    /// Different each time, so the same message can play again.
    var key = UUID()
    let message: String
    let effect: ChatEffect
    var custom: CustomEffect?
    var text = ""
    var quiet = false
    init(message: String, effect: ChatEffect, custom: CustomEffect? = nil, text: String = "", quiet: Bool = false) { self.message = message; self.effect = effect; self.custom = custom; self.text = text; self.quiet = quiet }
    init?(_ id: String, _ payload: ChatPayload) {
        guard let effect = payload.playable, effect.fullScreen else { return nil }
        self.init(message: id, effect: effect, custom: payload.customEffect, text: payload.words, quiet: payload.silent == true)
    }
}
extension ChatPayload {
    /// The effect of this message, as far as this app can show it.
    var playable: ChatEffect? { effect.flatMap(ChatEffect.init).flatMap { $0 == .custom && customEffect == nil ? nil : $0 } }
    var effectTitle: String? { playable.map { $0 == .custom ? "„\(customEffect?.name ?? "")“" : $0.title } }
}

#if DEBUG
extension CustomEffect {
    static var sample: CustomEffect {
        var look = CustomEffect(); look.name = "Für dich"; look.signs = ["#heart", "🐷", "#spark"]; look.colors = ["#ff5a8a", "#9a7bff"]; look.motion = "rise"; look.backdrop = "dark"; look.light = "jelly"; look.size = 0.25
        let heart = (0...40).flatMap { k -> [Int] in let a = Double(k) / 40 * 2 * .pi; return [Int(500 + 16 * pow(sin(a), 3) * 24), Int(480 - (13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)) * 19)] }
        look.lines = [Line(color: "#ff7aa0", width: 34, points: heart), Line(color: "#ffffff", width: 20, points: [330, 470, 400, 560, 500, 600, 600, 560, 670, 470])]
        return look
    }
}
#endif
