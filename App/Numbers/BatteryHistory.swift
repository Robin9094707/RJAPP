import Charts
import SwiftUI

struct BatteryPerson: Codable, Hashable, Sendable {
    var ready = false, progress = 0.0
    var hours: Double?, rate: Double?, charges: Double?, low: Int?, level: Int?, charging: Bool?
    var chargeRate: Double?
    /// Percent an hour: rest, foot and ride.
    var doing: [String: Double]?
    var weeks: [Week]?, health: [Health]?
    struct Week: Codable, Hashable, Sendable {
        let day: String, hours: Double
        init(day: String, hours: Double) { self.day = day; self.hours = hours }
        init(from decoder: Decoder) throws { var row = try decoder.unkeyedContainer(); day = try row.decode(String.self); hours = try row.decode(Double.self) }
        func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(day); try row.encode(hours) }
    }
    struct Health: Codable, Hashable, Sendable {
        let day: String, capacity: Int, cycles: Int?
        init(day: String, capacity: Int, cycles: Int?) { self.day = day; self.capacity = capacity; self.cycles = cycles }
        init(from decoder: Decoder) throws { var row = try decoder.unkeyedContainer(); day = try row.decode(String.self); capacity = try row.decode(Int.self); cycles = try row.decodeIfPresent(Int.self) }
        func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(day); try row.encode(capacity); try row.encode(cycles) }
    }
    enum CodingKeys: String, CodingKey { case ready, progress, hours, rate, charges, low, level, charging, doing, weeks, health; case chargeRate = "charge_rate" }
}
struct BatteryPoint: Codable, Hashable, Sendable {
    let date: Date, level: Int, charging: Bool
    init(date: Date, level: Int, charging: Bool) { self.date = date; self.level = level; self.charging = charging }
    init(from decoder: Decoder) throws { var row = try decoder.unkeyedContainer(); date = try row.decode(String.self).rjDate ?? .distantPast; level = try row.decode(Int.self); charging = try row.decode(Int.self) > 0 }
    func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(date.rjISO8601); try row.encode(level); try row.encode(charging ? 1 : 0) }
}
private struct BatteryPeople: Decodable { let people: [String: BatteryPerson] }
private struct BatteryLines: Decodable { let lines: [String: [BatteryPoint]] }

extension APIClient {
    func fetch<T: Decodable>(_ path: String, _ query: [String: String] = [:], as type: T.Type) async throws -> T {
        var call = try request(path: path, method: "GET")
        if !query.isEmpty, var url = URLComponents(url: call.url!, resolvingAgainstBaseURL: false) { url.queryItems = query.map { .init(name: $0.key, value: $0.value) }; call.url = url.url }
        return try await execute(call, as: type)
    }
    func batteryLines(from: Date, to: Date) async throws -> [String: [BatteryPoint]] { try await fetch("/v1/battery/log", ["from": from.rjISO8601, "to": to.rjISO8601], as: BatteryLines.self).lines }
}

/// The batteries of both. The server sums them up day by day, so this only fetches a few finished numbers.
@MainActor @Observable final class BatteryHistory {
    static let shared = BatteryHistory()
    private(set) var people: [String: BatteryPerson] = [:]
    private(set) var lines: [String: [BatteryPoint]] = [:]
    private(set) var loaded = false
    var problem: String?

