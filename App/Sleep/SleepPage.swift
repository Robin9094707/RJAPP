import Charts
import SwiftUI

/// Sleep of both: now, one night in detail, and the nights of up to two years.
struct SleepPage: View {
    @Environment(AppState.self) private var app
    @State private var center = SleepCenter.shared
    @State private var who = SleepCenter.Who.theirs
    @State private var chosen: SleepBrief?
    @State private var days = 30
    @State private var measure = Measure.score
    @State private var touched: Date?
    @State private var shown = 10
    @State private var allTraces = false
    enum Measure: String, CaseIterable { case score = "Index", length = "Dauer" }
    private var person: SleepState.Person { center.person(who) }
    private var night: SleepBrief? { let base = chosen ?? person.night ?? history?.nights.first; return base.map { center.opened[$0.id] ?? $0 } }
    private var history: SleepHistory? { center.history(who, days: days) }
    var body: some View {
        ScrollViewReader { jump in ScrollView {
            VStack(spacing: 24) {
                if center.enabled {
                    HStack(spacing: 12) { face(.theirs); face(.mine) }
                    if !person.shared, who == .theirs { empty("\(center.name) teilt gerade keinen Schlaf.", "eye.slash.fill") }
                    else {
                        if let night { NightCard(night: night).id("night"); if night.durationPoints != nil { points(night) }; wakes(night) } else { empty(who == .mine ? "Nach deiner nächsten Nacht steht hier, wie du geschlafen hast." : "Nach der nächsten Nacht steht hier, wie \(center.name) geschlafen hat.", "moon.stars.fill") }
                        traces
                        past(jump)
                        naps
                    }
                    choices
                } else { empty("Dafür braucht euer Server das Update auf 13.17.0.", "server.rack") }
            }.padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 8).padding(.bottom, 34).frame(maxWidth: 720).frame(maxWidth: .infinity)
        } }
        .background(LoveBackground()).chatReturn().navigationTitle("Schlaf").navigationBarTitleDisplayMode(.inline)
        .task(id: who.rawValue + "\(days)" + (person.night?.id ?? "")) { if person.shared || who == .mine { await center.load(who, days: days) } }
        .task(id: night?.id) { if let night { await center.open(night, who) } }
        .task { await center.hand(); await center.backfill() }
        .refreshable { _ = await app.syncNow(showErrors: false); await center.hand(force: true) }
        .accessibilityIdentifier("sleep-page")
    }

    // Both at a glance

    private func face(_ side: SleepCenter.Who) -> some View {
        let on = who == side, value = center.person(side)
        return Button { Haptics.selection(); withAnimation(.smooth(duration: 0.3)) { who = side; chosen = nil; touched = nil; shown = 10 } } label: {
            VStack(spacing: 9) {
                Text(side == .mine ? "Du" : center.name).font(.headline).lineLimit(1).foregroundStyle(.primary)
                SleepRing(score: value.night?.score, size: 96).foregroundStyle(.primary)
                Text(value.night?.level?.title ?? " ").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(center.now(side)).font(.caption).foregroundStyle(center.nap(side) != nil ? LovePalette.violet : .secondary).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
            }.padding(.top, 15).padding(.horizontal, 8).padding(.bottom, 9).frame(maxWidth: .infinity)
                .background(LovePalette.surface.opacity(on ? 1 : 0.5), in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous).strokeBorder(LovePalette.violet.opacity(on ? 0.75 : 0), lineWidth: 2) }
                .contentShape(Rectangle())
        }.buttonStyle(.lovePress).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("sleep-" + side.rawValue)
    }

    // Who began it, who ended it

    @ViewBuilder private var traces: some View {
        let list = history?.log ?? [], running = center.nap(who)
        if running?.startedBy != nil || !list.isEmpty || person.lastNap != nil {
            LoveGroup("Wer hat’s gemerkt?") {
                if let running, running.startedBy != nil { VStack(alignment: .leading, spacing: 8) { Label("Läuft gerade", systemImage: "moon.zzz.fill").font(.subheadline.weight(.semibold)).foregroundStyle(LovePalette.violet); NapTraceLines(nap: running) } }
                let past = list.isEmpty ? [person.lastNap].compactMap { $0 } : Array(list.prefix(allTraces ? 30 : 3))
                ForEach(past) { trace in if running?.startedBy != nil || trace.id != past.first?.id { LoveRowDivider() }; row(trace) }
                if list.count > 3 { Button(allTraces ? "Weniger zeigen" : "Mehr zeigen") { withAnimation(.smooth(duration: 0.3)) { allTraces.toggle() } }.font(.subheadline.weight(.semibold)).foregroundStyle(LovePalette.violet).frame(maxWidth: .infinity, minHeight: 40) }
            }.accessibilityIdentifier("sleep-traces")
        }
    }
    private func row(_ trace: SleepTrace) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(trace.title).font(.subheadline.weight(.semibold)); Spacer(); Text(trace.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.footnote).foregroundStyle(.secondary) }
            step(trace.startedBy, SleepBy.began(trace.startedBy), trace.start)
            if let at = trace.fellAsleep, trace.startedBy == "hand" || trace.startedBy == "wrist" { step(trace.asleepBy, SleepBy.asleep(trace.asleepBy), at) }
            if let end = trace.end { step(trace.endedBy, SleepBy.ended(trace.endedBy), end) }
        }.padding(.vertical, 2)
    }
    private func step(_ by: String?, _ words: String, _ at: Date) -> some View {
        HStack(spacing: 8) { Image(systemName: SleepBy.symbol(by)).frame(width: 20).foregroundStyle(LovePalette.violet); Text(words).minimumScaleFactor(0.85).lineLimit(2); Spacer(minLength: 4); Text(SleepText.clock(at)).foregroundStyle(.secondary).monospacedDigit() }.font(.footnote).accessibilityElement(children: .combine)
    }

    // Why this index

    private func points(_ night: SleepBrief) -> some View {
        LoveGroup("So entsteht der Index", footer: "Gerechnet nach den Regeln, die Apple für seinen Schlafindex veröffentlicht hat. Apple gibt den eigenen Wert nicht an andere Apps, er kann deshalb leicht abweichen.") {
            part("Dauer", night.durationPoints, 50, "\(night.length) von \(SleepText.span(night.targetMinutes ?? 480))")
            part("Einschlafzeit", night.consistencyPoints, 30, night.consistencyPoints == nil ? "Braucht ein paar Nächte zum Vergleichen" : "Verglichen mit den letzten \(night.baselineNights ?? 0) Nächten")
            part("Ruhe", night.interruptionPoints, 20, night.awakeMinutes.map { "\(SleepText.span($0)) wach" } ?? "Dafür braucht es die Phasen der Uhr")
        }
    }
    private func part(_ title: String, _ value: Double?, _ most: Int, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) { Text(title).font(.subheadline.weight(.semibold)); Spacer(); Text(value.map { "\(Int($0.rounded())) von \(most)" } ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit() }
            Capsule().fill(LovePalette.violet.opacity(0.16)).frame(height: 7).overlay(alignment: .leading) { GeometryReader { space in Capsule().fill(LovePalette.violet).frame(width: space.size.width * min(1, max(0, (value ?? 0) / Double(most)))) } }.accessibilityHidden(true)
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }.padding(.vertical, 3).accessibilityElement(children: .combine)
    }
    @ViewBuilder private func wakes(_ night: SleepBrief) -> some View {
        let pieces = (night.segments ?? []).filter { $0.stage == .awake }.compactMap { piece in piece.start.flatMap { start in piece.end.map { (start, $0) } } }.filter { $0.1.timeIntervalSince($0.0) >= 60 }
        if !pieces.isEmpty {
            LoveGroup("Wachzeiten") {
                ForEach(pieces, id: \.0) { start, end in
                    HStack { Image(systemName: "eye.fill").font(.footnote).foregroundStyle(SleepStage.awake.glow).frame(width: 24); Text(SleepText.clock(start) + " – " + SleepText.clock(end)).monospacedDigit(); Spacer(); Text(SleepText.span(Int((end.timeIntervalSince(start) / 60).rounded()))).foregroundStyle(.secondary).monospacedDigit() }.font(.subheadline).accessibilityElement(children: .combine)
                }
            }
        }
    }

    // The nights before

    private struct Bar: Identifiable { let date: Date, value: Double, count: Int; var id: Date { date } }
    private var unit: Calendar.Component { days <= 90 ? .day : days == 365 ? .weekOfYear : .month }
    private var bars: [Bar] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: history?.nights ?? []) { night in unit == .day ? calendar.startOfDay(for: night.end) : calendar.dateInterval(of: unit, for: night.end)?.start ?? night.end }
        return groups.compactMap { date, nights in
            let values = nights.compactMap { measure == .score ? $0.score.map(Double.init) : Double($0.totalMinutes) / 60 }
            return values.isEmpty ? nil : Bar(date: date, value: values.reduce(0, +) / Double(values.count), count: values.count)
        }.sorted { $0.date < $1.date }
    }
    private func at(_ date: Date, _ bars: [Bar]) -> Bar? { bars.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }
    private func words(_ bar: Bar) -> String { measure == .score ? "\(Int(bar.value.rounded()))" : SleepText.span(Int((bar.value * 60).rounded())) }
    private func span(_ bar: Bar) -> String { unit == .day ? bar.date.formatted(.dateTime.weekday(.wide).day().month(.wide)) : unit == .month ? bar.date.formatted(.dateTime.month(.wide).year()) : "Woche ab " + bar.date.formatted(.dateTime.day().month(.wide)) }
    @ViewBuilder private func past(_ jump: ScrollViewProxy) -> some View {
        LoveGroup("Verlauf") {
            Picker("Zeitraum", selection: $days.animation(.smooth(duration: 0.3))) { Text("30 Tage").tag(30); Text("3 Monate").tag(90); Text("1 Jahr").tag(365); Text("2 Jahre").tag(730) }.pickerStyle(.segmented).accessibilityIdentifier("sleep-range")
            if let history, !history.nights.isEmpty {
                let bars = bars, picked = touched.flatMap { at($0, bars) }
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(picked.map(span) ?? "Im Schnitt").font(.footnote).foregroundStyle(.secondary)
                        Text(picked.map(words) ?? average(history.nights)).font(.title2.weight(.bold)).monospacedDigit().contentTransition(.numericText())
                    }.accessibilityElement(children: .combine)
                    Spacer()
                    Picker("Wert", selection: $measure.animation(.smooth(duration: 0.3))) { ForEach(Measure.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 160)
                }.padding(.top, 4)
                Chart(bars) { bar in
                    BarMark(x: .value("Zeit", bar.date, unit: unit), y: .value(measure.rawValue, bar.value), width: .ratio(0.72)).cornerRadius(unit == .day && days > 30 ? 1.5 : 4).foregroundStyle(LovePalette.violet.opacity(picked == nil || picked?.id == bar.id ? 1 : 0.35))
                }
                .chartYScale(domain: 0...(measure == .score ? 100 : max(10, (bars.map(\.value).max() ?? 10).rounded(.up))))
                .chartYAxis { AxisMarks(position: .trailing, values: measure == .score ? [0, 50, 100] : [0, 4, 8]) { value in AxisGridLine().foregroundStyle(Color.primary.opacity(0.1)); AxisValueLabel { if let number = value.as(Int.self) { Text(measure == .score ? "\(number)" : "\(number) h").foregroundStyle(Color.secondary) } } } }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: days <= 90 ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated).year(.twoDigits)).foregroundStyle(Color.secondary) } }
                .chartXSelection(value: $touched).frame(height: 170).sensoryFeedback(.selection, trigger: picked?.id)
                .accessibilityLabel("\(measure.rawValue) der letzten Nächte, im Schnitt \(average(history.nights))")
                facts(history.nights)
                Divider()
                ForEach(history.nights.prefix(shown)) { row($0, jump) }
                if history.nights.count > shown { Button("Mehr Nächte zeigen") { withAnimation(.smooth(duration: 0.3)) { shown += 20 } }.font(.subheadline.weight(.semibold)).foregroundStyle(LovePalette.violet).frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("sleep-more") }
            } else if center.loading { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            else if let problem = center.problem { VStack(spacing: 8) { Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center); Button("Nochmal versuchen") { Task { await center.load(who, days: days) } }.buttonStyle(.glass) }.frame(maxWidth: .infinity, minHeight: 120) }
            else { Text("Noch keine Nächte in diesem Zeitraum.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90) }
        }
    }
    private func average(_ nights: [SleepBrief]) -> String {
        let values = measure == .score ? nights.compactMap(\.score) : nights.map(\.totalMinutes)
        guard !values.isEmpty else { return "–" }
        let middle = values.reduce(0, +) / values.count
        return measure == .score ? "\(middle)" : SleepText.span(middle)
    }
    /// When the day usually ends and begins. Counted from noon, so that midnight does not disturb the average.
    private func usual(_ dates: [Date]) -> String {
        guard !dates.isEmpty else { return "–" }
        let minutes = dates.map { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); return ((c.hour ?? 0) * 60 + (c.minute ?? 0) + 720) % 1440 }
        let middle = (minutes.reduce(0, +) / minutes.count + 720) % 1440
        return String(format: "%d:%02d", middle / 60, middle % 60)
    }
    private func facts(_ nights: [SleepBrief]) -> some View {
        HStack(alignment: .top) {
            fact("Eingeschlafen", "gegen " + usual(nights.map(\.start))); fact("Aufgewacht", "gegen " + usual(nights.map(\.end))); fact("Nächte", "\(nights.count)")
        }.padding(.vertical, 2)
    }
    private func fact(_ title: String, _ value: String) -> some View { VStack(alignment: .leading, spacing: 1) { Text(title).font(.caption).foregroundStyle(.secondary); Text(value).font(.subheadline.weight(.semibold)).monospacedDigit() }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine) }
    private func row(_ value: SleepBrief, _ jump: ScrollViewProxy) -> some View {
        let on = night?.id == value.id
        return Button { Haptics.selection(); withAnimation(.smooth(duration: 0.45)) { chosen = value; jump.scrollTo("night", anchor: .top) } } label: {
            HStack(spacing: 12) {
                Text(value.score.map(String.init) ?? "–").font(.system(.subheadline, design: .rounded, weight: .bold)).monospacedDigit().foregroundStyle(on ? .white : .primary).frame(width: 40, height: 32).background(on ? AnyShapeStyle(LovePalette.violet) : AnyShapeStyle(LovePalette.violet.opacity(0.14)), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 1) { Text(value.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.subheadline.weight(.medium)).foregroundStyle(.primary); Text(value.clock).font(.caption).foregroundStyle(.secondary).monospacedDigit() }
                Spacer(minLength: 4)
                Text((value.estimated == true ? "ca. " : "") + SleepText.short(value.totalMinutes)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityHint("Zeigt diese Nacht oben")
    }
    @ViewBuilder private var naps: some View {
        if let list = history?.naps, !list.isEmpty {
            LoveGroup("Nickerchen") {
                ForEach(list.prefix(8)) { nap in
                    HStack { Text("😴"); VStack(alignment: .leading, spacing: 1) { Text(nap.start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).font(.subheadline.weight(.medium)); Text(SleepText.clock(nap.start) + " – " + SleepText.clock(nap.end)).font(.caption).foregroundStyle(.secondary).monospacedDigit() }; Spacer(); Text(SleepText.span(nap.minutes)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }.frame(minHeight: 40).accessibilityElement(children: .combine)
                }
                if list.count > 8 { Text("\(list.count) Nickerchen in diesem Zeitraum").font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }

    // Choices

    private var choices: some View {
        LoveGroup("Für mich", footer: "Echte Schlafphasen schreibt Apple erst nach dem Aufstehen. Ohne Apple Watch ist es eine Schätzung. Euer Schlaf liegt nur auf eurem Server und dient nicht der Diagnose.") {
            Toggle("Schlaf automatisch erkennen", isOn: Binding(get: { app.myStatus?.napAuto != false }, set: { on in Task { do { try await NapCenter.shared.watch(on) } catch { center.problem = error.localizedDescription } } })).accessibilityIdentifier("sleep-auto")
            Toggle("Meine Nächte mit \(center.name) teilen", isOn: Binding(get: { center.state.share }, set: { on in Task { await center.choose(share: on) } })).accessibilityIdentifier("sleep-share")
            Toggle("Morgens Bescheid bekommen", isOn: Binding(get: { center.state.report }, set: { on in Task { await center.choose(report: on) } })).accessibilityIdentifier("sleep-report")
            Divider()
            Button { Task { if await center.askHealth() { await center.hand(force: true); await center.backfill() } } } label: { Label("Schlaf aus Health erlauben", systemImage: "heart.text.square").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(LovePalette.violet)
        }.tint(.green).font(.subheadline)
    }
    private func empty(_ words: String, _ symbol: String) -> some View { VStack(spacing: 10) { Image(systemName: symbol).font(.title).foregroundStyle(LovePalette.violet); Text(words).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, minHeight: 110).loveCard() }
}

/// One night with its phases.
private struct NightCard: View {
    let night: SleepBrief
    @State private var touched: Date?
    private static let order: [SleepStage] = [.awake, .rem, .core, .deep]
    private var pieces: [SleepSegment] { (night.segments ?? []).filter { Self.order.contains($0.stage) } }
    var body: some View {
        LoveGroup(Calendar.current.isDateInToday(night.end) ? "Letzte Nacht" : "Nacht auf " + night.end.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
            HStack(alignment: .firstTextBaseline) { Text(night.length).font(.system(.title, design: .rounded, weight: .bold)).contentTransition(.numericText()); Spacer(); Text(night.clock).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            if pieces.count > 1 {
                let now = touched.flatMap { date in pieces.first { ($0.start ?? .distantFuture) <= date && date < ($0.end ?? .distantPast) } }
                Text(now.map { "\($0.stage.brief) · " + SleepText.clock($0.start ?? .now) + " – " + SleepText.clock($0.end ?? .now) } ?? "Halte die Phasen, um Uhrzeiten zu sehen").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Chart(pieces, id: \.self) { piece in
                    if let start = piece.start, let end = piece.end {
                        BarMark(xStart: .value("Beginn", start), xEnd: .value("Ende", end), y: .value("Phase", piece.stage.brief), height: .ratio(0.62)).cornerRadius(4).foregroundStyle(piece.stage.glow.opacity(now == nil || now == piece ? 1 : 0.4))
                    }
                }
                .chartYScale(domain: Self.order.map(\.brief)).chartXScale(domain: night.start...max(night.end, night.start.addingTimeInterval(60)))
                .chartYAxis(.hidden).chartPlotStyle { $0.padding(.leading, 42) }
                // The names stand exactly beside their rows.
                .chartOverlay { chart in
                    GeometryReader { space in
                        if let plot = chart.plotFrame.map({ space[$0] }) { ForEach(Self.order, id: \.self) { stage in if let y = chart.position(forY: stage.brief) { Text(stage.brief).font(.caption2.weight(.medium)).foregroundStyle(Color.secondary).frame(width: 40, alignment: .leading).position(x: 20, y: plot.minY + y) } } }
                    }.allowsHitTesting(false)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisGridLine().foregroundStyle(Color.primary.opacity(0.08)); AxisValueLabel(format: .dateTime.hour()).foregroundStyle(Color.secondary) } }
                .chartXSelection(value: $touched).frame(height: 168).accessibilityLabel("Schlafphasen dieser Nacht")
            }
            if night.deepMinutes != nil || night.remMinutes != nil {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) { tile(.deep, "Tiefschlaf", night.deepMinutes); tile(.rem, "REM-Schlaf", night.remMinutes); tile(.core, "Kernschlaf", night.coreMinutes); tile(.awake, "Wach", night.awakeMinutes) }
            }
            if night.estimated == true { Label("Geschätzt: So lange lag das iPhone still. Phasen gibt es nur mit der Apple Watch.", systemImage: "iphone.gen3").font(.footnote).foregroundStyle(.secondary) }
            else if let source = night.source, !source.isEmpty { Text("Aus Health: " + source).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func tile(_ stage: SleepStage, _ title: String, _ minutes: Int?) -> some View {
        let share = minutes.map { Double($0) / Double(max(1, night.totalMinutes + (night.awakeMinutes ?? 0))) }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) { Circle().fill(stage.glow).frame(width: 9, height: 9); Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
            Text(minutes.map(SleepText.span) ?? "–").font(.headline).monospacedDigit().minimumScaleFactor(0.8).lineLimit(1)
            if let share { Text("\(Int((share * 100).rounded())) %").font(.caption).foregroundStyle(.secondary).monospacedDigit() }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(stage.glow.opacity(0.1), in: RoundedRectangle(cornerRadius: 17, style: .continuous)).accessibilityElement(children: .combine)
    }
}
