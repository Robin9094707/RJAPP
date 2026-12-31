import SwiftUI

/// The look of the conversation. It belongs to both: whoever changes it changes it for two.
struct ChatTheme: Codable, Equatable, Sendable {
    var theme = "classic"
    var backdrop = "none"
    var bubble: String?
    var bubble2: String?
    var dim: Double?
    var blur: Double?
    var assetID: String?
    enum CodingKeys: String, CodingKey { case theme, backdrop, bubble, bubble2, dim, blur; case assetID = "asset_id" }

    /// The look of a single message that was sent in its own colour.
    func painted(_ color: String?) -> ChatTheme? {
        guard let parts = color?.split(separator: ",").map(String.init), let first = parts.first, Color(chatHex: first) != nil else { return nil }
        var look = self; look.theme = "custom"; look.bubble = first; look.bubble2 = parts.count > 1 ? parts[1] : nil; return look
    }
    /// Ready-made colours for a single message.
    static let paints: [(name: String, color: String)] = [("Rot", "#ff5a5f,#d7263d"), ("Orange", "#ffa62b,#f0631e"), ("Gelb", "#ffe66d,#ffd23f"), ("Grün", "#4cd17b,#16994b"), ("Türkis", "#2fd6c3,#0f9aa8"), ("Blau", "#4aa8ff,#1463e6"), ("Lila", "#b78bff,#7a3ff0"), ("Pink", "#ff8ac4,#ec2f8c"), ("Abendrot", "#ff9a4d,#d6336c"), ("Polarlicht", "#18b79a,#6b4fe0"), ("Schwarz", "#4a4a52,#1c1c22"), ("Weiß", "#ffffff,#eceaf2")]

    struct Preset: Identifiable { let id: String; let name: String; let colors: [UInt32] }
    static let presets = [
        Preset(id: "classic", name: "Klassisch", colors: [0x3AA0FF, 0x0A7AFF]), Preset(id: "rose", name: "Rosé", colors: [0xFF7A9C, 0xE8315F]),
        Preset(id: "sunset", name: "Abendrot", colors: [0xFF9A4D, 0xE63E73]), Preset(id: "ocean", name: "Ozean", colors: [0x22B8D6, 0x1467C8]),
        Preset(id: "forest", name: "Wald", colors: [0x3FAE72, 0x137A5B]), Preset(id: "lavender", name: "Lavendel", colors: [0xB48CFF, 0x7B4FE0]),
        Preset(id: "aurora", name: "Polarlicht", colors: [0x18B79A, 0x6B4FE0]), Preset(id: "midnight", name: "Mitternacht", colors: [0x5B6CF0, 0x3A2F9E]),
        Preset(id: "gold", name: "Gold", colors: [0xD79A2B, 0xA8641A])]
    static let backdrops: [(id: String, name: String)] = [("none", "Schlicht"), ("rose", "Rosé"), ("sunset", "Abendrot"), ("ocean", "Ozean"), ("forest", "Wald"), ("lavender", "Lavendel"), ("aurora", "Polarlicht"), ("midnight", "Mitternacht"), ("hearts", "Herzen"), ("stars", "Sterne"), ("clouds", "Wolken")]

    var colors: [Color] {
        if theme == "custom", let first = bubble.flatMap(Color.init(chatHex:)) { return [first, bubble2.flatMap(Color.init(chatHex:)) ?? first] }
        return (Self.presets.first { $0.id == theme } ?? Self.presets[0]).colors.map(Color.init(chatRGB:))
    }
    var tint: Color { colors.last ?? .blue }
    /// White on dark colours, black on light ones.
    var ink: Color {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(tint).getRed(&r, green: &g, blue: &b, alpha: &a)
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.74 ? .black : .white
    }
    var gradient: LinearGradient { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) }
}

extension Color {
    init(chatRGB value: UInt32) { self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255) }
    init?(chatHex text: String) { guard text.count == 7, let value = UInt32(text.dropFirst(), radix: 16) else { return nil }; self.init(chatRGB: value) }
    var chatHex: String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(max(0, min(1, r)) * 255 + 0.5), Int(max(0, min(1, g)) * 255 + 0.5), Int(max(0, min(1, b)) * 255 + 0.5))
    }
#if !os(watchOS)
    static let chatPage = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    static let chatTheirs = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.16, green: 0.16, blue: 0.175, alpha: 1) : UIColor(red: 0.914, green: 0.914, blue: 0.925, alpha: 1) })
#endif
}
