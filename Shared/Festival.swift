import SwiftUI

/// The feasts of the year. Everything is calculated on the device, so it also works without a connection.
enum Festival: String, CaseIterable {
    case newYearsEve, newYear, carnival, easter, halloween, christmas, birthday

    /// Which feast is near: a few days before, on the day and one day after.
    static func current(_ now: Date = .now) -> Festival? {
        let calendar = Calendar(identifier: .gregorian), today = calendar.startOfDay(for: now), year = calendar.component(.year, from: now)
        func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast }
        func between(_ start: Date, _ end: Date) -> Bool { today >= start && today <= end }
        func shifted(_ date: Date, _ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
        let easter = Self.easter(year)
        if between(day(1, 1), day(1, 2)) { return .newYear }
        if between(day(12, 28), day(12, 31)) { return .newYearsEve }
        if between(day(12, 20), day(12, 27)) { return .christmas }
        if between(day(10, 27), day(11, 1)) { return .halloween }
        if between(shifted(easter, -4), shifted(easter, 2)) { return .easter }
        // From the Thursday before Rose Monday until Ash Wednesday, and a little before.
        if between(shifted(easter, -54), shifted(easter, -46)) { return .carnival }
        return nil
    }
    /// The day itself, when the greeting counts and not the anticipation.
    static func onTheDay(_ now: Date = .now) -> Bool {
        let calendar = Calendar(identifier: .gregorian), parts = calendar.dateComponents([.month, .day], from: now), today = calendar.startOfDay(for: now), easter = Self.easter(calendar.component(.year, from: now))
        func distance() -> Int { calendar.dateComponents([.day], from: easter, to: today).day ?? 99 }
        switch current(now) {
        case .christmas: return (24...26).contains(parts.day ?? 0)
        case .newYearsEve, .halloween: return parts.day == 31
        case .newYear: return parts.day == 1
        case .easter: return (0...1).contains(distance())
        case .carnival: return (-52 ... -47).contains(distance())
        default: return false
        }
    }
    /// Gregorian Easter Sunday (Meeus, Jones, Butcher).
    static func easter(_ year: Int) -> Date {
        let a = year % 19, b = year / 100, c = year % 100, d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30, i = c / 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) / 451
        let sum = h + l - 7 * m + 114
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: sum / 31, day: sum % 31 + 1)) ?? .distantPast
    }

    func greeting(onTheDay: Bool) -> String {
        switch self {
        case .newYearsEve: onTheDay ? "Guten Rutsch, ihr zwei!" : "Bald ist Silvester"
        case .newYear: "Frohes neues Jahr!"
        case .carnival: onTheDay ? "Alaaf und Helau!" : "Bald ist Karneval"
        case .easter: onTheDay ? "Frohe Ostern!" : "Schöne Ostertage"
        case .halloween: onTheDay ? "Happy Halloween!" : "Bald wird es gruselig"
        case .christmas: onTheDay ? "Frohe Weihnachten!" : "Schöne Weihnachtszeit"
        case .birthday: "Alles Gute zum Geburtstag!"
        }
    }
    /// Falls and rises through the picture.
    var pieces: [String] {
        switch self {
        case .newYearsEve, .newYear: ["✨", "🥂", "🍀", "🎆", "⭐️"]
        case .carnival: ["🎭", "🎉", "🎈", "🍬", "🤡"]
        case .easter: ["🥚", "🐣", "🌷", "🐰", "🌼"]
        case .halloween: ["🎃", "👻", "🦇", "🕸️", "🍬"]
        case .christmas: ["❄️", "❄️", "🎄", "⭐️", "🎁"]
        case .birthday: ["🎈", "🎂", "🎁", "🎉", "💗"]
        }
    }
    /// The one sign that names the feast at a glance.
    var emblem: String { switch self { case .newYearsEve: "🎆"; case .newYear: "🎇"; case .carnival: "🎭"; case .easter: "🐰"; case .halloween: "🎃"; case .christmas: "🎄"; case .birthday: "🎂" } }
    var tints: [Color] {
        switch self {
        case .newYearsEve, .newYear: [Self.rgb(0xFFD36B), Self.rgb(0xFF6FA8), Self.rgb(0x6FB8FF), Self.rgb(0xB58CFF)]
        case .carnival: [Self.rgb(0xFF4D6D), Self.rgb(0xFFC93C), Self.rgb(0x2EC4B6), Self.rgb(0x5B8DEF)]
        case .easter: [Self.rgb(0xFFB3C7), Self.rgb(0xFFE28A), Self.rgb(0xA8E6A3), Self.rgb(0xA9D3FF)]
        case .halloween: [Self.rgb(0xFF8A1F), Self.rgb(0x8E5BFF), Self.rgb(0x9BE15D)]
        case .christmas: [Self.rgb(0xFFFFFF), Self.rgb(0xE5383B), Self.rgb(0x2D9C5A), Self.rgb(0xFFD36B)]
        case .birthday: [Self.rgb(0xFF6FA8), Self.rgb(0xFFD36B), Self.rgb(0x7CD4FF), Self.rgb(0xB58CFF)]
        }
    }
    static func rgb(_ value: UInt32) -> Color { Color(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255) }
}

