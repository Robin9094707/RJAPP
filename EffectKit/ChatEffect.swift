import SwiftUI

/// Every effect a message can carry. The names go over the wire and never change.
enum ChatEffect: String, CaseIterable, Identifiable {
    case slam, loud, gentle, ink
    case confetti, hearts, balloons, fireworks, lasers, echo, spotlight, stars
    case kisses, roses, heartbeat, together
    case snow, bubbles, aurora, butterflies, sunrise
    case cupid, iloveyou, forever, heartrain, magnet
    case snuggle, blanket, bearhug, cocoa, purr, goodnight
    case pummel, bacon, poke, pillows, ducks, snacks
    case disco, rainbow, meadow
    /// Made up by one of the two. The message brings the look along.
    case custom
    var id: String { rawValue }

    struct Group: Identifiable { let id: String; let title: String; let symbol: String; let effects: [ChatEffect] }
    static let groups = [
        Group(id: "love", title: "Liebe", symbol: "heart.fill", effects: [.cupid, .iloveyou, .heartrain, .forever, .magnet, .kisses, .roses, .heartbeat, .together, .butterflies, .sunrise]),
        Group(id: "cuddle", title: "Kuscheln", symbol: "moon.zzz.fill", effects: [.snuggle, .blanket, .bearhug, .cocoa, .purr, .goodnight]),
        Group(id: "funny", title: "Lustig", symbol: "face.smiling.inverse", effects: [.pummel, .bacon, .poke, .pillows, .ducks, .snacks]),
        Group(id: "screen", title: "Bildschirm", symbol: "sparkles", effects: [.confetti, .hearts, .balloons, .fireworks, .disco, .rainbow, .meadow, .lasers, .echo, .spotlight, .stars, .snow, .bubbles, .aurora]),
        Group(id: "bubble", title: "Blase", symbol: "bubble.fill", effects: bubble)]
    static let bubble: [Self] = [.slam, .loud, .gentle, .ink]
    /// Servers before 13.0.1 would refuse a message with one of these.
    static let fresh: Set<Self> = [.snow, .bubbles, .aurora, .butterflies, .sunrise]
    /// And servers before 13.14 one of these.
    static let since1314: Set<Self> = [.cupid, .iloveyou, .forever, .heartrain, .magnet, .snuggle, .blanket, .bearhug, .cocoa, .purr, .goodnight, .pummel, .bacon, .poke, .pillows, .ducks, .snacks, .disco, .rainbow, .meadow, .custom]
    var fullScreen: Bool { !Self.bubble.contains(self) }
    var title: String {
        switch self {
        case .slam: "Knall"; case .loud: "Laut"; case .gentle: "Sanft"; case .ink: "Geheimtinte"
        case .confetti: "Konfetti"; case .hearts: "Herzen"; case .balloons: "Ballons"; case .fireworks: "Feuerwerk"; case .lasers: "Laser"; case .echo: "Echo"; case .spotlight: "Scheinwerfer"; case .stars: "Sternschnuppen"
        case .kisses: "Kussregen"; case .roses: "Rosenblätter"; case .heartbeat: "Herzschlag"; case .together: "Wir zwei"
        case .snow: "Schneefall"; case .bubbles: "Seifenblasen"; case .aurora: "Nordlicht"; case .butterflies: "Schmetterlinge"; case .sunrise: "Sonnenaufgang"
        case .cupid: "Amors Pfeil"; case .iloveyou: "Ich liebe dich"; case .forever: "Für immer"; case .heartrain: "Herzregen"; case .magnet: "Anziehung"
        case .snuggle: "Kuscheln"; case .blanket: "Kuscheldecke"; case .bearhug: "Bärenumarmung"; case .cocoa: "Heißer Kakao"; case .purr: "Schnurrkatze"; case .goodnight: "Gute Nacht"
        case .pummel: "Pummelchen"; case .bacon: "Speckliebe"; case .poke: "Bäuchlein"; case .pillows: "Kissenschlacht"; case .ducks: "Entenparade"; case .snacks: "Naschregen"
        case .disco: "Disco"; case .rainbow: "Regenbogen"; case .meadow: "Blumenwiese"; case .custom: "Eigener Effekt"
        }
    }
    /// The little picture that stands for it, on the iPhone as well as on the watch.
    var sign: String {
        switch self {
        case .slam: "💥"; case .loud: "📢"; case .gentle: "🍃"; case .ink: "🤫"
        case .confetti: "🎉"; case .hearts: "❤️"; case .balloons: "🎈"; case .fireworks: "🎆"; case .lasers: "⚡️"; case .echo: "💬"; case .spotlight: "🔦"; case .stars: "🌠"
        case .kisses: "💋"; case .roses: "🌹"; case .heartbeat: "💓"; case .together: "💞"
        case .snow: "❄️"; case .bubbles: "🫧"; case .aurora: "🌌"; case .butterflies: "🦋"; case .sunrise: "🌅"
        case .cupid: "💘"; case .iloveyou: "💌"; case .forever: "♾️"; case .heartrain: "💕"; case .magnet: "🧲"
        case .snuggle: "🤗"; case .blanket: "🧶"; case .bearhug: "🐻"; case .cocoa: "☕️"; case .purr: "🐱"; case .goodnight: "🌙"
        case .pummel: "🐷"; case .bacon: "🥓"; case .poke: "👉"; case .pillows: "🪶"; case .ducks: "🦆"; case .snacks: "🍩"
        case .disco: "🪩"; case .rainbow: "🌈"; case .meadow: "🌷"; case .custom: "🎨"
        }
    }
    var seconds: Double {
        switch self {
        case .heartbeat: 4.2; case .spotlight: 3.6; case .fireworks: 5.4; case .together: 5.2; case .snow, .aurora, .sunrise: 5.6
        case .iloveyou, .blanket, .goodnight, .pummel, .poke, .forever, .meadow: 5.4
        default: 4.8
        }
    }
    /// How the bubble that sent it moves while it plays.
    var light: EffectLight {
        switch self {
        case .hearts, .heartbeat, .cupid, .together, .magnet, .bearhug, .heartrain: .beat
        case .pummel, .bacon, .poke, .bubbles, .snacks: .jelly
        case .balloons, .butterflies, .snuggle, .blanket, .goodnight, .cocoa, .ducks, .snow: .float
        case .pillows, .purr, .confetti: .shake
        default: .glow
        }
    }
    /// The colours of the light around it.
    var glow: [Color] {
        let values: [UInt32] = switch self {
        case .confetti: [0xFFB02E, 0xFF3B6B, 0x2F9BFF]; case .fireworks: [0xFFD36B, 0xFF5C86]; case .lasers, .disco: [0xFF4FD8, 0x38E1FF, 0xB6FF5C]
        case .balloons: [0xFF3B6B, 0x2F9BFF]; case .stars, .goodnight: [0xBFC8FF, 0xFFE9AE]; case .snow: [0xFFFFFF, 0x9CC3F0]; case .bubbles: [0x8FF0E0, 0xE79BFF]
        case .aurora: [0x35F0A0, 0x6A6BFF]; case .butterflies: [0xFF7BA5, 0x9C8BFF]; case .sunrise, .spotlight: [0xFFE3A0, 0xFF9A4D]
        case .together, .forever, .magnet: [0xFF6E92, 0x9A7BFF]; case .snuggle, .blanket: [0xFFC2A8, 0xFF8FA8]; case .bearhug, .cocoa: [0xE9B27C, 0xFF9E7A]
        case .purr: [0xFFC078, 0xFF9AB0]; case .pummel, .poke: [0xFFB3C9, 0xFF7FA6]; case .bacon: [0xFF8C7A, 0xFFD9B8]; case .pillows: [0xFFB3C9, 0xB9CCFF]
        case .ducks: [0xFFE04D, 0x6FC6FF]; case .snacks: [0xFFB55C, 0xFF7BA5]; case .rainbow: [0xFF5C5C, 0xFFD84D, 0x4CC9FF]; case .meadow: [0x8EDB6B, 0xFF9AC2]
        default: [0xFF7A9C, 0xE8315F]
        }
        return values.map(Color.init(chatRGB:))
    }
}

