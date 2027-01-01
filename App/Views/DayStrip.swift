import CoreLocation
import SwiftUI

/// Everything known about one day, sorted once, so that dragging only has to look things up.
struct DayStory {
    struct Stretch: Identifiable { let item: JourneyItem, from: Date, to: Date; var id: String { item.id } }
    struct Pace { let at: Date, speed: Double, spot: CLLocationCoordinate2D }
    let day: Date, end: Date
    private(set) var stretches: [Stretch] = []
    private(set) var paces: [String: [Pace]] = [:]
    var battery: [BatteryPoint] = []
    private(set) var top = 10.0

    init(day: Date, items: [JourneyItem]) {
        self.day = day; end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        for item in items {
            let (from, to): (Date, Date)
            switch item {
            case .visit(let visit): (from, to) = (visit.arrived, visit.open ? max(visit.departed, .now) : visit.departed)
            case .trip(let trip):
                (from, to) = (trip.started, trip.ended)
                paces[trip.id] = trip.track.compactMap { point in point.at.rjDate.map { Pace(at: $0, speed: point.speed ?? 0, spot: point.coordinate) } }
                top = max(top, trip.track.compactMap(\.speed).max() ?? 0)
            }
            if to > day, from < end { stretches.append(Stretch(item: item, from: max(from, day), to: min(to, end))) }
        }
    }
    func stretch(at date: Date) -> Stretch? { stretches.last { $0.from <= date && date <= $0.to } ?? stretches.last.flatMap { $0.from <= date && date.timeIntervalSince($0.to) < 120 ? $0 : nil } }
    func pace(_ trip: Trip, at date: Date) -> Pace? { paces[trip.id]?.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) } }
    func battery(at date: Date) -> BatteryPoint? { battery.last { $0.date <= date }.flatMap { date.timeIntervalSince($0.date) < 12 * 3600 ? $0 : nil } }
    func spot(at date: Date) -> CLLocationCoordinate2D? {
        switch stretch(at: date)?.item { case .visit(let visit): visit.coordinate; case .trip(let trip): pace(trip, at: date)?.spot ?? trip.start; case nil: nil }
    }
}