/// Repeatable chance: the same piece always flies the same way, whatever the frame rate.
private func chance(_ seed: Int, _ salt: Int) -> Double { let v = sin(Double(seed) * 12.9898 + Double(salt) * 78.233) * 43758.5453; return v - v.rounded(.down) }

/// The weather of the feast: snow, confetti, bats or sparks. It lets every touch through and fades away by itself.
struct FestivalWeather: View {
    let festival: Festival
    let start: Date
    var seconds: Double = 8
    var amount = 34
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: calm)) { line in
            let t = calm ? 2.5 : line.date.timeIntervalSince(start)
            Canvas(rendersAsynchronously: true) { context, size in draw(&context, size, t) }
                .opacity(calm ? 0.8 : min(1, t / 0.5) * min(1, max(0, (seconds - t) / 1.4)))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        if festival == .newYearsEve || festival == .newYear { FestivalSparks.draw(&c, size, t, tints: festival.tints, every: 1.1) }
        let rising = festival == .birthday || festival == .halloween, small = min(size.width / 393, 1.4)
        for i in 0..<amount {
            let pace = 0.09 + chance(i, 1) * 0.12, phase = (chance(i, 2) + t * pace).truncatingRemainder(dividingBy: 1), depth = 0.55 + chance(i, 3) * 0.65
            let y = (rising ? 1.1 - phase * 1.25 : phase * 1.25 - 0.12) * size.height, x = (chance(i, 4) + sin(t * (0.5 + chance(i, 5)) + Double(i)) * 0.035) * size.width
            var piece = c; piece.translateBy(x: x, y: y); piece.opacity = 0.35 + depth * 0.5
            piece.rotate(by: .degrees(sin(t * (0.8 + chance(i, 6)) + Double(i) * 2) * (festival == .christmas ? 60 : 22)))
            if festival == .christmas, i % 4 != 0 { let r = 2.2 * depth * small + 1; piece.addFilter(.blur(radius: depth < 0.8 ? 1.2 : 0)); piece.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)), with: .color(.white)); continue }
            if festival == .carnival || festival == .birthday, i % 3 != 0 {
                let w = 7 * depth * small, h = 11 * depth * small * abs(cos(t * 3 + Double(i)))
                piece.fill(Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: max(1.5, h)), cornerRadius: 1.5), with: .color(festival.tints[i % festival.tints.count])); continue
            }
            piece.draw(Text(festival.pieces[i % festival.pieces.count]).font(.system(size: (15 + depth * 15) * small)), at: .zero)
        }
    }
}

