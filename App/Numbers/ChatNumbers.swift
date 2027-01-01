import SwiftUI

/// Finished figures about the conversation. The server counts them, the app only shows them.
struct ChatNumbers: Codable, Hashable, Sendable {
    struct Pair: Codable, Hashable, Sendable {
        let key: String, value: Int
        init(_ key: String, _ value: Int) { self.key = key; self.value = value }
        init(from decoder: Decoder) throws { var row = try decoder.unkeyedContainer(); key = try row.decode(String.self); value = try row.decode(Int.self) }
        func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(key); try row.encode(value) }
    }
    struct Month: Codable, Hashable, Sendable {
        let month: String, values: [Int]
        init(month: String, values: [Int]) { self.month = month; self.values = values }
        init(from decoder: Decoder) throws { var row = try decoder.unkeyedContainer(); month = try row.decode(String.self); var all: [Int] = []; while !row.isAtEnd { all.append(try row.decode(Int.self)) }; values = all }
        func encode(to encoder: Encoder) throws { var row = encoder.unkeyedContainer(); try row.encode(month); for value in values { try row.encode(value) } }
    }
    struct Person: Codable, Hashable, Sendable {
        var sums: [String: Int], hours: [Int], emojis: [Pair], words: [Pair], typical: [Pair]?, longest: Int, replyMinutes: Double?
        enum CodingKeys: String, CodingKey { case sums, hours, emojis, words, typical, longest; case replyMinutes = "reply_minutes" }
        subscript(_ key: String) -> Int { sums[key] ?? 0 }
    }
    struct Streak: Codable, Hashable, Sendable { let now: Int, best: Int }
    var total: Int, since: String?, activeDays: Int
    var people: [String: Person], grid: [[Int]], words: [Pair], bestDay: Pair?, streak: Streak, days: [Pair], months: [Month]
    enum CodingKeys: String, CodingKey { case total, since, people, grid, words, streak, days, months; case activeDays = "active_days", bestDay = "best_day" }
}
struct ChatNumbersAnswer: Codable, Hashable, Sendable {
    struct Run: Codable, Hashable, Sendable { let state: String, done: Int, total: Int }
    var week: ChatNumbers?
    var weekAt: String?
    var all: ChatNumbers?
    var run: Run
    enum CodingKeys: String, CodingKey { case week, all, run; case weekAt = "week_at" }
}
struct LifeBook: Codable, Hashable, Sendable {
    struct Month: Codable, Hashable, Identifiable, Sendable {
        let month: String
        var messages: Double?, photos: Double?, moments: Double?, hearts: Double?, calls: Double?, km: Double?
        var id: String { month }
    }
    var ready: Bool
    var first: String?
    var months: [Month]
}