    func load(_ app: AppState) async {
        #if DEBUG
        if SurroundingsService.preview { people = Samples.people; lines = Samples.lines(hours: 24); loaded = true; return }
        #endif
        guard app.features?.batteryHistoryEnabled == true else { return }
        do {
            let value = try await app.api.fetch("/v1/battery", as: BatteryPeople.self).people
            let day = try await app.api.batteryLines(from: .now.addingTimeInterval(-86_400), to: .now)
            withAnimation(.smooth(duration: 0.35)) { people = value; lines = day; loaded = true }
        } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
    func save(_ capacity: Int?, _ app: AppState) async -> Bool {
        #if DEBUG
        if SurroundingsService.preview { people["me"]?.health = capacity.map { [.init(day: "2027-01-01", capacity: $0, cycles: nil)] } ?? []; return true }
        #endif
        do {
            let body = try JSONSerialization.data(withJSONObject: ["capacity": capacity.map { $0 as Any } ?? NSNull()])
            let value = try await app.api.execute(try app.api.request(path: "/v1/battery/health", method: "POST", body: body), as: BatteryPeople.self).people
            withAnimation(.smooth(duration: 0.3)) { people = value }; problem = nil; return true
        } catch { problem = error.localizedDescription; return false }
    }
    #if DEBUG
    enum Samples {
        static var people: [String: BatteryPerson] {
            func weeks(_ from: Double, _ step: Double) -> [BatteryPerson.Week] { (0..<8).map { .init(day: Calendar.current.date(byAdding: .day, value: -7 * (7 - $0), to: .now)!.formatted(.iso8601.year().month().day()), hours: from + Double($0) * step + ($0 % 3 == 1 ? 0.9 : 0)) } }
            if ProcessInfo.processInfo.arguments.contains("--battery-new") { return ["partner": .init(ready: false, progress: 0.35, level: 62), "me": .init(ready: false, progress: 0.6, level: 48)] }
            return ["partner": .init(ready: true, progress: 1, hours: 21.4, rate: 4.7, charges: 1.2, low: 12, level: 74, charging: false, chargeRate: 46, doing: ["rest": 2.9, "foot": 6.1, "ride": 8.8], weeks: weeks(23, -0.25), health: [.init(day: "2026-10-02", capacity: 94, cycles: nil), .init(day: "2026-12-20", capacity: 92, cycles: nil)]),
                    "me": .init(ready: true, progress: 1, hours: 16.8, rate: 6, charges: 1.7, low: 4, level: 48, charging: true, chargeRate: 61, doing: ["rest": 3.8, "foot": 7.4, "ride": 10.2], weeks: weeks(18, -0.15), health: [])]
        }
        static func lines(hours: Double, until: Date = .now) -> [String: [BatteryPoint]] {
            func line(_ shift: Double, _ drain: Double) -> [BatteryPoint] {
                var level = 88 - shift * 4, result: [BatteryPoint] = []
                for step in 0...Int(hours * 4) {
                    let at = until.addingTimeInterval(-hours * 3600 + Double(step) * 900), hour = Double(Calendar.current.component(.hour, from: at)) + shift, charging = hour >= 23 || hour < 3 || (hour >= 13 && hour < 14)
                    level = charging ? min(100, level + 9) : max(6, level - drain); result.append(.init(date: at, level: Int(level), charging: charging && level < 100))
                }
                return result
            }
            return ["partner": line(0, 1.1), "me": line(1, 1.6)]
        }
    }
    #endif
}

/// Whose iPhone lasts longer.
struct BatteryCompareCard: View {
    @Environment(AppState.self) private var app
    @State private var store = BatteryHistory.shared
    @State private var weeks = false
    @State private var entering = false
    @State private var touched: Date?
    private var theme: ChatTheme { ChatStore.shared.theme }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var theirs: BatteryPerson? { app.partner.flatMap { store.people[$0.id] } }
    private var own: BatteryPerson? { app.me.flatMap { store.people[$0.id] } }
    private var gray: Color { Color(uiColor: .systemGray) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Label("Unser Akku", systemImage: "battery.75percent").font(.headline); Spacer(); if theirs?.ready == true || own?.ready == true { Text("30 Tage").font(.subheadline).foregroundStyle(.secondary) } }
            HStack(spacing: 6) { Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1); StandLine(part: .battery) { await store.load(app) }; Spacer(minLength: 0) }
            HStack(spacing: 10) { person(name, theirs, false); person("Du", own, true) }
            if let verdict { Text(verdict).font(.footnote.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center) }
            curve
            if theirs?.ready == true || own?.ready == true { facts }
            Divider()
            health
            if let problem = store.problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).loveCard().task { await store.load(app) }.accessibilityIdentifier("battery-compare")
        .sheet(isPresented: $entering) { BatteryHealthSheet(known: own?.health?.last?.capacity) }
    }
    private func person(_ who: String, _ value: BatteryPerson?, _ mine: Bool) -> some View {
        let other = mine ? theirs : own, best = value?.hours != nil && other?.hours != nil && value!.hours! > other!.hours! + 0.5
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                PartnerAvatar(name: mine ? app.me?.displayName ?? "Du" : who, size: 24, mine: mine); Text(who).font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0); if best { Text("👑").accessibilityLabel("Der bessere Akku") }
            }
            if let hours = value?.hours {
                HStack(alignment: .firstTextBaseline, spacing: 3) { Text(hours.formatted(.number.precision(.fractionLength(0)))).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit(); Text("Std.").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }.padding(.top, 4)
                Text("hält eine volle Ladung").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(value?.level.map { "\($0) %" } ?? "–").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit().padding(.top, 4)
                ProgressView(value: value?.progress ?? 0).tint(mine ? theme.tint : gray)
                Text("Sammelt noch Daten").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading).background((mine ? theme.tint : gray).opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).accessibilityElement(children: .combine)
    }
    private var verdict: String? {
        guard let a = theirs?.hours, let b = own?.hours else { return store.loaded ? "Nach ein bis zwei Tagen seht ihr hier, wessen Akku länger hält." : nil }
        let both = "Zusammen haltet ihr im Schnitt \(Int(((a + b) / 2).rounded())) Stunden durch."
        if abs(a - b) < 1 { return "Gleichstand 🤝 " + both }
        return "\(a > b ? name + "s" : "Dein") Akku hält \(Int((max(a, b) / min(a, b) * 100 - 100).rounded())) % länger. " + both
    }

    private struct Row: Identifiable { let who: String, date: Date, value: Double, part: Int; var id: String { who + "\(date.timeIntervalSince1970)" } }
    private var rows: [Row] {
        [(name, app.partner?.id, theirs), ("Du", app.me?.id, own)].flatMap { who, id, person -> [Row] in
            if weeks { return (person?.weeks ?? []).compactMap { week in Self.day.date(from: week.day).map { Row(who: who, date: $0, value: week.hours, part: 0) } } }
            return (id.flatMap { store.lines[$0] } ?? []).map { Row(who: who, date: max($0.date, .now.addingTimeInterval(-86_400)), value: Double($0.level), part: 0) }
        }
    }
    private static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    @ViewBuilder private var curve: some View {
        let rows = rows, long = (theirs?.weeks?.count ?? 0) > 1 || (own?.weeks?.count ?? 0) > 1
        if long { Picker("Zeitraum", selection: $weeks.animation(.smooth(duration: 0.3))) { Text("Heute").tag(false); Text("Über die Wochen").tag(true) }.pickerStyle(.segmented) }
        if rows.count > 2 {
            let picked = touched.map { date in Dictionary(grouping: rows, by: \.who).compactMapValues { line in line.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } } }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    legend(name, gray, picked?[name]?.value); legend("Du", theme.tint, picked?["Du"]?.value); Spacer()
                    if let date = picked?.values.first?.date { Text(weeks ? "Woche ab " + date.formatted(.dateTime.day().month(.abbreviated)) : JourneyText.time(date)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                }
                Chart {
                    ForEach(rows) { row in
                        LineMark(x: .value("Zeit", row.date), y: .value(weeks ? "Stunden" : "Prozent", row.value), series: .value("Wer", row.who)).interpolationMethod(.monotone)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)).foregroundStyle(row.who == "Du" ? theme.tint : gray)
                    }
                    if let date = picked?.values.first?.date { RuleMark(x: .value("Zeit", date)).foregroundStyle(Color.primary.opacity(0.25)) }
                }
                .chartYScale(domain: weeks ? 0...max(10, (rows.map(\.value).max() ?? 10) * 1.15) : 0...100).chartLegend(.hidden)
                .chartYAxis { AxisMarks(position: .trailing, values: weeks ? .automatic(desiredCount: 3) : .stride(by: 50)) { value in AxisGridLine().foregroundStyle(Color.primary.opacity(0.1)); AxisValueLabel { if let number = value.as(Int.self) { Text("\(number)" + (weeks ? " h" : " %")).foregroundStyle(Color.secondary) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: weeks ? .dateTime.day().month(.abbreviated) : .dateTime.hour()).foregroundStyle(Color.secondary) } }
                .chartXSelection(value: $touched).frame(height: 128).accessibilityLabel(weeks ? "Wie lange die Akkus über die Wochen halten" : "Akkustand der letzten 24 Stunden")
            }
        }
    }
    private func legend(_ who: String, _ color: Color, _ value: Double?) -> some View {
        HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2.5).fill(color).frame(width: 9, height: 9); Text(who + (value.map { " \(Int($0.rounded()))" + (weeks ? " Std." : " %") } ?? "")).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1) }
    }
    private var facts: some View {
        VStack(spacing: 9) {
            HStack { Spacer(); Text(name).frame(width: 88, alignment: .trailing); Text("Du").frame(width: 88, alignment: .trailing) }.font(.caption).foregroundStyle(.secondary).lineLimit(1).accessibilityHidden(true)
            fact("Verbrauch in Ruhe", { $0.doing?["rest"].map { Self.percent($0) + " je Std." } }); fact("Verbrauch zu Fuß", { $0.doing?["foot"].map { Self.percent($0) + " je Std." } }); fact("Verbrauch unterwegs", { $0.doing?["ride"].map { Self.percent($0) + " je Std." } })
            fact("Lädt", { $0.chargeRate.map { "\(Int($0)) % je Std." } }); fact("Ladungen am Tag", { $0.charges.map { $0.formatted(.number.precision(.fractionLength(1))) } }); fact("Tiefster Stand", { $0.low.map { "\($0) %" } })
        }
    }
    private static func percent(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) + " %" }
    @ViewBuilder private func fact(_ title: String, _ read: (BatteryPerson) -> String?) -> some View {
        let a = theirs.flatMap(read), b = own.flatMap(read)
        if a != nil || b != nil {
            HStack { Text(title).font(.footnote).foregroundStyle(.secondary); Spacer(minLength: 6); Text(a ?? "–").foregroundStyle(.secondary).frame(width: 88, alignment: .trailing); Text(b ?? "–").foregroundStyle(.primary).frame(width: 88, alignment: .trailing) }
                .font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).accessibilityElement(children: .ignore).accessibilityLabel("\(title): \(name) \(a ?? "unbekannt"), du \(b ?? "unbekannt")")
        }
    }
    private var health: some View {
        Button { entering = true } label: {
            HStack(spacing: 12) {
                LoveIcon(symbol: "heart.fill", tint: .green, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Maximale Kapazität").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text("\(name) \(words(theirs)) · Du \(words(own))").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer(minLength: 4); Text(own?.health?.isEmpty == false ? "Ändern" : "Eintragen").font(.subheadline.weight(.semibold)).foregroundStyle(theme.tint)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("battery-health")
    }
    private func words(_ value: BatteryPerson?) -> String {
        guard let all = value?.health, let last = all.last else { return "–" }
        let lost = all.first!.capacity - last.capacity
        return "\(last.capacity) %" + (lost > 0 ? " (−\(lost))" : "")
    }
}
private struct BatteryHealthSheet: View {
    let known: Int?
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var value = 90
    @State private var busy = false
    var body: some View {
        VStack(spacing: 18) {
            Text("Wie gut ist dein Akku noch?").font(.title3.bold()).padding(.top, 26)
            Text("Apple gibt diesen Wert keiner App. Du findest ihn in den Einstellungen unter Batterie, Batteriezustand.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Picker("Maximale Kapazität", selection: $value) { ForEach((40...100).reversed(), id: \.self) { Text("\($0) %").tag($0) } }.pickerStyle(.wheel).frame(height: 130).accessibilityIdentifier("battery-capacity")
            Button { save(value) } label: { Text("Speichern").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glassProminent).tint(LovePalette.pink)
            if known != nil { Button("Nicht mehr teilen", role: .destructive) { save(nil) }.font(.subheadline) }
        }.disabled(busy).padding(.horizontal, 24).padding(.bottom, 18).onAppear { value = known ?? 90 }.presentationDetents([.height(known == nil ? 400 : 440)]).presentationDragIndicator(.visible)
    }
    private func save(_ number: Int?) { busy = true; Task { if await BatteryHistory.shared.save(number, app) { Haptics.success(); dismiss() }; busy = false } }
}
