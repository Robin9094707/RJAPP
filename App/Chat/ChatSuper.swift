import SwiftUI

/// A big reaction that fills the whole screen. What happens depends on the emoji.
struct ChatSuperEffect: View {
    let emoji: String
    let caption: String
    let finished: () -> Void
    static let seconds = 4.4
    enum Mood {
        case love, laugh, tears, fire, party, wow
        init(_ emoji: String) {
            let plain = emoji.replacingOccurrences(of: "\u{FE0F}", with: "")
            func has(_ list: [String]) -> Bool { list.contains { plain.hasPrefix($0) } }
            if has(["❤", "🩷", "🧡", "💛", "💚", "💙", "🩵", "💜", "🤎", "🖤", "🤍", "💕", "💖", "💗", "💘", "💞", "💓", "💝", "😍", "🥰", "😘", "😚", "😻", "💋", "🫶", "🌹", "🥹"]) { self = .love }
            else if has(["😂", "🤣", "😆", "😹", "😄", "😁", "😜", "🤪", "💩", "🤡", "👻"]) { self = .laugh }
            else if has(["😢", "😭", "🥺", "😿", "💔", "👎", "😔", "😞"]) { self = .tears }
            else if has(["🔥", "💥", "🤯", "😡", "🤬", "😈", "🥵", "🌶", "‼", "❗"]) { self = .fire }
            else if has(["🎉", "🥳", "🎊", "👏", "🙌", "👍", "💯", "🏆", "🎂", "🎁", "✨", "🌟", "⭐", "🤩", "💪"]) { self = .party }
            else { self = .wow }
        }
        var colors: [Color] {
            switch self {
            case .love: [0xFF2D6F, 0xFF8FB8].map(Color.init(chatRGB:)); case .laugh: [0xFFC31F, 0xFF8A1F].map(Color.init(chatRGB:)); case .tears: [0x3A8DFF, 0x8FD0FF].map(Color.init(chatRGB:))
            case .fire: [0xFF4A12, 0xFFB52E].map(Color.init(chatRGB:)); case .party: [0xA45CFF, 0xFF3B8D].map(Color.init(chatRGB:)); case .wow: [0x5B6CF0, 0x22C8D6].map(Color.init(chatRGB:))
            }
        }
    }
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var calm
    private var mood: Mood { Mood(emoji) }
    var body: some View {
        TimelineView(.animation) { line in
            let t = line.date.timeIntervalSince(start)
            Canvas { context, size in if calm { still(&context, size, t) } else { draw(&context, size, t) } }
                .overlay(alignment: .bottom) {
                    if !caption.isEmpty { Text(caption).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 11).background(.thickMaterial, in: Capsule()).padding(.horizontal, 34).padding(.bottom, 150).opacity(min(1, max(0, (t - 0.5) / 0.3)) * out(t)) }
                }
        }
        .allowsHitTesting(false).ignoresSafeArea().accessibilityElement(children: .ignore).accessibilityLabel("Super-Reaktion \(emoji). \(caption)")
        .task {
            if !calm { Task { try? await Task.sleep(for: .seconds(0.24)); for power in [UIImpactFeedbackGenerator.FeedbackStyle.heavy, .medium, .heavy, .medium, .light] { Haptics.impact(power); try? await Task.sleep(for: .seconds(0.13)) } } }
            try? await Task.sleep(for: .seconds(calm ? 2.2 : Self.seconds)); if !Task.isCancelled { finished() }
        }
    }
    private func out(_ t: Double) -> Double { max(0, min(1, ((calm ? 2.2 : Self.seconds) - t) / 0.6)) }
    /// The same "random" number for the same particle in every frame.
    private func r(_ i: Int, _ k: Int) -> Double { let v = sin(Double(i) * 12.9898 + Double(k) * 78.233 + 4.1) * 43758.5453; return v - floor(v) }

    private func still(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        c.opacity = min(1, t / 0.3) * out(t); c.draw(Text(emoji).font(.system(size: 170)), at: CGPoint(x: s.width / 2, y: s.height * 0.42))
    }
    private func draw(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = Double(s.width), h = Double(s.height), middle = CGPoint(x: w / 2, y: h * 0.42), hit = 0.24, after = max(0, t - hit)
        let face = c.resolve(Text(emoji).font(.system(size: 100)))
        func put(_ x: Double, _ y: Double, size: Double, turn: Double = 0, opacity: Double = 1, _ what: GraphicsContext.ResolvedText? = nil) {
            guard opacity > 0.01, size > 1, x > -size, x < w + size, y > -size, y < h + size else { return }
            var p = c; p.opacity = opacity; p.translateBy(x: x, y: y); p.rotate(by: .radians(turn)); p.scaleBy(x: size / 100, y: size / 100); p.draw(what ?? face, at: .zero)
        }
        let colors = mood.colors
        // The impact: everything glows, two waves run outwards.
        if after > 0 {
            var glow = c; glow.opacity = (0.34 + 0.4 * exp(-after * 5)) * out(t)
            glow.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .radialGradient(Gradient(colors: [colors[1], colors[0].opacity(0.75), colors[0].opacity(0.1)]), center: middle, startRadius: 0, endRadius: h * 0.75))
            for k in 0..<3 {
                let q = (after - Double(k) * 0.16) / 0.95; guard q > 0, q < 1 else { continue }
                let radius = 40 + (1 - pow(1 - q, 3)) * h * 0.62
                c.stroke(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)), with: .color((k == 1 ? Color.white : colors[k == 0 ? 1 : 0]).opacity((1 - q) * 0.85)), lineWidth: 3 + (1 - q) * 20)
            }
        }
        // The emoji bursts into many small ones that fall.
        for i in 0..<46 where after > 0 {
            let angle = Double(i) / 46 * .pi * 2 + r(i, 1) * 0.5, speed = 260 + r(i, 2) * 620, drag = 1 - exp(-after * 2.1)
            put(middle.x + cos(angle) * speed * drag / 1.5, middle.y + sin(angle) * speed * drag / 1.5 + 150 * after * after, size: 22 + r(i, 3) * 40, turn: after * (r(i, 4) - 0.5) * 9, opacity: min(1, max(0, 2.3 - after)))
        }
        switch mood {
        case .love:
            for i in 0..<34 {
                let age = after - 0.35 - r(i, 0) * 1.7; guard age > 0 else { continue }
                put(w * r(i, 1) + sin(age * 2.6 + r(i, 2) * 6) * 26, h + 50 - age * (h * 0.34 + r(i, 3) * h * 0.3), size: 26 + r(i, 4) * 58, turn: sin(age * 2 + Double(i)) * 0.3, opacity: out(t))
            }
        case .laugh:
            // Falls down, bounces off the floor and rolls away.
            for i in 0..<20 {
                let age = after - 0.2 - r(i, 0) * 1.1; guard age > 0 else { continue }
                let size = 44 + r(i, 4) * 52, floor = h - size * 0.55 - 20, first = 0.62, y: Double
                if age < first { y = -size + (floor + size) * pow(age / first, 2) } else { let k = age - first, beat = 0.52, n = Foundation.floor(k / beat), q = k / beat - n; y = floor - h * 0.3 * pow(0.5, n) * 4 * q * (1 - q) }
                put(w * r(i, 1) + (r(i, 2) - 0.5) * 130 * age, y, size: size, turn: (r(i, 3) - 0.5) * 7 * age, opacity: out(t))
            }
        case .tears:
            let drop = c.resolve(Text("💧").font(.system(size: 100)))
            for i in 0..<70 { let age = after - r(i, 0) * 2.6; guard age > 0 else { continue }; put(w * r(i, 1), -40 + age * h * (0.75 + r(i, 2) * 0.5), size: 14 + r(i, 3) * 22, opacity: 0.85 * out(t), drop) }
        case .fire:
            for i in 0..<90 {
                let life = 0.9 + r(i, 1) * 0.8, age = (after + r(i, 0) * life).truncatingRemainder(dividingBy: life), q = age / life; guard after > 0.1 else { continue }
                let x = w * r(i, 2) + sin(age * 5 + Double(i)) * 16, y = h + 30 - q * h * (0.28 + 0.4 * r(i, 3)), radius = (1 - q) * (26 + r(i, 4) * 44)
                c.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius * 1.3, width: radius * 2, height: radius * 2.6)), with: .radialGradient(Gradient(colors: [Color(chatRGB: 0xFFE27A).opacity(0.9 * (1 - q) * out(t)), Color(chatRGB: 0xFF5A1F).opacity(0.55 * (1 - q) * out(t)), .clear]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: max(1, radius * 1.2)))
            }
        case .party:
            let paper: [Color] = [0xFF3B6B, 0xFFB02E, 0x34C77B, 0x2F9BFF, 0xA45CFF, 0xFFD84D].map(Color.init(chatRGB:))
            for i in 0..<150 {
                let left = i.isMultiple(of: 2), age = after - 0.1 - Double(i % 3) * 0.45; guard age > 0 else { continue }
                let drag = 1 - exp(-age * 1.7), x = (left ? -10 : w + 10) + (left ? 1 : -1) * (120 + r(i, 1) * w * 1.05) * drag, y = h * 0.86 - (h * 0.45 + r(i, 2) * h * 0.6) * drag + 95 * age * age
                var p = c; p.opacity = out(t); p.translateBy(x: x, y: y); p.rotate(by: .radians(age * (3 + r(i, 3) * 6))); p.scaleBy(x: 1, y: cos(age * (5 + r(i, 4) * 7)))
                p.fill(Path(roundedRect: CGRect(x: -5, y: -7.5, width: 10, height: 15), cornerRadius: 2), with: .color(paper[i % 6]))
            }
        case .wow:
            for i in 0..<14 where after > 0.15 {
                let q = min(1, (after - 0.15) / 0.7), angle = Double(i) / 14 * .pi * 2 + after * 1.5, radius = (1 - pow(1 - q, 3)) * min(w, h) * (i.isMultiple(of: 2) ? 0.4 : 0.3)
                put(middle.x + cos(angle) * radius, middle.y + sin(angle) * radius, size: 42 + 10 * sin(after * 6 + Double(i)), turn: angle + .pi / 2, opacity: out(t))
            }
        }
        // The big one in front of it all: flies in, bounces, breathes and jumps off the glass at the end.
        let scale: Double, turn: Double
        if t < hit { scale = 5 - 4.3 * pow(t / hit, 2); turn = -0.5 * (1 - t / hit) }
        else { scale = 1 - 0.42 * exp(-after * 5.5) * cos(after * 17) + 0.05 * sin(after * 7); turn = mood == .laugh ? sin(after * 15) * 0.2 * exp(-after * 0.5) : exp(-after * 3) * sin(after * 20) * 0.22 }
        let leaving = max(0, t - (Self.seconds - 0.6)) / 0.6
        put(middle.x, middle.y, size: min(w, 460) * 0.56 * max(0.1, scale) * (1 + leaving * 1.4), turn: turn, opacity: min(1, t / 0.1) * out(t))
    }
}

