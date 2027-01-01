import SwiftUI

/// A message that waits on the server for its time.
struct ChatPlan: Decodable, Identifiable, Equatable {
    let id: String
    let message: ChatPayload
    let hasPoster: Bool
    let startLocal, timezone: String
    let rhythm: ChatPlanTime.Rhythm
    let days: [Int]
    let until, nextAt: String?
    let paused: Bool
    let state: String
    let problem, lastSentAt: String?
    let sentCount, revision: Int
    enum CodingKeys: String, CodingKey { case id, message, timezone, days, until, paused, state, problem, revision; case hasPoster = "has_poster", startLocal = "start_local", rhythm = "repeat", nextAt = "next_at", lastSentAt = "last_sent_at", sentCount = "sent_count" }
    var time: ChatPlanTime { ChatPlanTime(startLocal: startLocal, timezone: timezone, rhythm: rhythm, days: days, until: until) }
    var next: Date? { nextAt?.rjDate }
}
struct ChatPlanAnswer: Decodable { let item: ChatPlan }

extension String { var localizedCapitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }
extension ChatPlanTime {
    static let dayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    init(_ date: Date, rhythm: Rhythm = .none, days: [Int] = [], until: Date? = nil) {
        let zone = TimeZone.current.identifier
        self.init(startLocal: Self.format(zone).string(from: date), timezone: zone, rhythm: rhythm, days: rhythm == .weekdays ? days.sorted() : [], until: rhythm == .none ? nil : until.map { Self.format(zone, "yyyy-MM-dd").string(from: $0) })
    }
    static func when(_ date: Date) -> String {
        let clock = date.formatted(date: .omitted, time: .shortened), calendar = Calendar.current
        if calendar.isDateInToday(date) { return "heute, " + clock }; if calendar.isDateInTomorrow(date) { return "morgen, " + clock }
        return date.formatted(calendar.isDate(date, equalTo: .now, toGranularity: .year) ? .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute() : .dateTime.day().month(.abbreviated).year().hour().minute())
    }
    /// "Jeden Montag und Freitag um 08:00, bis 3. März"
    var words: String {
        guard let date else { return "" }
        let clock = " um " + date.formatted(date: .omitted, time: .shortened), end = until.flatMap { Self.format(timezone, "yyyy-MM-dd").date(from: $0) }.map { ", bis " + $0.formatted(.dateTime.day().month(.wide).year()) } ?? ""
        switch rhythm {
        case .none: return Self.when(date).localizedCapitalizedFirst
        case .daily: return "Jeden Tag" + clock + end
        case .weekdays:
            let names = days == [0, 1, 2, 3, 4] ? "Montag bis Freitag" : days == [5, 6] ? "Jedes Wochenende" : days.count == 7 ? "Jeden Tag" : "Jeden " + days.map { days.count > 2 ? String(Self.dayNames[$0].prefix(2)) : Self.dayNames[$0] }.formatted(.list(type: .and))
            return names + clock + end
        case .weekly: return "Jeden " + date.formatted(.dateTime.weekday(.wide)) + clock + end
        case .monthly: let day = Calendar.current.component(.day, from: date); return "Jeden Monat am \(day)." + clock + end + (day > 28 ? ". In kürzeren Monaten am letzten Tag" : "")
        case .yearly: return "Jedes Jahr am " + date.formatted(.dateTime.day().month(.wide)) + clock + end
        }
    }
}

