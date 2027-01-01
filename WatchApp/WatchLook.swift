import SwiftUI

/// The round picture of the other one, or the first letter.
struct WatchFace: View {
    var size: CGFloat = 34
    /// Not from the environment: a marker on a map does not get it, and the app would crash there.
    private var model: WatchModel { .shared }
    var body: some View {
        ZStack {
            if let picture = AvatarStore.shared.partner { Image(uiImage: picture).resizable().scaledToFill() }
            else { LovePalette.heart; Text(String(model.name.prefix(1)).uppercased()).font(.system(size: size * 0.46, weight: .bold, design: .rounded)).foregroundStyle(.white) }
        }.frame(width: size, height: size).clipShape(Circle())
            .overlay {
                if let nap = model.presence?.napping {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.42), Color(red: 0.42, green: 0.30, blue: 0.68)], startPoint: .top, endPoint: .bottom)).opacity(0.72)
                        Image(systemName: nap.kind == "rest" && nap.asleep != true ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
                    }.transition(.opacity)
                }
            }.accessibilityHidden(true)
    }
}

enum WatchBattery {
    static func tint(_ level: Int?, charging: Bool) -> Color { charging ? .green : (level ?? 100) <= 10 ? .red : (level ?? 100) <= 20 ? .orange : LovePalette.mint }
}
/// The battery of the other iPhone runs around the picture.
struct WatchRing: View {
    let level: Int?
    let charging: Bool
    var size: CGFloat = 78
    var body: some View {
        let tint = WatchBattery.tint(level, charging: charging)
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: 5)
            Circle().trim(from: 0, to: Double(level ?? 0) / 100).stroke(tint.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.spring(duration: 0.9), value: level)
            WatchFace(size: size - 15)
        }.frame(width: size, height: size)
    }
}

/// A row with a coloured symbol, on glass.
struct WatchTile<Trailing: View>: View {
    let title: String
    var detail: String?
    let symbol: String
    let tint: Color
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 32, height: 32).background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(3) }
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0); trailing
        }.padding(.vertical, 2).contentShape(Rectangle())
    }
}
extension WatchTile where Trailing == EmptyView {
    init(title: String, detail: String? = nil, symbol: String, tint: Color) { self.init(title: title, detail: detail, symbol: symbol, tint: tint) { EmptyView() } }
}

struct WatchBars: View {
    let values: [Double]
    let tint: Color
    var progress = 0.0
    var body: some View {
        Canvas { context, size in
            let count = values.isEmpty ? 0 : max(1, Int(size.width / 4)); guard count > 0 else { return }
            let step = size.width / CGFloat(count)
            for index in 0..<count {
                let value = values[index * values.count / count], height = max(2.5, size.height * min(1, value))
                let bar = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: max(1.5, step - 1.6), height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.2), with: .color(tint.opacity(Double(index) / Double(count) < progress ? 1 : 0.42)))
            }
        }.accessibilityHidden(true)
    }
}

/// Little things rise and fade: for a heart that was sent.
struct WatchHeartBurst: View {
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var over = false
    var body: some View {
        if !calm, !over {
            // Gone afterwards. It would otherwise be drawn on and on, without anything to see.
            TimelineView(.animation(minimumInterval: 1 / 30)) { line in
                Canvas { context, size in
                    let t = line.date.timeIntervalSince(start), heart = context.resolve(Text(Image(systemName: "heart.fill")).font(.system(size: 20)).foregroundStyle(LovePalette.pink))
                    for index in 0..<12 {
                        let a = Double(index), p = (t - a * 0.05) / 1.5; guard p > 0, p < 1 else { continue }
                        var copy = context; copy.opacity = 1 - p
                        copy.translateBy(x: size.width / 2 + sin(a * 2.4) * size.width * 0.42 * p + sin(p * 6 + a) * 5, y: size.height * (0.6 - p * (0.55 + 0.2 * sin(a))))
                        let scale = 0.5 + 0.35 * abs(sin(a * 5)); copy.scaleBy(x: scale, y: scale); copy.draw(heart, at: .zero)
                    }
                }
            }.allowsHitTesting(false).accessibilityHidden(true).task(id: start) { try? await Task.sleep(for: .seconds(max(0, 2.4 - Date.now.timeIntervalSince(start)))); if !Task.isCancelled { over = true } }
        }
    }
}

/// The effect of a message, small enough for the wrist.
struct WatchRain: View {
    let effect: String
    let start: Date
    /// Another picture than the usual one of this effect.
    var sign: String?
    static let signs: [String: String] = ["confetti": "🎉", "hearts": "❤️", "balloons": "🎈", "fireworks": "🎆", "stars": "⭐️", "kisses": "💋", "roses": "🌹", "snow": "❄️", "bubbles": "🫧", "butterflies": "🦋", "heartbeat": "💓", "together": "💞", "sunrise": "🌅", "aurora": "✨", "lasers": "✨", "echo": "✨", "spotlight": "✨"]
    var body: some View {
        if let sign = sign ?? Self.signs[effect] {
            let rising = ["balloons", "bubbles", "hearts", "butterflies"].contains(effect)
            TimelineView(.animation(minimumInterval: 1 / 30)) { line in
                Canvas { context, size in
                    let t = line.date.timeIntervalSince(start), picture = context.resolve(Text(sign).font(.system(size: 24)))
                    for index in 0..<22 {
                        let a = Double(index), p = (t - a * 0.09) / 2.4; guard p > 0, p < 1 else { continue }
                        var copy = context; copy.opacity = min(1, (1 - p) * 3)
                        let x = size.width * (0.5 + 0.48 * sin(a * 12.9)) + sin(p * 5 + a) * 8, y = size.height * (rising ? 1.1 - 1.3 * p : -0.1 + 1.25 * p)
                        copy.translateBy(x: x, y: y); copy.rotate(by: .degrees(sin(p * 6 + a) * 25)); copy.draw(picture, at: .zero)
                    }
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