/// A whole day to pull past a fixed line: where somebody was, how they moved, where the traffic stood still, and the battery.
struct DayStrip: View {
    let story: DayStory
    let name: String
    /// The moment under the line, for the map above.
    let moved: (Date?) -> Void
    @State private var at = Date.now
    @State private var position = ScrollPosition(edge: .leading)
    @State private var ready = false
    private static let hour: CGFloat = 74, height: CGFloat = 176
    private var seconds: Double { story.end.timeIntervalSince(story.day) }
    private var wide: CGFloat { Self.hour * seconds / 3600 }
    private var last: Date { min(.now, story.end) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            GeometryReader { area in
                let half = area.size.width / 2
                ScrollView(.horizontal) {
                    StripDrawing(story: story, wide: wide).equatable().frame(width: wide, height: Self.height).padding(.horizontal, half)
                }
                .scrollIndicators(.hidden).scrollPosition($position)
                .onScrollGeometryChange(for: Int.self) { Int(($0.contentOffset.x + $0.contentInsets.leading) / wide * seconds / 60) } action: { _, minute in
                    guard ready else { return }
                    let next = min(last, max(story.day, story.day.addingTimeInterval(Double(minute) * 60)))
                    if next != at { at = next; moved(next) }
                }
                .onScrollPhaseChange { _, phase in if phase == .interacting { ready = true } }
                .overlay { Capsule().fill(LovePalette.pink).frame(width: 2.5).overlay(alignment: .top) { Circle().fill(LovePalette.pink).frame(width: 11, height: 11).offset(y: -5) }.padding(.bottom, 14).allowsHitTesting(false) }
                .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07), .init(color: .black, location: 0.93), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing) }
                .onAppear { jump() }
                .onChange(of: story.day) { _, _ in jump() }
            }.frame(height: Self.height)
            .sensoryFeedback(.selection, trigger: Calendar.current.component(.hour, from: at)) { _, _ in ready }
            legend
        }
        .loveCard().accessibilityElement(children: .contain).accessibilityIdentifier("day-strip")
    }
    private func jump() {
        at = last; ready = false
        position.scrollTo(x: wide * last.timeIntervalSince(story.day) / seconds)
    }
    private var head: some View {
        let here = story.stretch(at: at), battery = story.battery(at: at)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(JourneyText.time(at)).font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                HStack(spacing: 6) { if let here { Image(systemName: symbol(here)).foregroundStyle(tint(here)) }; Text(words(here)).lineLimit(1) }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let battery {
                HStack(spacing: 5) { if battery.charging { Image(systemName: "bolt.fill").foregroundStyle(.green) }; Text("\(battery.level) %").monospacedDigit() }.font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 11).padding(.vertical, 6).background((battery.charging ? Color.green : battery.level <= 20 ? .red : .gray).opacity(0.15), in: Capsule()).accessibilityLabel("Akku \(battery.level) Prozent" + (battery.charging ? ", lädt" : ""))
            }
        }.accessibilityElement(children: .combine)
    }
    private func symbol(_ stretch: DayStory.Stretch) -> String { if case .trip(let trip) = stretch.item { return trip.symbol }; return "mappin.circle.fill" }
    private func tint(_ stretch: DayStory.Stretch) -> Color { if case .trip(let trip) = stretch.item { return TripStyle.tint(trip) }; return LovePalette.pink }
    private func words(_ stretch: DayStory.Stretch?) -> String {
        switch stretch?.item {
        case .visit(let visit): return visit.name ?? "An einem Ort"
        case .trip(let trip):
            guard let pace = story.pace(trip, at: at) else { return trip.title }
            if trip.mode == "car", abs(pace.at.timeIntervalSince(at)) > 90 { return trip.title + " · kein Signal" }
            return trip.title + (pace.speed * 3.6 >= 2 ? " · \(Int((pace.speed * 3.6).rounded())) km/h" : trip.mode == "car" ? trip.kind == "car" ? " · steht" : " · hält" : "")
        case nil: return at > Date.now.addingTimeInterval(-120) ? "Jetzt" : "Nichts aufgezeichnet"
        }
    }
    private var legend: some View {
        HStack(spacing: 12) {
            sign(LovePalette.blue, "Fließt"); sign(.orange, "Zäh"); sign(.red, "Steht")
            if !story.battery.isEmpty { sign(.green, "Lädt") }
            Spacer(minLength: 0); Image(systemName: "hand.draw").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
        }.font(.caption).foregroundStyle(.secondary)
    }
    private func sign(_ color: Color, _ words: String) -> some View { HStack(spacing: 4) { Circle().fill(color).frame(width: 8, height: 8); Text(words) } }
}

