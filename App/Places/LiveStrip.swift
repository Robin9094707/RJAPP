import Charts
import SwiftUI

struct PacePoint: Hashable { let at: Date, speed: Double }

/// The live view of the map: what somebody does right now, how fast, and how fast in the last minutes.
struct LiveStrip: View {
    let name: String
    let presence: PresencePayload?
    let live: Bool, arrived: Bool
    let since: Date
    /// What was measured before somebody began to watch.
    let seed: [PacePoint]
    let problem: String?
    let toggle: () -> Void
    @State private var seen: [PacePoint] = []
    @Environment(\.accessibilityReduceMotion) private var calm

    private var ride: PresencePayload.Ride? { presence?.ride }
    private var stamp: Date? { presence?.locationTimestamp?.rjDate }
    private var points: [PacePoint] {
        let first = seen.first?.at ?? .distantFuture, edge = Date.now.addingTimeInterval(-300)
        return (seed.filter { $0.at < first } + seen).filter { $0.at > edge }
    }
    private struct Doing { let words: String, symbol: String, tint: Color }
    private var doing: Doing {
        if let ride {
            let tint: Color = ride.vehicle == "bus" ? .teal : ride.vehicle == "tram" ? .green : ride.vehicle == "train" ? .indigo : LovePalette.blue
            let number = ride.line.map { " " + $0 } ?? ""
            return Doing(words: ride.standing == true ? "Steht kurz" : ride.vehicle == "bus" ? "Im Bus" + number : ride.vehicle == "tram" ? "In der Bahn" + number : ride.vehicle == "train" ? "Im Zug" + number : ride.vehicle == "unknown" ? "Unterwegs" : "Im Auto", symbol: ride.symbol, tint: tint)
        }
        switch presence?.motion {
        case "Zu Fuß": return Doing(words: "Geht zu Fuß", symbol: "figure.walk", tint: LovePalette.cyan)
        case "Laufen": return Doing(words: "Rennt gerade", symbol: "figure.run", tint: LovePalette.coral)
        case "Fahrrad": return Doing(words: "Fährt Rad", symbol: "bicycle", tint: LovePalette.violet)
        case "Stationär": return Doing(words: "Bewegt sich nicht", symbol: "figure.stand", tint: .gray)
        default: return Doing(words: (presence?.speed ?? 0) > 0.8 ? "In Bewegung" : "Ist da", symbol: "location.fill", tint: LovePalette.pink)
        }
    }
    var body: some View {
        Group { if live { running } else { start } }.animation(calm ? nil : .smooth(duration: 0.3), value: live)
            .onChange(of: presence?.locationTimestamp, initial: true) { _, _ in take() }
            .onChange(of: live) { _, on in if on { take() } else { seen = [] } }
    }
    private var start: some View {
        VStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.subheadline.weight(.bold))
                    Text("Live verfolgen").font(.subheadline.weight(.semibold))
                }.foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 44).background(LovePalette.pink.gradient, in: Capsule()).contentShape(Capsule())
            }.buttonStyle(.lovePress).accessibilityIdentifier("map-live")
            if let problem { Text(problem).font(.caption2).foregroundStyle(.orange).lineLimit(1) }
        }
    }
    private var running: some View {
        let doing = doing
        return TimelineView(.periodic(from: .now, by: 1)) { line in
            let age = stamp.map { line.date.timeIntervalSince($0) } ?? 999, lost = age > 45
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(lost ? "–" : "\(kmh)").font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText(value: Double(kmh))).animation(calm ? nil : .snappy(duration: 0.4), value: kmh)
                        Text("km/h").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }.lineLimit(1).fixedSize()
                    Label(lost && ride != nil ? "Kein Signal" : doing.words, systemImage: doing.symbol).font(.caption.weight(.semibold)).foregroundStyle(lost ? AnyShapeStyle(.secondary) : AnyShapeStyle(doing.tint)).lineLimit(1).labelIconToTitleSpacing(5).contentTransition(.opacity)
                }.frame(minWidth: 112, alignment: .leading)
                chart(doing.tint, now: line.date)
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 5) { LovePulseDot(color: arrived ? .green : .orange); Text(arrived ? "Live" : "Verbinde").font(.caption2.weight(.heavy)).foregroundStyle(arrived ? .green : .orange) }.accessibilityIdentifier("map-live-state")
                    Button(action: toggle) { Image(systemName: "stop.fill").font(.footnote.weight(.bold)).foregroundStyle(.white).frame(width: 40, height: 40).background(LovePalette.violet, in: Circle()).contentShape(Circle().inset(by: -4)) }.buttonStyle(.plain).accessibilityLabel("Live beenden").accessibilityIdentifier("map-live")
                }
            }
            .padding(.horizontal, 14).frame(height: 92).background(doing.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Live: \(name), \(doing.words), \(kmh) km/h")
    }
    private var kmh: Int { guard let speed = ride?.standing == true ? 0 : presence?.speed, speed > 0.5 else { return 0 }; return Int((speed * 3.6).rounded()) }
    @ViewBuilder private func chart(_ tint: Color, now: Date) -> some View {
        let points = points
        if points.count > 2 {
            Chart(points, id: \.at) { point in
                AreaMark(x: .value("Zeit", point.at), y: .value("km/h", point.speed * 3.6)).interpolationMethod(.monotone).foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.03)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Zeit", point.at), y: .value("km/h", point.speed * 3.6)).interpolationMethod(.monotone).lineStyle(.init(lineWidth: 2, lineCap: .round)).foregroundStyle(tint)
            }
            .chartXScale(domain: min(points[0].at, now.addingTimeInterval(-60))...now).chartYScale(domain: 0...max(10, (points.map(\.speed).max() ?? 1) * 3.6 * 1.1)).chartXAxis(.hidden).chartYAxis(.hidden)
            .frame(maxWidth: .infinity).frame(height: 52).accessibilityLabel("Tempo der letzten Minuten, höchstens \(Int(((points.map(\.speed).max() ?? 0) * 3.6).rounded())) km/h")
        } else { Spacer(minLength: 0) }
    }
    private func take() {
        guard live, let stamp, seen.last.map({ stamp > $0.at }) ?? true else { return }
        seen.append(PacePoint(at: stamp, speed: max(0, presence?.speed ?? 0)))
        if seen.count > 400 { seen.removeFirst(100) }
    }
}