/// A reaction button: a tap reacts, holding it charges a big reaction.
struct SuperReactionButton: View {
    let emoji: String
    let chosen: Bool
    let tint: Color
    let big: Bool
    let tapped: () -> Void
    let held: () -> Void
    @State private var charging = false
    var body: some View {
        Button(action: tapped) {
            Text(emoji).font(.system(size: 27)).frame(width: 44, height: 44).background { if chosen { Circle().fill(tint) } }
                .scaleEffect(charging ? 1.45 : 1).offset(y: charging ? -7 : 0).animation(charging ? .easeIn(duration: 0.26) : .spring(duration: 0.3, bounce: 0.4), value: charging)
        }
        .buttonStyle(.lovePress)
        .modifier(Hold(active: big, charging: $charging, held: held))
        .accessibilityLabel("Mit \(emoji) reagieren").accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityAction(named: "Super-Reaktion") { if big { held() } else { tapped() } }
    }
    private struct Hold: ViewModifier {
        let active: Bool
        @Binding var charging: Bool
        let held: () -> Void
        // The UIKit recogniser: a SwiftUI long press loses against the button.
        func body(content: Content) -> some View { if active { content.gesture(ChatHold(pressing: { charging = $0 }) { Haptics.impact(.heavy); held() }) } else { content } }
    }
}

