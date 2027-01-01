import SwiftUI

/// Appears below the text as soon as words are selected. Everything here changes only these letters, and they stay selected.
struct FormatBar: View {
    let theme: ChatTheme
    private enum Part: String, CaseIterable { case style, color, effect, cover }
    @State private var part: Part?
    private var draft: DraftText { .shared }
    private static let colors = ["#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2", "#ff2d78", "#a2845e", "#ffffff", "#000000"]
    private static let blends = ["rainbow", "#ff5a8a,#ff9f43", "#ff2d78,#7a5cff", "#00c6ff,#0072ff", "#2ee59d,#0aa1a8", "#f9d423,#ff4e50"]
    private static let effects = [("wave", "Welle"), ("shake", "Wackeln"), ("bounce", "Hüpfen"), ("pulse", "Herzschlag"), ("dance", "Tanzen"), ("glow", "Leuchten"), ("sparkle", "Funkeln"), ("rainbow", "Regenbogen")]

    var body: some View {
        let look = draft.look
        VStack(spacing: 0) {
            Divider().padding(.horizontal, 12)
            if look.effect != nil || look.cover != nil { sample }
            if let part {
                ScrollView(.horizontal) { HStack(spacing: 8) { choices(part, look) }.padding(.horizontal, 10).padding(.top, 7) }.scrollIndicators(.hidden).transition(.opacity)
            }
                HStack(spacing: 3) {
                    button("bold", "Fett", look.weight == "bold") { $0.weight = look.weight == "bold" ? nil : "bold" }
                    button("italic", "Kursiv", look.italic == true) { $0.italic = look.italic == true ? nil : true }
                    button("underline", "Unterstrichen", look.underline == true) { $0.underline = look.underline == true ? nil : true }
                    button("strikethrough", "Durchgestrichen", look.strike == true) { $0.strike = look.strike == true ? nil : true }
                    tab(.style, "textformat.size", "Größe und Schrift", look.size != nil || look.font != nil || look.weight == "thin" || look.weight == "heavy")
                    tab(.color, "paintpalette.fill", "Farbe", look.color != nil)
                    tab(.effect, "sparkles", "Effekt", look.effect != nil)
                    tab(.cover, "eye.slash.fill", "Verstecken", look.cover != nil)
                    // Always there: if it came and went, every other button would slide away under the finger.
                    button("eraser", "Formatierung entfernen", false) { $0 = TextLook() }.opacity(look.plain ? 0.25 : 1).disabled(look.plain)
                }.padding(.horizontal, 8).padding(.vertical, 5)
        }.animation(.spring(duration: 0.28, bounce: 0.1), value: part).accessibilityElement(children: .contain).accessibilityIdentifier("chat-format")
    }

    /// What the other one will see, because the field itself stands still while writing.
    private var sample: some View {
        let words = draft.text as NSString, from = min(draft.selection.lowerBound, words.length), count = min(draft.selection.upperBound, words.length, from + 60) - from
        let text = words.substring(with: NSRange(location: from, length: max(0, count)))
        let spans = draft.spans.compactMap { let start = max($0.at, from), end = min($0.end, from + count); return end > start ? TextSpan(at: start - from, count: end - start, look: $0.look) : nil }
        return RichWords(text: text, spans: spans, key: "sample", ink: theme.ink, ground: theme.tint, touch: false).font(.body).foregroundStyle(theme.ink).lineLimit(2)
            .padding(.horizontal, 13).padding(.vertical, 7).background(theme.gradient, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 12).padding(.top, 8).accessibilityHidden(true)
    }
    @ViewBuilder private func choices(_ part: Part, _ look: TextLook) -> some View {
        switch part {
        case .style:
            ForEach([("small", "Klein"), ("big", "Groß"), ("huge", "Riesig")], id: \.0) { name, title in chip(title, look.size == name, TextLook(size: name == "small" ? name : nil)) { $0.size = look.size == name ? nil : name } }
            ForEach([("thin", "Dünn"), ("heavy", "Extra dick")], id: \.0) { name, title in chip(title, look.weight == name, TextLook(weight: name)) { $0.weight = look.weight == name ? nil : name } }
            ForEach([("round", "Rund"), ("serif", "Klassisch"), ("mono", "Maschine")], id: \.0) { name, title in chip(title, look.font == name, TextLook(font: name)) { $0.font = look.font == name ? nil : name } }
        case .color:
            ForEach(Self.blends + Self.colors, id: \.self) { name in dot(name, look.color == name) { $0.color = look.color == name ? nil : name } }
        case .effect:
            ForEach(Self.effects, id: \.0) { name, title in chip(title, look.effect == name, TextLook(effect: name)) { $0.effect = look.effect == name ? nil : name } }
        case .cover:
            chip("Antippen zum Lesen", look.cover == "tap", TextLook(), "hand.tap.fill") { $0.cover = look.cover == "tap" ? nil : "tap" }
            chip("Freiwischen", look.cover == "wipe", TextLook(), "hand.draw.fill") { $0.cover = look.cover == "wipe" ? nil : "wipe" }
        }
    }
    private func apply(_ change: (inout TextLook) -> Void) { Haptics.selection(); draft.change(change) }
    private func icon(_ symbol: String, _ on: Bool) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.primary)).frame(maxWidth: 44).frame(height: 34)
            .background { if on { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.gradient) } }.contentShape(Rectangle())
    }
    private func button(_ symbol: String, _ title: String, _ on: Bool, _ change: @escaping (inout TextLook) -> Void) -> some View {
        Button { apply(change) } label: { icon(symbol, on) }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("format-" + symbol)
    }
    private func tab(_ which: Part, _ symbol: String, _ title: String, _ used: Bool) -> some View {
        Button { Haptics.selection(); part = part == which ? nil : which } label: {
            icon(symbol, used).overlay(alignment: .bottom) { if part == which { Capsule().fill(theme.tint).frame(width: 16, height: 3).offset(y: 3) } }
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityIdentifier("format-" + which.rawValue)
    }
    private func chip(_ title: String, _ on: Bool, _ look: TextLook, _ symbol: String? = nil, _ change: @escaping (inout TextLook) -> Void) -> some View {
        Button { apply(change) } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.footnote) }
                RichWords(text: title, spans: [TextSpan(at: 0, count: title.utf16.count, look: look)], key: "chip", ink: on ? theme.ink : .primary, ground: on ? theme.tint : nil, touch: false).font(.body)
            }.foregroundStyle(on ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.primary)).fixedSize().padding(.horizontal, 13).frame(height: 36)
                .background { Capsule().fill(on ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(.quaternary)) }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func dot(_ name: String, _ on: Bool, _ change: @escaping (inout TextLook) -> Void) -> some View {
        let shades = name == "rainbow" ? [Color.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red] : name.split(separator: ",").compactMap { RichStyle.color($0).map(Color.init(uiColor:)) }
        return Button { apply(change) } label: {
            Circle().fill(name == "rainbow" ? AnyShapeStyle(AngularGradient(colors: shades, center: .center)) : AnyShapeStyle(LinearGradient(colors: shades.count == 1 ? shades + shades : shades, startPoint: .topLeading, endPoint: .bottomTrailing)))
                .frame(width: 28, height: 28).overlay { Circle().strokeBorder(.primary.opacity(0.18)) }.padding(4).overlay { if on { Circle().strokeBorder(theme.tint, lineWidth: 2.5) } }.contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(name == "rainbow" ? "Regenbogen" : shades.count > 1 ? "Farbverlauf" : "Farbe").accessibilityAddTraits(on ? .isSelected : [])
    }
}