@MainActor @Observable final class ChatNumbersCenter {
    static let shared = ChatNumbersCenter()
    private(set) var answer: ChatNumbersAnswer?
    private(set) var life: LifeBook?
    private(set) var busy = false
    var problem: String?
    func load(_ app: AppState) async {
        #if DEBUG
        if SurroundingsService.preview { if answer == nil { answer = Samples.answer }; return }
        #endif
        guard app.features?.chatNumbersEnabled == true else { return }
        do { let value = try await app.api.fetch("/v1/chat-numbers", as: ChatNumbersAnswer.self); if value != answer { withAnimation(.smooth(duration: 0.35)) { answer = value } }; problem = nil } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
    func count(_ on: Bool, _ app: AppState) async {
        busy = true; defer { busy = false }
        #if DEBUG
        if SurroundingsService.preview { answer?.all = on ? Samples.numbers(40) : nil; return }
        #endif
        do {
            let value = try await app.api.execute(try app.api.request(path: "/v1/chat-numbers", method: "POST", body: JSONSerialization.data(withJSONObject: ["action": on ? "start" : "stop"])), as: ChatNumbersAnswer.self)
            withAnimation(.smooth(duration: 0.3)) { answer = value }; Haptics.selection()
        } catch { problem = error.localizedDescription }
    }
    func loadLife(_ app: AppState) async {
        #if DEBUG
        if SurroundingsService.preview { life = Samples.life; return }
        #endif
        guard app.features?.chatNumbersEnabled == true else { return }
        do { let value = try await app.api.fetch("/v1/chat-numbers/life", as: LifeBook.self); withAnimation(.smooth(duration: 0.3)) { life = value } } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
    #if DEBUG
    enum Samples {
        static var answer: ChatNumbersAnswer { .init(week: numbers(1), weekAt: Date.now.addingTimeInterval(-900).rjISO8601, all: nil, run: .init(state: "idle", done: 0, total: 0)) }
        static func numbers(_ n: Int) -> ChatNumbers {
            func hours(_ shift: Int) -> [Int] { (0..<24).map { h in let x = (h + shift) % 24; return n * (x < 7 ? 1 : x < 17 ? 6 + x % 4 : x < 23 ? 14 + (x % 3) * 5 : 8) } }
            func person(_ k: Int, _ words: [String], _ emojis: [String], _ typical: [String]) -> ChatNumbers.Person {
                .init(sums: ["messages": (412 + k * 61) * n, "words": (2510 + k * 730) * n, "photos": (38 - k * 9) * n, "voices": (21 + k * 14) * n, "voice_s": (900 + k * 800) * n, "questions": (64 + k * 11) * n, "loves": (18 + k * 5) * n, "starts": (9 - k * 2) * n, "stickers": 12 * n, "gifs": 4 * n, "videos": 3 * n, "quick": 120 * n],
                      hours: hours(k), emojis: emojis.enumerated().map { .init($1, (60 - $0 * 9) * n) }, words: words.enumerated().map { .init($1, (40 - $0 * 4) * n) }, typical: typical.enumerated().map { .init($1, (18 - $0 * 3) * n) }, longest: 84 + k * 51, replyMinutes: 3.4 + Double(k) * 2.1)
            }
            let words = ["schatz", "pizza", "liebe", "arbeit", "schlafen", "bahn", "essen", "filmabend", "kaffee", "wochenende", "müde", "einkaufen", "sofa", "regen", "konzert", "frühstück"]
            func day(_ back: Int) -> String { Calendar.current.date(byAdding: .day, value: -back, to: .now)!.formatted(.iso8601.year().month().day()) }
            return .init(total: 885 * n, since: day(6 * n), activeDays: 7 * n, people: ["partner": person(0, words, ["😂", "❤️", "🥰", "😘", "🙈"], ["sofa", "kaffee", "müde"]), "me": person(1, words.reversed(), ["😍", "😂", "💗", "😴", "🔥"], ["konzert", "regen", "frühstück"])],
                         grid: (0..<7).map { d in (0..<24).map { h in h < 7 ? (d > 4 && h < 2 ? 3 : 0) : (h > 17 ? 9 + (d * 3 + h) % 9 : (d * 5 + h) % 7) * n } }, words: words.enumerated().map { .init($1, (64 - $0 * 3) * n) }, bestDay: .init(day(2), 231), streak: .init(now: 12 * n, best: 12 * n),
                         days: (0..<7).reversed().map { .init(day($0), [231, 96, 142, 88, 120, 104, 104][$0]) }, months: n < 2 ? [] : (0..<12).reversed().map { .init(month: String(day($0 * 30).prefix(7)), values: [1900 + ($0 * 733) % 900, 2200 + ($0 * 411) % 1100]) })
        }
        static var life: LifeBook { .init(ready: true, first: Date.now.addingTimeInterval(-86400 * 410).rjISO8601, months: (0..<14).map { i in .init(month: Calendar.current.date(byAdding: .month, value: -i, to: .now)!.formatted(.iso8601.year().month()), messages: Double(4200 - i * 130), photos: Double(210 - i * 9), moments: Double(14 - i % 6), hearts: Double(90 + i * 3), calls: i % 2 == 0 ? 6 : nil, km: Double(420 - i * 17)) }) }
    }
    #endif
}

/// Three short lines on the comparison page that lead to everything else.
struct ChatNumbersTeaser: View {
    @Environment(AppState.self) private var app
    @State private var center = ChatNumbersCenter.shared
    @State private var open = false
    @State private var life = false
    var body: some View {
        VStack(spacing: 14) {
            Button { open = true } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Label("Unser Chat in Zahlen", systemImage: "bubble.left.and.text.bubble.right.fill").font(.headline); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                    if let week = center.answer?.week, week.total > 0 {
                        HStack(alignment: .top) {
                            fact("\(week.total)", "Nachrichten in 7 Tagen"); fact(week.words.first.map(\.key) ?? "–", "häufigstes Wort"); fact(ChatNumbersPage.hour(week).map { "\($0) Uhr" } ?? "–", "beste Zeit")
                        }
                    } else { Text("Häufigste Wörter, Schreibzeiten, Stoßtage und kleine Rekorde.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                }.frame(maxWidth: .infinity, alignment: .leading).loveCard().contentShape(Rectangle())
            }.buttonStyle(.lovePress).accessibilityIdentifier("chat-numbers")
            Button { life = true } label: {
                HStack(spacing: 13) { LoveIcon(symbol: "infinity", tint: LovePalette.violet, size: 42); VStack(alignment: .leading, spacing: 2) { Text("Seit dem ersten Tag").font(.headline); Text("Euer Leben in RJ Love, Monat für Monat").font(.subheadline).foregroundStyle(.secondary) }; Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
                    .frame(maxWidth: .infinity, alignment: .leading).loveCard().contentShape(Rectangle())
            }.buttonStyle(.lovePress).accessibilityIdentifier("life-book")
        }
        .navigationDestination(isPresented: $open) { ChatNumbersPage() }.navigationDestination(isPresented: $life) { LifeBookPage() }
        .task { await center.load(app) }
    }
    private func fact(_ value: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 1) { Text(value).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6); Text(words).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading) }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct ChatNumbersPage: View {
    @Environment(AppState.self) private var app
    @State private var center = ChatNumbersCenter.shared
    @State private var everything = false
    private var theme: ChatTheme { ChatStore.shared.theme }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var gray: Color { Color(uiColor: .systemGray) }
    private var value: ChatNumbers? { everything ? center.answer?.all : center.answer?.week }
    private func person(_ mine: Bool) -> ChatNumbers.Person? { (mine ? app.me?.id : app.partner?.id).flatMap { value?.people[$0] } }
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                if app.features?.chatNumbersEnabled == true || SurroundingsService.preview {
                    Picker("Zeitraum", selection: $everything.animation(.smooth(duration: 0.3))) { Text("7 Tage").tag(false); Text("Alles").tag(true) }.pickerStyle(.segmented).accessibilityIdentifier("numbers-range")
                    if everything { counting }
                    if let value, value.total > 0 { figures(value) }
                    else if !everything { ContentUnavailableView("Die ersten Zahlen kommen gleich", systemImage: "chart.bar.xaxis", description: Text("Euer Server zählt die letzten sieben Tage von selbst.")) }
                } else { ContentUnavailableView("Erst den Server aktualisieren", systemImage: "server.rack", description: Text("Die Zahlen brauchen Server 13.18.0.")) }
                if let problem = center.problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
            }.padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 8).padding(.bottom, 34).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).navigationTitle("Unser Chat in Zahlen").navigationBarTitleDisplayMode(.inline)
        .task(id: center.answer?.run.state) { await center.load(app); while !Task.isCancelled, center.answer?.run.state == "running" { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await center.load(app) } } }
        .refreshable { await center.load(app) }.accessibilityIdentifier("chat-numbers-page")
        #if DEBUG
        .task { if ProcessInfo.processInfo.arguments.contains("--numbers-all") { await center.count(true, app); everything = true } }
        #endif
    }

    // The whole history, only on request

    @ViewBuilder private var counting: some View {
        let run = center.answer?.run
        if run?.state != "done", !(SurroundingsService.preview && center.answer?.all != nil) {
            VStack(alignment: .leading, spacing: 12) {
                let running = run?.state == "running", begun = (run?.done ?? 0) > 0
                Text(running ? "Euer Server zählt gerade" : begun ? "Angehalten" : "Den ganzen Verlauf auswerten").font(.headline)
                if running || begun {
                    ProgressView(value: Double(run?.done ?? 0), total: Double(max(1, run?.total ?? 1))).tint(theme.tint)
                    Text("\(run?.done ?? 0) von \(run?.total ?? 0) Nachrichten").font(.footnote).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText())
                } else { Text("Das macht der Server nach und nach. Du kannst die App dabei schließen.").font(.subheadline).foregroundStyle(.secondary) }
                Button { Task { await center.count(!running, app) } } label: { Text(running ? "Abbrechen" : begun ? "Weiterzählen" : "Jetzt auswerten").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }
                    .buttonStyle(.glassProminent).tint(running ? gray : theme.tint).disabled(center.busy).accessibilityIdentifier("numbers-count")
            }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
        }
    }

    // Figures

    @ViewBuilder private func figures(_ value: ChatNumbers) -> some View {
        hero(value)
        if !value.words.isEmpty { LoveGroup("Eure Wörter") { cloud(value) } }
        if person(false)?.typical?.isEmpty == false || person(true)?.typical?.isEmpty == false { LoveGroup("Typisch für euch", footer: "Wörter, die einer viel öfter schreibt als der andere.") { typical(name, person(false), gray); typical("Du", person(true), theme.tint) } }
        LoveGroup("Eure Schreibzeiten") { times(value) }
        LoveGroup("Stoßtage") { weekdays(value) }
        LoveGroup("Wer macht was?") { duels }
        LoveGroup("Lieblings-Emojis") { emojis(name, person(false)); LoveRowDivider(); emojis("Du", person(true)) }
        LoveGroup("Rekorde") { records(value) }
        if value.months.count > 1 { LoveGroup("Monat für Monat") { months(value) } }
    }
    private func hero(_ value: ChatNumbers) -> some View {
        let a = person(false)?["messages"] ?? 0, b = person(true)?["messages"] ?? 0, share = Double(a) / Double(max(1, a + b))
        return VStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(value.total.formatted()).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1).contentTransition(.numericText())
                Text(everything ? "Nachrichten seit " + (value.since.flatMap(Self.date)?.formatted(.dateTime.day().month(.wide).year()) ?? "dem ersten Tag") : "Nachrichten in den letzten 7 Tagen").font(.subheadline).foregroundStyle(.secondary)
            }
            GeometryReader { area in
                HStack(spacing: 3) { Capsule().fill(gray).frame(width: max(8, (area.size.width - 3) * share)); Capsule().fill(theme.gradient) }
            }.frame(height: 14).accessibilityHidden(true)
            HStack { side(name, a, share, false); Spacer(); side("Du", b, 1 - share, true) }
        }.frame(maxWidth: .infinity).loveCard()
    }
    private func side(_ who: String, _ count: Int, _ share: Double, _ mine: Bool) -> some View {
        HStack(spacing: 8) {
            PartnerAvatar(name: mine ? app.me?.displayName ?? "Du" : who, size: 30, mine: mine)
            VStack(alignment: .leading, spacing: 0) { Text(who).font(.caption).foregroundStyle(.secondary).lineLimit(1); Text("\(count.formatted()) · \(Int((share * 100).rounded())) %").font(.subheadline.weight(.semibold)).monospacedDigit() }
        }.accessibilityElement(children: .combine)
    }
    private func cloud(_ value: ChatNumbers) -> some View {
        let top = Double(value.words.first?.value ?? 1), low = Double(value.words.last?.value ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 9) {
                ForEach(Array(value.words.prefix(20).enumerated()), id: \.element.key) { index, word in
                    let weight = top > low ? (Double(word.value) - low) / (top - low) : 1
                    HStack(alignment: .firstTextBaseline, spacing: 4) { Text(word.key).font(.system(size: 15 + 15 * weight, weight: weight > 0.5 ? .bold : .semibold, design: .rounded)); Text("\(word.value)").font(.caption2.weight(.medium)).monospacedDigit().opacity(0.65) }
                        .foregroundStyle(index == 0 ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.primary)).padding(.horizontal, 12).padding(.vertical, 6).background { if index == 0 { Capsule().fill(theme.gradient) } else { Capsule().fill(theme.tint.opacity(0.08 + 0.16 * weight)) } }.accessibilityElement(children: .combine)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func typical(_ who: String, _ person: ChatNumbers.Person?, _ tint: Color) -> some View {
        if let words = person?.typical, !words.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(who).font(.subheadline.weight(.semibold)).lineLimit(1).frame(width: 76, alignment: .leading)
                FlowLayout(spacing: 6) { ForEach(words, id: \.key) { Text($0.key).font(.subheadline.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4).background(tint.opacity(0.16), in: Capsule()) } }.frame(maxWidth: .infinity, alignment: .leading)
            }.accessibilityElement(children: .combine)
        }
    }
    private static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], full = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static func hour(_ value: ChatNumbers) -> Int? {
        var best: Int?, most = 0
        for hour in 0..<24 {
            var sum = 0
            for row in value.grid where row.indices.contains(hour) { sum += row[hour] }
            if sum > most { most = sum; best = hour }
        }
        return best
    }
    private func times(_ value: ChatNumbers) -> some View {
        let most = Double(value.grid.flatMap { $0 }.max() ?? 1), night = value.grid.reduce(0) { $0 + $1.prefix(5).reduce(0, +) }
        return VStack(alignment: .leading, spacing: 12) {
            if let hour = Self.hour(value) { Text("Am meisten schreibt ihr zwischen \(hour) und \((hour + 1) % 24) Uhr.").font(.subheadline.weight(.medium)) }
            // One hue from light to full: how busy every hour of the week is.
            Canvas { context, size in
                let left = 24.0, w = (size.width - left) / 24, h = (size.height - 16) / 7
                for (day, row) in value.grid.enumerated() {
                    context.draw(Text(Self.weekdays[day]).font(.system(size: 10, weight: .medium)).foregroundStyle(Color.secondary), at: CGPoint(x: 0, y: h * (Double(day) + 0.5)), anchor: .leading)
                    for (hour, count) in row.enumerated() {
                        let box = CGRect(x: left + w * Double(hour) + 1, y: h * Double(day) + 1, width: w - 2, height: h - 2)
                        context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(count == 0 ? Color.primary.opacity(0.06) : theme.tint.opacity(0.18 + 0.82 * Double(count) / max(1, most))))
                    }
                }
                for hour in [0, 6, 12, 18] { context.draw(Text("\(hour)").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.secondary), at: CGPoint(x: left + w * Double(hour) + 1, y: size.height), anchor: .bottomLeading) }
            }.frame(height: 156).accessibilityLabel("Schreibzeiten nach Wochentag und Stunde")
            if night > 0 { Label("\(night.formatted()) Nachrichten zwischen Mitternacht und 5 Uhr", systemImage: "moon.stars.fill").font(.footnote).foregroundStyle(.secondary) }
        }
    }
    private func weekdays(_ value: ChatNumbers) -> some View {
        let sums = value.grid.map { $0.reduce(0, +) }, top = max(1, sums.max() ?? 1), best = sums.firstIndex(of: top) ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text("\(Self.full[best]) ist euer Stoßtag.").font(.subheadline.weight(.medium))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { day in
                    VStack(spacing: 5) {
                        if day == best { Text(sums[day].formatted(.number.notation(.compactName))).font(.caption2.weight(.semibold)).monospacedDigit().fixedSize() }
                        UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6, style: .continuous).fill(day == best ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(theme.tint.opacity(0.3))).frame(height: max(3, 84 * Double(sums[day]) / Double(top)))
                        Text(Self.weekdays[day]).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(Self.full[day]): \(sums[day]) Nachrichten")
                }
            }.frame(height: 124, alignment: .bottom)
        }
    }
    private var duels: some View {
        VStack(spacing: 15) {
            HStack { Text(name); Spacer(); Text("Du") }.font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).padding(.bottom, -6).accessibilityHidden(true)
            duel("Geschriebene Wörter", "words"); duel("Fotos", "photos"); duel("Sprachnachrichten", "voices"); duel("Fragen gestellt", "questions"); duel("Sagt „ich liebe dich“", "loves"); duel("Fängt das Gespräch an", "starts"); duel("Links geteilt", "links")
            if let a = person(false)?.replyMinutes, let b = person(true)?.replyMinutes {
                VStack(spacing: 3) { HStack { Text(Self.minutes(a)); Spacer(); Text("Antwortet im Schnitt nach").font(.footnote).foregroundStyle(.secondary); Spacer(); Text(Self.minutes(b)) }.font(.subheadline.weight(.semibold)).monospacedDigit(); Text(abs(a - b) < 0.5 ? "Beide gleich schnell ⚡️" : (a < b ? name + " ist" : "Du bist") + " schneller ⚡️").font(.caption).foregroundStyle(.secondary) }.accessibilityElement(children: .combine)
            }
        }.padding(.vertical, 2)
    }
    private static func minutes(_ value: Double) -> String { value < 1 ? "\(max(1, Int(value * 60))) Sek." : value < 60 ? "\(Int(value.rounded())) Min." : "\((value / 60).formatted(.number.precision(.fractionLength(1)))) Std." }
    @ViewBuilder private func duel(_ title: String, _ key: String) -> some View {
        let a = person(false)?[key] ?? 0, b = person(true)?[key] ?? 0, top = Double(max(a, b, 1))
        if a + b > 0 {
            VStack(spacing: 6) {
                HStack { Text(a.formatted()); Spacer(); Text(title).font(.footnote).foregroundStyle(.secondary); Spacer(); Text(b.formatted()) }.font(.subheadline.weight(.semibold)).monospacedDigit()
                HStack(spacing: 3) {
                    GeometryReader { area in Capsule().fill(gray).frame(width: max(4, area.size.width * Double(a) / top)).frame(maxWidth: .infinity, alignment: .trailing) }
                    GeometryReader { area in Capsule().fill(theme.tint).frame(width: max(4, area.size.width * Double(b) / top)) }
                }.frame(height: 8).accessibilityHidden(true)
            }.accessibilityElement(children: .ignore).accessibilityLabel("\(title): \(name) \(a), du \(b)")
        }
    }
    private func emojis(_ who: String, _ person: ChatNumbers.Person?) -> some View {
        HStack(spacing: 10) {
            Text(who).font(.subheadline.weight(.semibold)).lineLimit(1).frame(width: 76, alignment: .leading)
            if let list = person?.emojis, !list.isEmpty { ForEach(list.prefix(5), id: \.key) { item in VStack(spacing: 1) { Text(item.key).font(.title2); Text(item.value.formatted(.number.notation(.compactName))).font(.caption2).foregroundStyle(.secondary).monospacedDigit() }.frame(maxWidth: .infinity) } }
            else { Text("Noch keine").font(.subheadline).foregroundStyle(.secondary); Spacer() }
        }.accessibilityElement(children: .combine)
    }
    private func records(_ value: ChatNumbers) -> some View {
        let long = max(person(false)?.longest ?? 0, person(true)?.longest ?? 0), voice = (person(false)?["voice_s"] ?? 0) + (person(true)?["voice_s"] ?? 0)
        return VStack(spacing: 12) {
            if let best = value.bestDay, let date = Self.date(best.key) { record("flame.fill", LovePalette.coral, "Euer vollster Tag", date.formatted(.dateTime.weekday(.wide).day().month(.wide)), best.value.formatted()) }
            if everything || value.streak.best > 1 { record("calendar", LovePalette.pink, "Tage in Folge geschrieben", value.streak.now == value.streak.best ? "Läuft noch" : "Gerade \(value.streak.now)", value.streak.best.formatted()) }
            if long > 0 { record("text.alignleft", LovePalette.blue, "Längste Nachricht", (person(false)?.longest ?? 0) >= long ? "von " + name : "von dir", "\(long) Wörter") }
            if voice >= 60 { record("waveform", LovePalette.violet, "Zusammen gesprochen", "in Sprachnachrichten", JourneyText.duration(Double(voice))) }
            record("number", .green, "Nachrichten am Tag", "an Tagen mit Nachrichten", "\(value.total / max(1, value.activeDays))")
        }
    }
    private func record(_ symbol: String, _ tint: Color, _ title: String, _ detail: String, _ number: String) -> some View {
        HStack(spacing: 12) { LoveIcon(symbol: symbol, tint: tint, size: 30); VStack(alignment: .leading, spacing: 1) { Text(title).font(.subheadline.weight(.medium)); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(minLength: 4); Text(number).font(.system(.headline, design: .rounded)).monospacedDigit() }.accessibilityElement(children: .combine)
    }
    private func months(_ value: ChatNumbers) -> some View {
        let sums = value.months.map { $0.values.reduce(0, +) }, top = Double(max(1, sums.max() ?? 1))
        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) { ForEach(Array(value.months.enumerated()), id: \.element.month) { index, month in UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous).fill(theme.tint.opacity(Double(sums[index]) == top ? 1 : 0.45)).frame(height: max(3, 96 * Double(sums[index]) / top)).accessibilityLabel("\(Self.month(month.month)): \(sums[index]) Nachrichten") } }.frame(height: 96, alignment: .bottom)
            HStack { Text(Self.month(value.months.first?.month ?? "")); Spacer(); Text("Bester Monat: \(Int(top).formatted())"); Spacer(); Text(Self.month(value.months.last?.month ?? "")) }.font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }
    static func date(_ day: String) -> Date? { let parts = day.split(separator: "-").compactMap { Int($0) }; return parts.count == 3 ? Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) : nil }
    static func month(_ text: String, wide: Bool = false) -> String { date(text + "-15").map { wide ? $0.formatted(.dateTime.month(.wide).year()) : $0.formatted(.dateTime.month(.abbreviated).year(.twoDigits)) } ?? text }
}