enum FestivalSparks {
    /// Rockets one after another: each rises, opens and lets its sparks sink.
    static func draw(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double, tints: [Color], every: Double, count: Int = 46) {
        let first = max(0, Int(t / every) - 3)
        for shot in first...max(first, Int(t / every)) {
            let age = t - Double(shot) * every; guard age > 0, age < 3.4 else { continue }
            let x = size.width * (0.14 + chance(shot, 11) * 0.72), top = size.height * (0.12 + chance(shot, 12) * 0.34), tint = tints[shot % tints.count], second = tints[(shot + 1) % tints.count]
            let rise = 0.7
            if age < rise {
                let p = age / rise, soft = 1 - pow(1 - p, 2), y = size.height * 1.02 + (top - size.height * 1.02) * soft
                var tail = Path(); tail.move(to: CGPoint(x: x, y: y)); tail.addLine(to: CGPoint(x: x + sin(age * 20) * 1.5, y: y + 46 * (1 - p) + 10))
                c.stroke(tail, with: .linearGradient(Gradient(colors: [.white, tint.opacity(0)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + 56)), style: StrokeStyle(lineWidth: 3, lineCap: .round)); continue
            }
            let b = age - rise, life = 2.6, fade = max(0, 1 - b / life), spread = min(size.width, size.height) * (0.24 + chance(shot, 13) * 0.16) * (1 - exp(-b * 2.6))
            if b < 0.18 { let r = spread * 1.5 + 30; c.fill(Path(ellipseIn: CGRect(x: x - r, y: top - r, width: r * 2, height: r * 2)), with: .radialGradient(Gradient(colors: [tint.opacity(0.55 * (1 - b / 0.18)), .clear]), center: CGPoint(x: x, y: top), startRadius: 0, endRadius: r)) }
            for i in 0..<count {
                let angle = Double(i) / Double(count) * .pi * 2, ring = i % 3 == 0 ? 0.55 : 1.0, far = spread * ring * (0.86 + chance(i + shot * 31, 14) * 0.28)
                let px = x + cos(angle) * far, py = top + sin(angle) * far + 30 * b * b, r = (i % 3 == 0 ? 1.7 : 2.4) * (0.4 + fade)
                let glitter = b > 1.2 ? 0.45 + 0.55 * sin(t * 26 + Double(i) * 3) : 1
                c.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)), with: .color((i % 3 == 0 ? second : tint).opacity(fade * glitter)))
            }
        }
    }
}

