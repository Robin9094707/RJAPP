import SwiftUI
import UIKit

/// Fonts and colours of formatted letters, the same in the input field, in the bubble and on the watch.
enum RichStyle {
    static func font(_ look: TextLook, size base: CGFloat) -> UIFont {
        let size = base * (look.size == "small" ? 0.78 : look.size == "big" ? 1.38 : look.size == "huge" ? 1.95 : 1)
        let weight: UIFont.Weight = look.weight == "thin" ? .light : look.weight == "bold" ? .bold : look.weight == "heavy" ? .black : .regular
        var shape = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        if let design: UIFontDescriptor.SystemDesign = look.font == "round" ? .rounded : look.font == "serif" ? .serif : look.font == "mono" ? .monospaced : nil, let other = shape.withDesign(design) { shape = other }
        if look.italic == true, let other = shape.withSymbolicTraits(shape.symbolicTraits.union(.traitItalic)) { shape = other }
        return UIFont(descriptor: shape, size: size)
    }
    static func color(_ hex: Substring) -> UIColor? {
        guard hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return UIColor(red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    private static func parts(_ color: UIColor) -> (CGFloat, CGFloat, CGFloat) { var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)); color.getRed(&r, green: &g, blue: &b, alpha: &a); return (r, g, b) }
    private static func light(_ c: (CGFloat, CGFloat, CGFloat)) -> Double {
        func line(_ v: CGFloat) -> Double { let v = Double(min(1, max(0, v))); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(c.0) + 0.7152 * line(c.1) + 0.0722 * line(c.2)
    }
    /// The same colour, only as much lighter or darker as it takes to read it on this ground: blue on a blue bubble turns into light blue.
    static func legible(_ color: UIColor, on ground: UIColor?) -> UIColor {
        guard let ground else { return color }
        let under = light(parts(ground)), own = parts(color), goal: CGFloat = under > 0.4 ? 0 : 1, need = under > 0.4 ? 1.9 : 2.1
        for step in 0...9 {
            let share = CGFloat(step) * 0.09, mixed = (own.0 + (goal - own.0) * share, own.1 + (goal - own.1) * share, own.2 + (goal - own.2) * share), over = light(mixed)
            if (max(over, under) + 0.05) / (min(over, under) + 0.05) >= need { return step == 0 ? color : UIColor(red: mixed.0, green: mixed.1, blue: mixed.2, alpha: 1) }
        }
        return goal == 1 ? .white : .black
    }
    static func colors(_ look: TextLook, letters: Int, on ground: UIColor?) -> [UIColor] { colors(look, letters: letters).map { legible($0, on: ground) } }
    /// One colour for everything, or one for every letter.
    static func colors(_ look: TextLook, letters: Int) -> [UIColor] {
        if look.effect == "rainbow" || look.color == "rainbow" { return (0..<letters).map { UIColor(hue: CGFloat($0 % 14) / 14, saturation: 0.82, brightness: 0.95, alpha: 1) } }
        let ends = (look.color ?? "").split(separator: ",").compactMap(color)
        guard let first = ends.first else { return [] }
        guard ends.count > 1, letters > 1 else { return [first] }
        var a = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0)), b = a
        first.getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3); ends[1].getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3)
        return (0..<letters).map { let part = CGFloat($0) / CGFloat(letters - 1); return UIColor(red: a.0 + (b.0 - a.0) * part, green: a.1 + (b.1 - a.1) * part, blue: a.2 + (b.2 - a.2) * part, alpha: 1) }
    }
    #if os(iOS)
    /// Inside the input field. Letters that will move or hide are marked there, moving ones would only disturb while writing.
    static func paint(_ target: NSTextStorage, _ spans: [TextSpan], tint: UIColor, on ground: UIColor) {
        let base = UIFont.preferredFont(forTextStyle: .body).pointSize, text = target.string as NSString
        for span in spans {
            let range = NSRange(location: span.at, length: span.count)
            var looks: [NSAttributedString.Key: Any] = [.font: font(span.look, size: base)]
            if span.look.underline == true { looks[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            else if span.look.effect != nil { looks[.underlineStyle] = NSUnderlineStyle.thick.union(.patternDot).rawValue; looks[.underlineColor] = tint }
            if span.look.strike == true { looks[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if span.look.cover != nil { looks[.backgroundColor] = tint.withAlphaComponent(0.24) }
            target.addAttributes(looks, range: range)
            var letters: [NSRange] = []; text.enumerateSubstrings(in: range, options: .byComposedCharacterSequences) { _, place, _, _ in letters.append(place) }
            let shades = colors(span.look, letters: letters.count, on: ground)
            if shades.count == 1 { target.addAttribute(.foregroundColor, value: shades[0], range: range) }
            else { for (place, shade) in zip(letters, shades) { target.addAttribute(.foregroundColor, value: shade, range: place) } }
        }
    }
    #endif
}

/// Which hidden words somebody has opened. They stay open until the app starts anew.
@MainActor @Observable final class RichOpen {
    static let shared = RichOpen()
    fileprivate(set) var opened: [String: Date] = [:]
    fileprivate var rubbed: [String: [CGPoint]] = [:]
    func open(_ key: String) {
        guard opened[key] == nil else { return }
        opened[key] = .now; rubbed[key] = nil
        // One more pass when it has faded, so that the clock can stop.
        Task { try? await Task.sleep(for: .seconds(RichWords.fade + 0.1)); if opened[key] != nil { opened[key] = .distantPast } }
    }
    static func groups(_ spans: [TextSpan]) -> [(id: Int, wipe: Bool, range: Range<Int>)] {
        var list: [(id: Int, wipe: Bool, range: Range<Int>)] = []
        for span in spans { if let cover = span.look.cover { if let last = list.last, last.range.upperBound == span.at, last.wipe == (cover == "wipe") { list[list.count - 1].range = last.range.lowerBound..<span.end } else { list.append((span.at, cover == "wipe", span.at..<span.end)) } } }
        return list
    }
    func closed(_ spans: [TextSpan], _ key: String) -> Bool { Self.groups(spans).contains { opened[key + "#\($0.id)"] == nil } }
    func openAll(_ spans: [TextSpan], _ key: String) { for group in Self.groups(spans) { open(key + "#\(group.id)") } }
}

private struct RichMark: TextAttribute { let effect: String?; let group: Int?; let wipe: Bool; let glow: Color }

/// Words with looks, effects and hidden parts. Everything that moves is drawn; the text itself is laid out only once.
struct RichWords: View {
    let text: String
    let spans: [TextSpan]
    /// Names the message, so that opened words stay open while scrolling.
    let key: String
    let ink: Color
    /// The bubble behind it, so that every colour stays readable.
    var ground: Color?
    var links: [(NSRange, URL)] = []
    var moving = true
    var touch = true
    static let fade = 0.55
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorScheme) private var scheme
    @State private var coordinate = UUID()
    private var store: RichOpen { .shared }

    var body: some View {
        let tidy = ChatSpans.tidy(spans, length: text.utf16.count), groups = RichOpen.groups(tidy)
        let closed = groups.filter { store.opened[key + "#\($0.id)"] == nil }
        let fading = groups.contains { store.opened[key + "#\($0.id)"].map { Date.now.timeIntervalSince($0) < Self.fade } ?? false }
        let lively = moving && !calm && (fading || !closed.isEmpty || tidy.contains { $0.look.effect != nil })
        let words = build(tidy, groups)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !lively && !fading)) { line in
            words.textRenderer(RichRenderer(time: calm || !moving ? 0 : line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600), still: calm || !moving, ink: ink, open: progress(groups, at: line.date), rubbed: rubs(closed)))
        }
        .coordinateSpace(.named(coordinate))
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in if touch, !closed.isEmpty { GeometryReader { space in hands(spots(layouts, space)) } } }
        .accessibilityElement(children: closed.isEmpty ? .combine : .ignore).accessibilityLabel(closed.isEmpty ? text : ChatSpans.covered(text, tidy).replacingOccurrences(of: "▒▒▒", with: "versteckt")).accessibilityActions { if !closed.isEmpty { Button("Verstecktes zeigen") { store.openAll(tidy, key) } } }
    }
    private func progress(_ groups: [(id: Int, wipe: Bool, range: Range<Int>)], at now: Date) -> [Int: Double] {
        var result: [Int: Double] = [:]
        for group in groups { result[group.id] = store.opened[key + "#\(group.id)"].map { min(1, max(0, now.timeIntervalSince($0) / Self.fade)) } ?? 0 }
        return result
    }
    private func rubs(_ groups: [(id: Int, wipe: Bool, range: Range<Int>)]) -> [Int: [CGPoint]] {
        var result: [Int: [CGPoint]] = [:]; for group in groups where group.wipe { result[group.id] = store.rubbed[key + "#\(group.id)"] }; return result
    }

    /// One text out of pieces. Each piece tells the renderer what it is.
    private func build(_ spans: [TextSpan], _ groups: [(id: Int, wipe: Bool, range: Range<Int>)]) -> Text {
        let whole = text as NSString, size = UIFont.preferredFont(forTextStyle: .body).pointSize
        var cuts = Set([0, whole.length]); for span in spans { cuts.insert(span.at); cuts.insert(span.end) }; for (range, _) in links { cuts.insert(range.location); cuts.insert(range.location + range.length) }
        // Never through the middle of an emoji, whatever numbers came along.
        let edges = Set(cuts.map { $0 >= whole.length ? whole.length : whole.rangeOfComposedCharacterSequence(at: $0).location }).sorted()
        let under = ground.map { ground -> UIColor in var place = EnvironmentValues(); place.colorScheme = scheme; let c = ground.resolve(in: place); return UIColor(red: CGFloat(c.red), green: CGFloat(c.green), blue: CGFloat(c.blue), alpha: 1) }
        var line = LocalizedStringKey.StringInterpolation(literalCapacity: 0, interpolationCount: edges.count)
        for (from, to) in zip(edges, edges.dropFirst()) {
            let part = whole.substring(with: NSRange(location: from, length: to - from)), look = ChatSpans.look(at: from, in: spans), shades = RichStyle.colors(look, letters: part.count, on: under)
            var piece = AttributedString(part)
            if !look.plain { piece.font = Font(RichStyle.font(look, size: size) as CTFont) }
            if look.underline == true { piece.underlineStyle = .single }
            if look.strike == true { piece.strikethroughStyle = .single }
            if shades.count == 1 { piece.foregroundColor = Color(uiColor: shades[0]) }
            else if !shades.isEmpty { var place = piece.startIndex; for shade in shades where place < piece.endIndex { let next = piece.index(afterCharacter: place); piece[place..<next].foregroundColor = Color(uiColor: shade); place = next } }
            let group = groups.first { $0.range.contains(from) }
            if let link = links.first(where: { $0.0.location <= from && from < $0.0.location + $0.0.length })?.1, group.map({ store.opened[key + "#\($0.id)"] != nil }) ?? true { piece.link = link; piece.underlineStyle = .single }
            let text = Text(piece)
            line.appendInterpolation(look.effect == nil && group == nil ? text : text.customAttribute(RichMark(effect: look.effect, group: group?.id, wipe: group?.wipe == true, glow: shades.first.map(Color.init(uiColor:)) ?? ink)))
        }
        return Text(LocalizedStringKey(stringInterpolation: line))
    }

    // MARK: Opening

    private struct Spot: Identifiable { let id: Int; let group: Int; let wipe: Bool; let frame: CGRect }
    private func spots(_ layouts: Text.LayoutKey.Value, _ space: GeometryProxy) -> [Spot] {
        var list: [Spot] = []
        for anchored in layouts { let origin = space[anchored.origin]; for line in anchored.layout { for run in line { if let mark = run[RichMark.self], let group = mark.group, store.opened[key + "#\(group)"] == nil { list.append(Spot(id: list.count, group: group, wipe: mark.wipe, frame: run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y))) } } } }
        return list
    }
    private func hands(_ spots: [Spot]) -> some View {
        ForEach(spots) { spot in
            let area = Color.clear.contentShape(Rectangle()).frame(width: max(24, spot.frame.width + 6), height: max(24, spot.frame.height)).position(x: spot.frame.midX, y: spot.frame.midY)
            #if os(iOS)
            if spot.wipe { area.highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(coordinate)).onChanged { rub($0.location, spot.group, spots) }).onTapGesture(coordinateSpace: .named(coordinate)) { rub($0, spot.group, spots) } }
            else { area.onTapGesture { reveal(spot.group) } }
            #else
            area.onTapGesture { reveal(spot.group) }
            #endif
        }
    }
    private func reveal(_ group: Int) { RichHand.tap(); store.open(key + "#\(group)") }
    /// The finger takes the foil away. When most of it is gone the rest follows by itself.
    private func rub(_ point: CGPoint, _ group: Int, _ spots: [Spot]) {
        let name = key + "#\(group)"; var points = store.rubbed[name] ?? []
        guard store.opened[name] == nil, points.last.map({ hypot($0.x - point.x, $0.y - point.y) > 4 }) ?? true else { return }
        // A quick finger leaves gaps between its touches.
        if let last = points.last, hypot(last.x - point.x, last.y - point.y) < 90 { let steps = Int(hypot(last.x - point.x, last.y - point.y) / 9); if steps > 1 { for step in 1..<steps { let part = CGFloat(step) / CGFloat(steps); points.append(CGPoint(x: last.x + (point.x - last.x) * part, y: last.y + (point.y - last.y) * part)) } } }
        points.append(point); store.rubbed[name] = Array(points.suffix(600)); if points.count % 3 == 0 { RichHand.rub() }
        var all = 0, free = 0
        for spot in spots where spot.group == group { var x = spot.frame.minX + 4; while x < spot.frame.maxX { all += 1; if points.contains(where: { abs($0.x - x) < RichRenderer.finger && abs($0.y - spot.frame.midY) < RichRenderer.finger }) { free += 1 }; x += 8 } }
        if all > 0, Double(free) > Double(all) * 0.72 { reveal(group) }
    }
}