/// The conversation with nothing but the pinned messages.
struct ChatPinnedList: View {
    let store: ChatStore
    let partner: String
    let actions: ChatActions
    let jump: (String) -> Void
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(store.pinnedMessages) { message in
                    let mine = message.ownerID == store.me, quoted = store.answered(message)
                    VStack(alignment: mine ? .trailing : .leading, spacing: 5) {
                        ChatRowView(row: ChatRow(id: message.id, kind: .message, message: message), mine: mine, theme: store.theme, quoted: quoted, quotedMine: quoted?.ownerID == store.me, partner: partner, highlighted: false, actions: actions).equatable()
                        Button { jump(message.id) } label: {
                            HStack(spacing: 5) { Text((mine ? "Du" : partner) + " · " + message.date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute())); Text("Im Chat zeigen").fontWeight(.semibold).foregroundStyle(store.theme.tint) }
                                .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 5).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Im Chat zeigen")
                    }.frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }.padding(.horizontal, 16).padding(.vertical, 12).animation(.spring(duration: 0.35), value: store.pinnedMessages.map(\.id))
        }
        .defaultScrollAnchor(.top).scrollEdgeEffectStyle(.soft, for: .all)
        .overlay { if store.pinnedMessages.isEmpty { ContentUnavailableView("Nichts angeheftet", systemImage: "pin", description: Text("Halte eine Nachricht gedrückt und wähle „Anheften“.")) } }
        .task(id: store.pinned) { await store.loadPinned() }
        .accessibilityIdentifier("chat-pinned-list")
    }
}