/// The scene for a great moment: New Year, a birthday or an arrival. It stays until somebody taps.
struct FestivalStage: View {
    enum Moment: Equatable { case newYear(Int), birthday(name: String, own: Bool, age: Int), arrived(name: String, toMe: Bool) }
    let moment: Moment
    var small = false
    /// The two pictures, given from outside because the iPhone and the watch keep them differently.
    var faces: [AnyView] = []
    let close: () -> Void
    @State private var start = Date.now
    @State private var ready = false
    @Environment(\.accessibilityReduceMotion) private var calm
    private var sky: [Color] {
        switch moment {
        case .newYear: [Festival.rgb(0x050719), Festival.rgb(0x1A1447), Festival.rgb(0x5A2A6E)]
        case .birthday: [Festival.rgb(0x3B1455), Festival.rgb(0xA82F74), Festival.rgb(0xFF9A76)]
        case .arrived: [Festival.rgb(0x2A1450), Festival.rgb(0xC23B74), Festival.rgb(0xFFB08A)]
        }
    }
    private var title: String {
        switch moment {
        case .newYear: "Frohes neues Jahr!"
        case .birthday(let name, let own, _): own ? "Alles Gute zum Geburtstag!" : "\(name) hat Geburtstag!"
        case .arrived(let name, let toMe): toMe ? "\(name) ist da!" : "\(name) ist angekommen!"
        }
    }
    private var detail: String {
        switch moment {
        case .newYear: "Auf alles, was ihr zusammen erlebt."
        case .birthday(_, let own, let age): own ? "Heute bist du dran: \(age) Jahre du." : "\(age) Jahre wunderbar. Zeit für ganz viel Liebe."
        case .arrived(_, let toMe): toMe ? "Lauf zur Tür. Gleich gibt es eine Umarmung." : "Alles gut. Der Weg ist geschafft."
        }
    }
    var body: some View {
        GeometryReader { area in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: calm)) { line in
                let t = calm ? 3.0 : max(0, line.date.timeIntervalSince(start))
                ZStack {
                    LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
                    Canvas { context, size in paint(&context, size, t) }
                    words(t, area.size)
                }
            }
        }
        .ignoresSafeArea().contentShape(Rectangle())
        // The first second belongs to the picture: a hasty tap while opening the app must not close it.
        .onTapGesture { if ready { close() } }
        .task { try? await Task.sleep(for: .seconds(1.6)); withAnimation(.easeOut(duration: 0.5)) { ready = true } }
        .accessibilityElement(children: .ignore).accessibilityLabel(title + " " + detail).accessibilityAddTraits(.isButton).accessibilityAction { close() }.accessibilityIdentifier("festival-stage")
    }
    private func pop(_ t: Double, _ from: Double) -> Double { let p = min(1, max(0, (t - from) / 0.6)); return p == 0 ? 0.001 : 1 + 2.2 * pow(p - 1, 3) + 1.2 * pow(p - 1, 2) }
    private func words(_ t: Double, _ size: CGSize) -> some View {
        let scale = small ? 0.5 : min(1.25, size.width / 393)
        return VStack(spacing: 14 * scale) {
            emblem(t, scale)
            Text(title).font(.system(size: (small ? 40 : 38) * scale, weight: .bold, design: .rounded)).multilineTextAlignment(.center).minimumScaleFactor(0.6).shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                .scaleEffect(pop(t, 0.7)).opacity(min(1, max(0, (t - 0.7) / 0.3)))
            Text(detail).font(.system(size: (small ? 24 : 18) * scale, weight: .medium, design: .rounded)).multilineTextAlignment(.center).opacity(0.92 * min(1, max(0, (t - 1.2) / 0.6)))
            if !small { Text("Tippen, um weiterzumachen").font(.footnote.weight(.semibold)).padding(.horizontal, 18).padding(.vertical, 11).background(.white.opacity(0.18), in: Capsule()).opacity(ready ? 1 : 0).padding(.top, 22) }
        }.foregroundStyle(.white).padding(.horizontal, small ? 8 : 26).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    @ViewBuilder private func emblem(_ t: Double, _ scale: Double) -> some View {
        switch moment {
        case .newYear(let year):
            Text(String(year)).font(.system(size: 104 * scale, weight: .black, design: .rounded)).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [Festival.rgb(0xFFF3C4), Festival.rgb(0xFFC94D), Festival.rgb(0xFF8FB8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Festival.rgb(0xFFC94D).opacity(0.7), radius: 18 + 8 * sin(t * 2)).scaleEffect(pop(t, 0.2)).fixedSize()
        case .birthday: Text("🎂").font(.system(size: 104 * scale)).scaleEffect(pop(t, 0.2)).rotationEffect(.degrees(sin(t * 2.2) * 4))
        case .arrived:
            // The two pictures find each other.
            let near = 1 - pow(1 - min(1, max(0, (t - 0.1) / 1.0)), 3), gap = (150 * (1 - near) + 34) * scale
            ZStack {
                if faces.count == 2 { faces[0].offset(x: -gap); faces[1].offset(x: gap) }
                Image(systemName: "heart.fill").font(.system(size: 40 * scale)).foregroundStyle(Festival.rgb(0xFF4D7E)).shadow(color: .white.opacity(0.8), radius: 6).scaleEffect(pop(t, 1.0) * (1 + 0.1 * max(0, sin(t * 5)))).offset(y: faces.isEmpty ? 0 : -46 * scale)
            }.frame(height: 110 * scale)
        }
    }
    private func paint(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<60 { let r = 0.6 + chance(i, 21) * 1.4; c.fill(Path(ellipseIn: CGRect(x: chance(i, 22) * size.width, y: chance(i, 23) * size.height * 0.7, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.25 + 0.4 * abs(sin(t * 0.9 + Double(i)))))) }
        switch moment {
        case .newYear: FestivalSparks.draw(&c, size, t + 0.5, tints: Festival.newYear.tints, every: 0.62, count: small ? 26 : 60)
        case .birthday: rain(&c, size, t, pieces: ["🎈", "🎁", "💗", "🎉"], rising: true)
        case .arrived: rain(&c, size, t, pieces: ["💗", "💞", "✨", "💕"], rising: true)
        }
    }
    private func rain(_ c: inout GraphicsContext, _ size: CGSize, _ t: Double, pieces: [String], rising: Bool) {
        let scale = small ? 0.55 : 1.0
        for i in 0..<(small ? 20 : 44) {
            let phase = (chance(i, 31) + t * (0.08 + chance(i, 32) * 0.12)).truncatingRemainder(dividingBy: 1)
            var piece = c; piece.translateBy(x: (chance(i, 33) + sin(t * 0.8 + Double(i)) * 0.04) * size.width, y: (1.1 - phase * 1.3) * size.height); piece.opacity = 0.85 * min(1, t / 0.8)
            piece.rotate(by: .degrees(sin(t + Double(i)) * 16)); piece.draw(Text(pieces[i % pieces.count]).font(.system(size: (18 + chance(i, 34) * 24) * scale)), at: .zero)
        }
    }
}