@MainActor private enum RichHand {
    #if os(iOS)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static var on: Bool { UserDefaults.standard.bool(forKey: "rjlove.vibration") }
    static func tap() { if on { soft.impactOccurred(intensity: 0.8) } }
    static func rub() { if on { soft.impactOccurred(intensity: 0.3) } }
    #else
    static func tap() {}
    static func rub() {}
    #endif
}

private struct RichRenderer: TextRenderer {
    static let finger: CGFloat = 15
    let time: Double
    let still: Bool
    let ink: Color
    let open: [Int: Double]
    let rubbed: [Int: [CGPoint]]
    /// Room for letters that jump. Never to the sides: that made the lines wider than the bubble.
    var displayPadding: EdgeInsets { EdgeInsets(top: 10, leading: 0, bottom: 8, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var letter = 0
        for line in layout {
            for run in line {
                guard let mark = run[RichMark.self] else { context.draw(run); continue }
                let part = mark.group.map { open[$0] ?? 0 } ?? 1, box = run.typographicBounds.rect
                if part >= 1 { letters(run, mark, &letter, context) }
                else if mark.wipe {
                    letters(run, mark, &letter, context)
                    foil(box, points: rubbed[mark.group ?? 0] ?? [], opacity: 1 - part, context)
                } else {
                    if part > 0 { var soft = context; soft.opacity = part; soft.addFilter(.blur(radius: 6 * (1 - part))); letters(run, mark, &letter, soft) }
                    dust(box, opacity: 1 - part, context)
                }
            }
        }
    }
    private func letters(_ run: Text.Layout.Run, _ mark: RichMark, _ count: inout Int, _ context: GraphicsContext) {
        guard let effect = mark.effect, !still else { context.draw(run); return }
        let box = run.typographicBounds.rect, t = time
        switch effect {
        case "pulse":
            // Two beats and a pause, like a heart.
            let beat = t.truncatingRemainder(dividingBy: 1.1), strength = exp(-pow((beat - 0.12) / 0.07, 2)) + 0.6 * exp(-pow((beat - 0.38) / 0.08, 2))
            var c = context; turn(&c, box, scale: 1 + 0.13 * strength, angle: 0); c.draw(run)
        case "glow":
            var c = context; c.addFilter(.shadow(color: mark.glow.opacity(0.55 + 0.4 * sin(t * 2.6)), radius: 5 + 3 * sin(t * 2.6))); c.draw(run); c.draw(run)
        case "sparkle":
            context.draw(run)
            for index in 0..<max(3, min(12, Int(box.width / 14))) {
                let life = (t * 0.9 + noise(index * 7)).truncatingRemainder(dividingBy: 1), round = Int(t * 0.9 + noise(index * 7))
                let place = CGPoint(x: box.minX + box.width * noise(index * 31 + round * 17), y: box.minY + box.height * noise(index * 13 + round * 29))
                star(place, size: 5.5 * sin(life * .pi), context, mark.glow)
            }
        default:
            for slice in run {
                let place = Double(count), frame = slice.typographicBounds.rect; count += 1
                var c = context
                switch effect {
                case "shake": c.translateBy(x: sin(t * 41 + place * 5) * 1.2, y: cos(t * 47 + place * 3) * 1.3)
                case "wave": c.translateBy(x: 0, y: sin(t * 5 - place * 0.55) * 3.2)
                case "bounce": c.translateBy(x: 0, y: -abs(sin(t * 4.2 - place * 0.4)) * 6 + 1.5)
                case "dance": turn(&c, frame, scale: 1, angle: sin(t * 6 + place * 1.3) * 0.24)
                case "rainbow": c.addFilter(.hueRotation(.degrees((t * 110).truncatingRemainder(dividingBy: 360))))
                default: break
                }
                c.draw(slice)
            }
        }
    }
    private func turn(_ c: inout GraphicsContext, _ box: CGRect, scale: Double, angle: Double) { c.translateBy(x: box.midX, y: box.midY); c.scaleBy(x: scale, y: scale); c.rotate(by: .radians(angle)); c.translateBy(x: -box.midX, y: -box.midY) }
    private func noise(_ seed: Int) -> Double { let value = sin(Double(seed % 9973) * 12.9898) * 43758.5453; return value - floor(value) }
    private func star(_ place: CGPoint, size: Double, _ c: GraphicsContext, _ color: Color) {
        var path = Path(); let thin = size * 0.22
        for corner in 0..<8 { let angle = Double(corner) * .pi / 4, length = corner % 2 == 0 ? size : thin, point = CGPoint(x: place.x + cos(angle) * length, y: place.y + sin(angle) * length); if corner == 0 { path.move(to: point) } else { path.addLine(to: point) } }
        path.closeSubpath(); c.fill(path, with: .color(color)); c.fill(path, with: .color(.white.opacity(0.55)))
    }
    private func dust(_ box: CGRect, opacity: Double, _ context: GraphicsContext) {
        var c = context; c.opacity = opacity
        let plate = Path(roundedRect: box.insetBy(dx: 0, dy: 1), cornerRadius: 5)
        c.clip(to: plate); c.fill(plate, with: .color(ink.opacity(0.13)))
        var paths = Array(repeating: Path(), count: 5)
        for index in 0..<Int(min(420, max(12, box.width * box.height / 17))) {
            let x = box.minX + box.width * noise(index * 3 + 1) + sin(time * 1.4 + Double(index)) * 2, y = box.minY + 2 + (box.height - 4) * noise(index * 5 + 2) + cos(time * 1.2 + Double(index)) * 2
            let d = 0.9 + 1.1 * abs(sin(time * 1.8 + Double(index) * 1.7))
            paths[index % 5].addEllipse(in: CGRect(x: x, y: y, width: d, height: d))
        }
        for (index, path) in paths.enumerated() { c.fill(path, with: .color(ink.opacity(0.4 + 0.6 * abs(sin(time * 1.5 + Double(index)))))) }
    }
    private func foil(_ box: CGRect, points: [CGPoint], opacity: Double, _ context: GraphicsContext) {
        context.drawLayer { c in
            c.opacity = opacity
            let area = box.insetBy(dx: -2, dy: 0), shape = Path(roundedRect: area, cornerRadius: 6)
            c.fill(shape, with: .linearGradient(Gradient(colors: [Color(red: 0.72, green: 0.74, blue: 0.80), Color(red: 0.90, green: 0.91, blue: 0.95), Color(red: 0.66, green: 0.68, blue: 0.76)]), startPoint: area.origin, endPoint: CGPoint(x: area.maxX, y: area.maxY)))
            let shine = area.minX - 40 + (area.width + 80) * (time * 0.35).truncatingRemainder(dividingBy: 1)
            c.fill(shape, with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.85), .white.opacity(0)]), startPoint: CGPoint(x: shine - 24, y: area.minY), endPoint: CGPoint(x: shine + 24, y: area.maxY)))
            c.blendMode = .destinationOut
            var free = Path(); for point in points { free.addEllipse(in: CGRect(x: point.x - Self.finger, y: point.y - Self.finger, width: Self.finger * 2, height: Self.finger * 2)) }
            c.fill(free, with: .color(.black))
        }
    }
}