/// Drawn once for the day; pulling only moves the finished picture.
private struct StripDrawing: View, Equatable {
    let story: DayStory, wide: CGFloat
    nonisolated static func == (a: Self, b: Self) -> Bool { a.story.day == b.story.day && a.wide == b.wide && a.story.battery.count == b.story.battery.count && a.story.stretches.map(\.to) == b.story.stretches.map(\.to) && a.story.stretches.map(\.item) == b.story.stretches.map(\.item) }
    private func x(_ date: Date) -> CGFloat { wide * date.timeIntervalSince(story.day) / max(1, story.end.timeIntervalSince(story.day)) }
    var body: some View {
        Canvas { context, size in
            let bandTop = 12.0, band = 34.0, roadTop = 54.0, road = 50.0, powerTop = 112.0, power = 44.0
            // Hours
            for hour in 0...24 {
                let at = Calendar.current.date(byAdding: .hour, value: hour, to: story.day) ?? story.day, here = x(at)
                context.fill(Path(CGRect(x: here, y: bandTop, width: 0.7, height: size.height - 28)), with: .color(.primary.opacity(0.09)))
                if hour < 24 { context.draw(Text("\(hour)").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.secondary), at: CGPoint(x: here + 3, y: size.height), anchor: .bottomLeading) }
            }
            // Where: places and ways
            for stretch in story.stretches {
                let box = CGRect(x: x(stretch.from) + 1, y: bandTop, width: max(3, x(stretch.to) - x(stretch.from) - 2), height: band), shape = Path(roundedRect: box, cornerRadius: min(10, box.width / 2))
                switch stretch.item {
                case .visit(let visit):
                    context.fill(shape, with: .color(LovePalette.pink.opacity(0.2)))
                    if box.width > 46 { var inside = context; inside.clip(to: shape); // Long stays repeat their name, so that one of them is always in sight.
                        for left in stride(from: box.minX + 9, to: max(box.minX + 10, box.maxX - 80), by: 140) { inside.draw(Text(visit.name ?? "Ort").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.primary), at: CGPoint(x: left, y: box.midY), anchor: .leading) } }
                case .trip(let trip):
                    context.fill(shape, with: .color(TripStyle.tint(trip)))
                    if box.width > 18 { context.draw(Text(Image(systemName: trip.symbol)).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.white), at: CGPoint(x: box.midX, y: box.midY)) }
                    draw(trip, in: &context, top: roadTop, height: road)
                }
            }
            // The battery
            let points = story.battery
            guard points.count > 1 else { return }
            for (a, b) in zip(points, points.dropFirst()) where b.date > story.day && b.date.timeIntervalSince(a.date) < 12 * 3600 {
                let p = CGPoint(x: max(0, x(a.date)), y: powerTop + power * (1 - Double(a.level) / 100)), q = CGPoint(x: x(b.date), y: powerTop + power * (1 - Double(b.level) / 100)), charging = a.charging && b.level >= a.level
                let tint: Color = charging ? .green : b.level <= 20 ? .red : Color(uiColor: .systemGray)
                context.fill(Path { $0.move(to: CGPoint(x: p.x, y: powerTop + power)); $0.addLine(to: p); $0.addLine(to: q); $0.addLine(to: CGPoint(x: q.x, y: powerTop + power)); $0.closeSubpath() }, with: .color(tint.opacity(charging ? 0.22 : 0.13)))
                context.stroke(Path { $0.move(to: p); $0.addLine(to: q) }, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }
    /// How fast, and where it stood still. Without a signal, as in a tunnel, the line is only dotted.
    private func draw(_ trip: Trip, in context: inout GraphicsContext, top: Double, height: Double) {
        let points = story.paces[trip.id] ?? [], scale = max(8, story.top)
        for (a, b) in zip(points, points.dropFirst()) {
            let p = CGPoint(x: x(a.at), y: top + height * (1 - min(1, a.speed / scale))), q = CGPoint(x: x(b.at), y: top + height * (1 - min(1, b.speed / scale))), v = (a.speed + b.speed) / 2
            if trip.mode == "car", b.at.timeIntervalSince(a.at) > 150 { context.stroke(Path { $0.move(to: CGPoint(x: p.x, y: top + height - 1)); $0.addLine(to: CGPoint(x: q.x, y: top + height - 1)) }, with: .color(.gray), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5])); continue }
            let tint: Color = trip.mode != "car" ? TripStyle.tint(trip) : trip.kind != "car" ? TripStyle.tint(trip) : v < 1.7 ? .red : v < 5.6 ? .orange : LovePalette.blue
            context.fill(Path { $0.move(to: CGPoint(x: p.x, y: top + height)); $0.addLine(to: p); $0.addLine(to: q); $0.addLine(to: CGPoint(x: q.x, y: top + height)); $0.closeSubpath() }, with: .color(tint.opacity(0.3)))
            context.stroke(Path { $0.move(to: p); $0.addLine(to: q) }, with: .color(tint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
    }
}
