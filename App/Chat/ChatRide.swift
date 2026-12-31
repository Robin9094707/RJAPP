import SwiftUI

/// The sign of a ride with a hint of movement: it rocks by less than a point, and small lines pass behind it.
struct RideGlyph: View {
    let ride: PresencePayload.Ride
    var size: CGFloat = 11
    @Environment(\.resting) private var resting
    @Environment(\.accessibilityReduceMotion) private var calm
    private var still: Bool { calm || resting || ride.standing == true || ride.arrived != nil }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: still)) { line in
            let time = still ? 0 : line.date.timeIntervalSinceReferenceDate
            HStack(spacing: size * 0.16) {
                if ride.vehicle != "unknown" { wind(time).frame(width: size * 0.62, height: size * 0.8) }
                Image(systemName: ride.symbol).font(.system(size: size, weight: .bold)).offset(y: still ? 0 : sin(time * 9) * size * 0.045).rotationEffect(.degrees(still ? 0 : sin(time * 5.2) * 1.1))
            }
        }.accessibilityHidden(true)
    }
    /// Three lines at different heights, each fading out while it is left behind.
    private func wind(_ time: Double) -> some View {
        Canvas { context, area in
            guard !still else { return }
            for index in 0..<3 {
                let share = (time * (0.85 + Double(index) * 0.22) + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
                let length = area.width * 0.42, x = area.width - share * (area.width + length), y = area.height * (0.22 + 0.28 * Double(index))
                var path = Path(); path.move(to: CGPoint(x: max(0, x), y: y)); path.addLine(to: CGPoint(x: max(0, min(area.width, x + length)), y: y))
                context.opacity = 0.75 * sin(share * .pi)
                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: max(1, area.height * 0.13), lineCap: .round))
            }
        }
    }
}

/// Under the name in the chat while the other one is on the road: how long, how far, how fast, and the next stop of a bus or train.
struct ChatRideLine: View {
    let ride: PresencePayload.Ride
    private var tint: Color { ride.standing == true ? .orange : LovePalette.blue }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            HStack(spacing: 7) {
                Image(systemName: ride.standing == true ? "pause.fill" : "location.north.line.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(tint).contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 0) {
                    if let way = ride.way { Text(way).lineLimit(1) }
                    Text(ride.facts).monospacedDigit().foregroundStyle(ride.way == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)).contentTransition(.numericText()).lineLimit(1)
                }
            }.font(.caption2.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.accessibility1).padding(.horizontal, 11).padding(.vertical, 4).frame(maxWidth: 320).fixedSize(horizontal: true, vertical: true)
                .background(tint.opacity(0.13), in: Capsule())
        }
        .animation(.smooth(duration: 0.4), value: ride)
        .accessibilityElement(children: .combine).accessibilityIdentifier("chat-ride")
    }
}

/// How much of a voice message really came out of the speaker, told until the server knows it.
@MainActor enum VoiceEars {
    private static let key = "rjlove.voices-heard"
    static weak var app: AppState?
    private static var telling = false
    private static var parts: [String: Set<Int>] = [:]
    private static func pieces(_ duration: Double) -> Int { max(4, min(40, Int(duration * 4))) }
    /// Called while it plays. Jumping ahead does not count what was skipped.
    static func playing(_ asset: String, at position: Double, of duration: Double) {
        let count = pieces(duration); parts[asset, default: []].insert(min(count - 1, Int(position * Double(count))))
    }
    static func stopped(_ asset: String, of message: String, duration: Double, whole: Bool) {
        if whole { parts[asset, default: []].insert(pieces(duration) - 1) }
        guard let found = parts[asset], let app, app.features?.voiceHeardEnabled == true, let me = app.me?.id, let voice = ChatStore.shared.message(message), voice.ownerID != me else { return }
        let share = min(1, Double(found.count) / Double(pieces(duration)))
        guard share >= 0.04, share > voice.heard?[asset]?.share ?? 0 else { return }
        var list = waiting; list[message + "|" + asset] = max(share, list[message + "|" + asset] ?? 0); waiting = list; tell()
    }
    private static var waiting: [String: Double] { get { UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: key) } }
    static func tell() {
        guard !telling, let app, app.features?.voiceHeardEnabled == true, !waiting.isEmpty else { return }
        telling = true
        Task {
            defer { telling = false }
            for (name, share) in waiting {
                let two = name.split(separator: "|").map(String.init); guard two.count == 2 else { waiting[name] = nil; continue }
                do { _ = try await app.api.execute(try app.api.request(path: "/v1/chat/heard", method: "POST", body: JSONSerialization.data(withJSONObject: ["id": two[0], "asset_id": two[1], "share": share])), as: EmptyResponse.self) }
                catch APIClientError.server(let status, _) where [400, 403, 404].contains(status) {}
                catch { return }
                if waiting[name] == share { waiting[name] = nil }
            }
        }
    }
}