/// How the message itself moves while its effect plays, so everybody sees where it comes from.
enum EffectLight: String, CaseIterable, Identifiable {
    case glow, beat, jelly, float, shake, shine, none
    var id: String { rawValue }
    var title: String { switch self { case .glow: "Leuchten"; case .beat: "Herzschlag"; case .jelly: "Wabbeln"; case .float: "Schweben"; case .shake: "Wackeln"; case .shine: "Funkeln"; case .none: "Ruhig" } }
    var symbol: String { switch self { case .glow: "sun.max.fill"; case .beat: "heart.fill"; case .jelly: "drop.fill"; case .float: "cloud.fill"; case .shake: "iphone.radiowaves.left.and.right"; case .shine: "sparkles"; case .none: "bubble.fill" } }

    struct Pose { var x = 1.0, y = 1.0, turn = 0.0, lift = 0.0 }
    /// From nothing but the time. At both ends the message stands exactly where it belongs.
    func pose(_ t: Double, of seconds: Double) -> Pose {
        guard t > 0, t < seconds else { return Pose() }
        let v = min(1, t / 0.35) * min(1, (seconds - t) / 0.5)
        switch self {
        case .glow, .shine: return Pose(x: 1 + 0.045 * v, y: 1 + 0.045 * v)
        case .beat:
            let p = t.truncatingRemainder(dividingBy: 1), beat = exp(-pow((p - 0.1) / 0.07, 2)) + 0.6 * exp(-pow((p - 0.34) / 0.08, 2))
            return Pose(x: 1 + (0.02 + 0.09 * beat) * v, y: 1 + (0.02 + 0.09 * beat) * v)
        case .jelly:
            let q = sin(t * 9) * (0.045 + 0.05 * exp(-t.truncatingRemainder(dividingBy: 1.4) * 2)) * v
            return Pose(x: 1 + 0.03 * v + q, y: 1 + 0.03 * v - q)
        case .float: return Pose(x: 1 + 0.03 * v, y: 1 + 0.03 * v, turn: sin(t * 1.7) * 0.022 * v, lift: -(4 + sin(t * 2.3) * 4) * v)
        case .shake: return Pose(x: 1 + 0.03 * v, y: 1 + 0.03 * v, turn: sin(t * 26) * 0.024 * v * (0.35 + 0.65 * exp(-t.truncatingRemainder(dividingBy: 1.2) * 3)))
        case .none: return Pose()
        }
    }
}

extension CustomEffect {
    var paints: [Color] { let all = colors.compactMap(Color.init(chatHex:)); return all.isEmpty ? [Color(chatRGB: 0xFF5A8A)] : all }
    var bubbleLight: EffectLight { EffectLight(rawValue: light) ?? .glow }
    static let motions: [(id: String, title: String, symbol: String)] = [("rain", "Regnen", "cloud.rain.fill"), ("rise", "Aufsteigen", "arrow.up"), ("burst", "Platzen", "burst.fill"), ("orbit", "Kreisen", "arrow.triangle.2.circlepath"), ("wave", "Welle", "water.waves"), ("zoom", "Groß", "plus.magnifyingglass")]
    static let shapes: [(id: String, symbol: String)] = [("#heart", "heart.fill"), ("#star", "star.fill"), ("#flower", "camera.macro"), ("#dot", "circle.fill"), ("#spark", "sparkle")]
}