/// Date, time and rhythm, with quick suggestions.
struct PlanTimeForm: View {
    @Binding var date: Date
    @Binding var rhythm: ChatPlanTime.Rhythm
    @Binding var days: Set<Int>
    @Binding var ends: Bool
    @Binding var end: Date
    static func suggestions(now: Date = .now) -> [(String, String, Date)] {
        let calendar = Calendar.current
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: now)!)! }
        let weekday = (calendar.component(.weekday, from: now) + 5) % 7, hour = calendar.dateInterval(of: .minute, for: now.addingTimeInterval(3600))!.start
        var list = [("In 1 Stunde", "clock.fill", hour)]
        if at(0, 20) > now.addingTimeInterval(1800) { list.append(("Heute Abend", "moon.fill", at(0, 20))) }
        list += [("Morgen früh", "sunrise.fill", at(1, 8)), ("Morgen Abend", "moon.stars.fill", at(1, 20))]
        if weekday < 4 { list.append(("Am Wochenende", "sun.max.fill", at(5 - weekday, 10))) }
        list.append(("Nächsten Montag", "calendar", at(7 - weekday, 8)))
        return list
    }
    var body: some View {
        VStack(spacing: 18) {
            ScrollView(.horizontal) { HStack(spacing: 9) { ForEach(Self.suggestions(), id: \.0) { name, symbol, value in
                let chosen = abs(value.timeIntervalSince(date)) < 60
                Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { date = value } } label: { Label(name, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(chosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).padding(.horizontal, 14).padding(.vertical, 10).background(chosen ? AnyShapeStyle(LovePalette.pink.gradient) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress).accessibilityIdentifier("plan-" + name)
            } }.padding(.horizontal, 18) }.scrollIndicators(.hidden)
            LoveGroup(nil) {
                DatePicker("Datum", selection: $date, in: Date.now..., displayedComponents: .date).datePickerStyle(.graphical).tint(LovePalette.pink)
                Divider()
                DatePicker("Uhrzeit", selection: $date, in: Date.now..., displayedComponents: .hourAndMinute).font(.body.weight(.medium))
            }.padding(.horizontal, 18)
            LoveGroup(nil) {
                HStack { Label("Wiederholen", systemImage: "repeat").font(.body.weight(.medium)); Spacer(); Picker("Wiederholen", selection: $rhythm.animation(.smooth(duration: 0.25))) { Text("Nie").tag(ChatPlanTime.Rhythm.none); Text("Täglich").tag(ChatPlanTime.Rhythm.daily); Text("Wochentage").tag(ChatPlanTime.Rhythm.weekdays); Text("Wöchentlich").tag(ChatPlanTime.Rhythm.weekly); Text("Monatlich").tag(ChatPlanTime.Rhythm.monthly); Text("Jährlich").tag(ChatPlanTime.Rhythm.yearly) }.labelsHidden().accessibilityIdentifier("plan-rhythm") }
                if rhythm == .weekdays {
                    HStack(spacing: 5) { ForEach(0..<7, id: \.self) { day in
                        let on = days.contains(day)
                        Button { Haptics.selection(); if on { days.remove(day) } else { days.insert(day) } } label: { Text(ChatPlanTime.dayNames[day].prefix(2)).font(.subheadline.weight(.semibold)).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).frame(maxWidth: .infinity).frame(height: 40).background(on ? AnyShapeStyle(LovePalette.pink.gradient) : AnyShapeStyle(LoveSurface.inset), in: Circle()) }.buttonStyle(.lovePress).accessibilityLabel(ChatPlanTime.dayNames[day]).accessibilityAddTraits(on ? .isSelected : [])
                    } }
                }
                if rhythm != .none {
                    Divider(); Toggle("Mit Ende", isOn: $ends.animation(.smooth(duration: 0.25))).tint(.green)
                    if ends { DatePicker("Letzter Tag", selection: $end, in: date..., displayedComponents: .date) }
                }
            }.padding(.horizontal, 18)
        }
        .onChange(of: rhythm) { _, value in if value == .weekdays, days.isEmpty { days = [(Calendar.current.component(.weekday, from: date) + 5) % 7] } }
        .onChange(of: date) { _, value in if end < value { end = value } }
    }
}
/// Chooses the time for the message that is being written.
struct PlanTimeSheet: View {
    var time: ChatPlanTime?
    let choose: (ChatPlanTime?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = PlanTimeForm.suggestions().dropFirst().first?.2 ?? .now.addingTimeInterval(3600)
    @State private var rhythm = ChatPlanTime.Rhythm.none
    @State private var days: Set<Int> = []
    @State private var ends = false
    @State private var end = Date.now.addingTimeInterval(30 * 86400)
    private var value: ChatPlanTime { ChatPlanTime(date, rhythm: rhythm, days: Array(days), until: ends ? end : nil) }
    var body: some View {
        NavigationStack {
            ScrollView { PlanTimeForm(date: $date, rhythm: $rhythm, days: $days, ends: $ends, end: $end).padding(.vertical, 14) }.background(LoveBackground()).navigationTitle("Senden planen").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                    if time != nil { ToolbarItem(placement: .topBarTrailing) { Button("Nicht planen") { choose(nil); dismiss() } } }
                }
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 8) {
                        if rhythm != .none { Text(value.words).font(.footnote.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                        Button { Haptics.success(); choose(value); dismiss() } label: { Text(rhythm == .none ? "Für " + ChatPlanTime.when(date) + " planen" : "Regelmäßig planen").font(.headline).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(rhythm == .weekdays && days.isEmpty).accessibilityIdentifier("plan-confirm")
                    }.padding(.horizontal, 18).padding(.bottom, 6)
                }
        }.onAppear { if let time, let start = time.date { date = max(start, .now); rhythm = time.rhythm; days = Set(time.days); if let last = time.until.flatMap({ ChatPlanTime.format(time.timezone, "yyyy-MM-dd").date(from: $0) }) { ends = true; end = last } } }
    }
}

/// Everything that is planned. Only its owner ever sees it.
struct PlansPage: View {
    @Environment(AppState.self) private var app
    @State private var editing: ChatPlan?
    @State private var removing: ChatPlan?
    @State private var sending: ChatPlan?
    @State private var busy: String?
    @State private var error: String?
    private var store: ChatStore { ChatStore.shared }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        let moving = ChatSender.shared.items.filter { $0.plan != nil }
        List {
            if !moving.isEmpty { Section { ForEach(moving) { item in pending(item) } } header: { Text("Noch auf diesem iPhone") } footer: { Text("Sobald es auf eurem Server liegt, wird es auch gesendet, wenn dieses iPhone aus ist.") } }
            let single = store.plans.filter { $0.rhythm == .none }, regular = store.plans.filter { $0.rhythm != .none }
            if !single.isEmpty { Section("Einmal") { ForEach(single) { row($0) } } }
            if !regular.isEmpty { Section("Regelmäßig") { ForEach(regular) { row($0) } } }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Geplant").navigationBarTitleDisplayMode(.inline)
            .overlay { if store.plans.isEmpty, moving.isEmpty { ContentUnavailableView("Nichts geplant", systemImage: "calendar.badge.clock", description: Text("Schreib im Chat etwas und halte den Senden-Knopf gedrückt. Dort findest du „Planen“. \(name) sieht davon nichts.")) } }
            .sheet(item: $editing) { PlanEditor(plan: $0) }
            .confirmationDialog("Geplante Nachricht löschen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { plan in Button("Löschen", role: .destructive) { Task { await remove(plan) } } } message: { plan in Text(plan.rhythm == .none ? "Sie wird dann nicht gesendet." : "Auch alle weiteren Termine entfallen.") }
            .confirmationDialog("Jetzt an \(name) senden?", isPresented: Binding(get: { sending != nil }, set: { if !$0 { sending = nil } }), titleVisibility: .visible, presenting: sending) { plan in Button("Jetzt senden") { Task { await sendNow(plan) } } } message: { plan in Text(plan.rhythm == .none ? "Danach ist sie nicht mehr geplant." : "Die weiteren Termine bleiben.") }
            .alert("Das hat nicht geklappt", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
            .task { ChatStore.shared.watch(app) }.onDisappear { ChatStore.shared.unwatch() }
    }
    private func picture(_ payload: ChatPayload, _ id: String) -> some View {
        Group {
            if let item = payload.items.first, item.visual || item.kind == .sticker { ChatThumb(item: item, message: ChatMessage(id: id, ownerID: store.me, date: .now, payload: payload)).overlay { if item.kind == .video { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white).shadow(radius: 3) } } }
            else { Image(systemName: payload.place != nil ? "mappin" : payload.items.first?.kind == .audio ? "waveform" : payload.items.first?.kind == .file ? "doc.fill" : "text.bubble.fill").font(.title3.weight(.semibold)).foregroundStyle((store.theme.painted(payload.color) ?? store.theme).ink).frame(maxWidth: .infinity, maxHeight: .infinity).background((store.theme.painted(payload.color) ?? store.theme).gradient) }
        }.frame(width: 50, height: 50).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func pending(_ item: OutboxItem) -> some View {
        HStack(spacing: 13) {
            picture(item.payload, item.id)
            VStack(alignment: .leading, spacing: 3) { Text(item.payload.summary).lineLimit(2); Text(item.failure ?? item.plan?.words ?? "").font(.footnote).foregroundStyle(item.failure == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)) }
            Spacer(minLength: 0)
            if item.failure != nil { Button("Erneut") { ChatSender.shared.retry(item.id) }.buttonStyle(.glass) } else { ProgressView(value: ChatSender.shared.progress[item.id] ?? 0).progressViewStyle(.circular) }
        }.swipeActions { Button("Löschen", systemImage: "trash", role: .destructive) { ChatSender.shared.discard(item.id) } }
    }
    private func row(_ plan: ChatPlan) -> some View {
        Button { editing = plan } label: {
            HStack(spacing: 13) {
                picture(plan.message, plan.id)
                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.message.summary).font(.body).foregroundStyle(Color.primary).lineLimit(2).multilineTextAlignment(.leading)
                    if let problem = plan.problem, plan.state == "failed" { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
                    else { Text(plan.paused ? "Angehalten" : plan.next.map { plan.rhythm == .none ? ChatPlanTime.when($0).localizedCapitalizedFirst : "Nächstes Mal " + ChatPlanTime.when($0) } ?? "").font(.footnote.weight(.semibold)).foregroundStyle(plan.paused ? AnyShapeStyle(.secondary) : AnyShapeStyle(LovePalette.pink)).contentTransition(.opacity) }
                    if plan.rhythm != .none { Text(plan.time.words).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
                VStack(spacing: 5) { if busy == plan.id { ProgressView() }; if plan.message.silent == true { Image(systemName: "bell.slash.fill") }; if plan.message.effect != nil { Image(systemName: "sparkles") }; if plan.paused { Image(systemName: "pause.fill") } }.font(.caption).foregroundStyle(.secondary)
                Menu { choices(plan) } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 34, height: 40).contentShape(Rectangle()) }.accessibilityLabel("Mehr").accessibilityIdentifier("plan-more")
            }.contentShape(Rectangle()).opacity(plan.paused ? 0.7 : 1)
        }.buttonStyle(.plain).contextMenu { choices(plan) }
            .swipeActions(edge: .trailing) { Button("Löschen", systemImage: "trash", role: .destructive) { removing = plan }; Button(plan.paused ? "Fortsetzen" : "Anhalten", systemImage: plan.paused ? "play.fill" : "pause.fill") { Task { await change(plan, "pause", ["paused": !plan.paused]) } }.tint(.orange) }
            .swipeActions(edge: .leading) { Button("Jetzt senden", systemImage: "paperplane.fill") { sending = plan }.tint(LovePalette.blue) }
    }
    @ViewBuilder private func choices(_ plan: ChatPlan) -> some View {
        Button("Ändern", systemImage: "pencil") { editing = plan }
        Button("Jetzt senden", systemImage: "paperplane.fill") { sending = plan }
        Button(plan.paused ? "Fortsetzen" : "Anhalten", systemImage: plan.paused ? "play.fill" : "pause.fill") { Task { await change(plan, "pause", ["paused": !plan.paused]) } }
        if plan.rhythm != .none { Button("Nächsten Termin auslassen", systemImage: "forward.end.fill") { Task { await change(plan, "skip", [:]) } } }
        Button("Löschen", systemImage: "trash", role: .destructive) { removing = plan }
    }
    private func change(_ plan: ChatPlan, _ action: String, _ body: [String: Any]) async {
        busy = plan.id; defer { busy = nil }
        do { store.adopt(try await app.api.chatPost("/scheduled/\(plan.id)/\(action)", body, as: ChatPlanAnswer.self).item); Haptics.selection() } catch { self.error = error.localizedDescription }
    }
    private func sendNow(_ plan: ChatPlan) async {
        struct Answer: Decodable { let message: ChatMessage }
        busy = plan.id; defer { busy = nil }
        do { store.arrived(try await app.api.chatPost("/scheduled/\(plan.id)/send", ["message_id": UUID().uuidString], as: Answer.self).message); if plan.rhythm == .none { store.dropPlan(plan.id) }; Haptics.success() } catch { self.error = error.localizedDescription }
    }
    private func remove(_ plan: ChatPlan) async {
        struct Answer: Decodable { let removed: Bool }
        do { _ = try await app.api.execute(try app.api.request(path: "/v1/chat/scheduled/\(plan.id)", method: "DELETE"), as: Answer.self); store.dropPlan(plan.id); Haptics.impact(.light) } catch { self.error = error.localizedDescription }
    }
}
struct PlanEditor: View {
    let plan: ChatPlan
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var payload: ChatPayload
    @State private var text: String
    @State private var date: Date
    @State private var rhythm: ChatPlanTime.Rhythm
    @State private var days: Set<Int>
    @State private var ends: Bool
    @State private var end: Date
    @State private var painting = false
    @State private var saving = false
    @State private var error: String?
    init(plan: ChatPlan) {
        self.plan = plan
        _payload = State(initialValue: plan.message); _text = State(initialValue: plan.message.words)
        _date = State(initialValue: plan.next ?? plan.time.date ?? .now.addingTimeInterval(3600)); _rhythm = State(initialValue: plan.rhythm); _days = State(initialValue: Set(plan.days))
        let last = plan.until.flatMap { ChatPlanTime.format(plan.timezone, "yyyy-MM-dd").date(from: $0) }
        _ends = State(initialValue: last != nil); _end = State(initialValue: last ?? .now.addingTimeInterval(30 * 86400))
    }
    private var store: ChatStore { ChatStore.shared }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    LoveGroup("Nachricht") {
                        TextField("Text", text: $text, axis: .vertical).lineLimit(1...8).accessibilityIdentifier("plan-text")
                        if !payload.items.isEmpty {
                            ScrollView(.horizontal) { HStack(spacing: 9) { ForEach(payload.items, id: \.assetID) { item in
                                Group { if item.visual || item.kind == .sticker { ChatThumb(item: item, message: ChatMessage(id: plan.id, ownerID: store.me, date: .now, payload: payload)) } else { VStack(spacing: 5) { Image(systemName: item.kind == .audio ? "waveform" : "doc.fill").font(.title3); Text(item.name ?? "Datei").font(.caption2).lineLimit(1) }.padding(6).frame(maxWidth: .infinity, maxHeight: .infinity).background(LoveSurface.inset) } }
                                    .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(alignment: .topTrailing) { if payload.items.count > 1 || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button { withAnimation { payload.attachments = payload.items.filter { $0.assetID != item.assetID } } } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: Circle()).padding(5) }.buttonStyle(.plain).accessibilityLabel("Anhang entfernen") } }
                            } } }.scrollIndicators(.hidden)
                        }
                        Divider(); Toggle(isOn: Binding(get: { payload.silent == true }, set: { payload.silent = $0 ? true : nil })) { Label("Still senden", systemImage: "bell.slash.fill") }.tint(.green)
                        Divider(); Button { painting = true } label: { HStack { Label("Farbe und Effekt", systemImage: "paintpalette.fill").foregroundStyle(Color.primary); Spacer(); Text(payload.effectTitle ?? (payload.color == nil ? "Keine" : "Farbig")).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) } }.buttonStyle(.plain)
                    }.padding(.horizontal, 18)
                    PlanTimeForm(date: $date, rhythm: $rhythm, days: $days, ends: $ends, end: $end)
                }.padding(.vertical, 14)
            }.scrollDismissesKeyboard(.interactively).background(LoveBackground()).navigationTitle("Geplantes ändern").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Sichern") { Task { await save() } }.disabled(saving || rhythm == .weekdays && days.isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && payload.items.isEmpty && payload.place == nil).accessibilityIdentifier("plan-save") }
                }
                .alert("Das hat nicht geklappt", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK", role: .cancel) {} } message: { Text(error ?? "") }
                .fullScreenCover(isPresented: $painting) { ChatEffectPicker(text: text, theme: store.theme, attachment: nil, wantsEffect: payload.effect != nil, start: ChatSendWish(effect: payload.playable, custom: payload.customEffect, color: payload.color), choosing: true) { wish in painting = false; payload.effect = wish.effect?.rawValue; payload.customEffect = wish.custom; payload.color = wish.color } }
        }
    }
    private func save() async {
        saving = true; defer { saving = false }
        var fresh = payload; let words = text.trimmingCharacters(in: .whitespacesAndNewlines); fresh.text = words.isEmpty ? nil : words
        if let looks = payload.formats { let next = ChatSpans.follow(looks, from: plan.message.words, to: words); fresh.formats = next.isEmpty ? nil : next }
        if fresh.attachments?.isEmpty == true { fresh.attachments = nil }
        var body: [String: Any] = ["revision": plan.revision]
        do {
            if fresh != plan.message { body["message"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fresh)) }
            // The first day of a rhythm stays as it was unless the time was really touched.
            let time = ChatPlanTime(date, rhythm: rhythm, days: Array(days), until: ends ? end : nil)
            let untouched = plan.next.map { abs($0.timeIntervalSince(date)) < 1 } ?? false
            if !untouched || time.rhythm != plan.rhythm || time.days != plan.days || time.until != plan.until {
                var values = time.body; if plan.rhythm != .none, time.rhythm == plan.rhythm, plan.timezone == time.timezone, plan.next.map({ Calendar.current.isDate($0, inSameDayAs: date) }) ?? false { values["start_local"] = plan.startLocal.prefix(10) + time.startLocal.dropFirst(10) }  // "every 31st" stays that way
                body.merge(values) { _, new in new }
            }
            if body.count > 1 { store.adopt(try await app.api.chatPost("/scheduled/\(plan.id)/edit", body, as: ChatPlanAnswer.self).item) }
            Haptics.success(); dismiss()
        } catch { self.error = error.localizedDescription; Haptics.warning() }
    }
}
/// The small sign in the chat that something is planned.
struct PlanChip: View {
    let theme: ChatTheme
    let open: () -> Void
    var body: some View {
        let count = ChatStore.shared.planCount
        if count > 0 {
            Button(action: open) { Label("\(count) geplant", systemImage: "calendar.badge.clock").font(.caption.weight(.semibold)).foregroundStyle(theme.tint).padding(.horizontal, 12).padding(.vertical, 7).contentShape(Capsule()) }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: Capsule()).transition(.scale(scale: 0.7).combined(with: .opacity)).accessibilityIdentifier("chat-plans")
        }
    }
}