/// Everything since the first day, month by month. The server adds it up once a day.
struct LifeBookPage: View {
    @Environment(AppState.self) private var app
    @State private var center = ChatNumbersCenter.shared
    private var months: [LifeBook.Month] { center.life?.months ?? [] }
    private static let kinds: [(String, String, Color, KeyPath<LifeBook.Month, Double?>)] = [
        ("Nachrichten", "message.fill", LovePalette.blue, \.messages), ("Fotos & Videos", "photo.fill", LovePalette.coral, \.photos), ("Herzgedanken", "heart.fill", LovePalette.pink, \.hearts),
        ("Momente", "sparkles", LovePalette.violet, \.moments), ("Anrufe", "phone.fill", .green, \.calls), ("Kilometer", "road.lanes", LovePalette.cyan, \.km)]
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                if let life = center.life, life.ready, !months.isEmpty {
                    VStack(spacing: 4) {
                        if let first = life.first?.rjDate { let days = (Calendar.current.dateComponents([.day], from: first, to: .now).day ?? 0) + 1; Text(days.formatted()).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit(); Text("Tage in RJ Love, seit dem \(first.formatted(.dateTime.day().month(.wide).year()))").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    }.frame(maxWidth: .infinity).loveCard()
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(Self.kinds, id: \.0) { title, symbol, tint, path in let sum = months.reduce(0) { $0 + ($1[keyPath: path] ?? 0) }; if sum >= 1 { LoveMetric(title: title, value: Int(sum).formatted(), symbol: symbol, tint: tint) } }
                    }
                    ForEach(months) { month in
                        VStack(alignment: .leading, spacing: 11) {
                            Text(ChatNumbersPage.month(month.month, wide: true)).font(.headline)
                            FlowLayout(spacing: 14) { ForEach(Self.kinds, id: \.0) { title, symbol, tint, path in if let value = month[keyPath: path], value >= 1 { HStack(spacing: 5) { Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(tint); Text(Int(value).formatted() + (title == "Kilometer" ? " km" : "")).font(.subheadline.weight(.medium)).monospacedDigit() }.accessibilityElement(children: .ignore).accessibilityLabel("\(Int(value)) \(title)") } } }
                        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
                    }
                } else if center.life != nil { ContentUnavailableView("Wird gerade zusammengestellt", systemImage: "hourglass", description: Text("Euer Server zählt das einmal am Tag. Schau gleich noch einmal vorbei.")) }
                else if app.features?.chatNumbersEnabled != true, !SurroundingsService.preview { ContentUnavailableView("Erst den Server aktualisieren", systemImage: "server.rack", description: Text("Diese Seite braucht Server 13.18.0.")) }
                else { ProgressView().padding(.top, 60) }
            }.padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 8).padding(.bottom, 34).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).navigationTitle("Seit dem ersten Tag").navigationBarTitleDisplayMode(.inline).task { await center.loadLife(app) }.accessibilityIdentifier("life-page")
    }
}
