import SwiftUI

/// A note that opens over the chat of the other one: "Ich schlafe gerade". Each of the two has at most one.
struct ChatNotice: Codable, Equatable, Identifiable {
    let id: String
    let text: String
    /// Comes again each time the chat is opened, otherwise only once.
    let repeats: Bool
    /// Seconds until it can be closed: 0, 3 or 5.
    let hold: Int
    var until: String?
    let withQuiet: Bool
    let createdAt: String
    var seenAt: String?
    var seenCount = 0
    enum CodingKeys: String, CodingKey { case id, text, repeats, hold, until; case withQuiet = "with_quiet", createdAt = "created_at", seenAt = "seen_at", seenCount = "seen_count" }
    var end: Date? { until.flatMap(ChatClock.date) }
    var running: Bool { end.map { $0 > .now } ?? true }
    /// Meant for one time and already read: it does not come again.
    var done: Bool { !repeats && seenAt != nil }
}
struct ChatNotices: Codable, Equatable { var mine: ChatNotice?; var theirs: ChatNotice? }

/// Knows both notes and decides when the one of the other opens. It never lies over something somebody is doing.
@MainActor @Observable final class NoticeCenter {
    static let shared = NoticeCenter()
    private(set) var state = ChatNotices()
    private(set) var showing: ChatNotice?
    @ObservationIgnored weak var app: AppState?
    /// Which note was already closed since the chat was opened.
    @ObservationIgnored private var closed: (id: String, at: Date)?
    @ObservationIgnored private var away = false
    @ObservationIgnored private var waiting: Task<Void, Never>?
    private static let seenKey = "rjlove.notice-seen"
    var mine: ChatNotice? { state.mine.flatMap { $0.running ? $0 : nil } }
    /// Servers before 13.13.0 know no notes.
    var enabled: Bool { app?.features?.noticeEnabled == true }

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { NoticeCenter.shared.away = true } }
    }
    func adopt(_ value: ChatNotices) {
        if state != value { withAnimation(.smooth(duration: 0.35)) { state = value } }
        // Taken back while it is being read.
        if let shown = showing, value.theirs?.id != shown.id { withAnimation(.easeOut(duration: 0.3)) { showing = nil } }
        look()
    }
    func reset() { waiting?.cancel(); waiting = nil; state = ChatNotices(); showing = nil; closed = nil }

    /// The chat was opened. Back from another page counts as well, but not within the first minute.
    func opened(_ app: AppState) {
        self.app = app
        if away || closed.map({ Date.now.timeIntervalSince($0.at) > 60 }) ?? false { closed = nil }
        away = false; look()
    }
    private var due: ChatNotice? {
        guard let note = state.theirs, note.running, closed?.id != note.id else { return nil }
        if note.repeats { return note }
        return note.seenAt == nil && UserDefaults.standard.string(forKey: Self.seenKey) != note.id ? note : nil
    }
    private var free: Bool { showing == nil && ChatStore.shared.isVisible && CelebrationStage.shared.show == nil && SurpriseStage.shared.free }
    /// Waits for a quiet moment: nobody writes, records or calls, and nothing lies above the conversation.
    private func look() {
        guard waiting == nil, due != nil else { return }
        waiting = Task {
            defer { waiting = nil }
            while !Task.isCancelled, due != nil {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, UIApplication.shared.applicationState != .background else { return }  // goes on when the app is opened
                guard free, let note = due else { continue }
                withAnimation(.spring(duration: 0.45, bounce: 0.1)) { showing = note }; Haptics.impact(.soft); return
            }
        }
    }
    func close() {
        guard let note = showing else { return }
        closed = (note.id, .now); UserDefaults.standard.set(note.id, forKey: Self.seenKey)
        withAnimation(.smooth(duration: 0.3)) { showing = nil }
        guard let api = app?.api, enabled else { return }
        Task { if let answer = try? await api.chatPost("/notice/seen", ["id": note.id], as: ChatNotices.self) { adopt(answer) } }
    }
    func save(_ body: [String: Any]) async throws {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { state.mine = ChatNotice(id: UUID().uuidString, text: body["text"] as? String ?? "", repeats: body["repeats"] as? Bool ?? false, hold: body["hold"] as? Int ?? 0, until: body["until"] as? String, withQuiet: false, createdAt: Date.now.rjISO8601); return }
        #endif
        guard let api = app?.api else { return }
        adopt(try await api.chatPost("/notice/set", body, as: ChatNotices.self))
    }
    func clear() async throws {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { withAnimation { state.mine = nil }; return }
        #endif
        guard let api = app?.api else { return }
        adopt(try await api.chatPost("/notice/clear", [:], as: ChatNotices.self))
    }
    #if DEBUG
    static func sample(_ text: String = "Mir geht’s gerade nicht so gut. Ich leg mich ein bisschen hin und melde mich, sobald ich wach bin 💗", hold: Int = 3) -> ChatNotice { ChatNotice(id: "n", text: text, repeats: true, hold: hold, until: Date.now.addingTimeInterval(7200).rjISO8601, withQuiet: false, createdAt: Date.now.addingTimeInterval(-900).rjISO8601, seenAt: Date.now.addingTimeInterval(-300).rjISO8601, seenCount: 1) }
    func preview(theirs: Bool, _ app: AppState) { self.app = app; if theirs { state.theirs = Self.sample(); look() } else { state.mine = Self.sample("Mache ein Nickerchen 😴") } }
    #endif
}

/// Lies above the whole chat, like a small card somebody left on the table.
struct NoticeOverlay: View {
    @State private var center = NoticeCenter.shared
    @Environment(AppState.self) private var app
    var body: some View {
        ZStack {
            if let note = center.showing {
                Color.black.opacity(0.28).ignoresSafeArea().contentShape(Rectangle()).transition(.opacity).accessibilityHidden(true)
                NoticeCard(note: note, name: app.partner?.displayName ?? "Schatzi") { center.close() }
                    .padding(.horizontal, 28).transition(.scale(scale: 0.9).combined(with: .opacity)).id(note.id)
            }
        }
    }
}

struct NoticeCard: View {
    let note: ChatNotice
    let name: String
    var mine = false
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var filled = 0.0
    @State private var ready = false
    @State private var tall: CGFloat = 60
    private var wait: Int { min(5, max(0, note.hold)) }
    private var when: String {
        let start = ChatClock.date(note.createdAt).map { "Seit " + CalmText.clock($0) }
        return [start, note.end.map { "bis " + CalmText.clock($0) }].compactMap { $0 }.joined(separator: " · ")
    }
    var body: some View {
        VStack(spacing: 18) {
            PartnerAvatar(name: name, size: 76, mine: mine)
                .overlay(alignment: .bottomTrailing) { Image(systemName: "heart.text.square.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(LovePalette.dusk, in: Circle()).overlay { Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2.5) }.offset(x: 6, y: 4) }
            VStack(spacing: 3) {
                Text("Notiz von \(name)").font(.headline).foregroundStyle(Color(uiColor: .secondaryLabel))
                if !when.isEmpty { Text(when).font(.footnote).foregroundStyle(Color(uiColor: .secondaryLabel)).monospacedDigit() }
            }
            ScrollView { Text(note.text).font(.system(note.text.count > 90 ? .title3 : .title2, design: .rounded).weight(.semibold)).multilineTextAlignment(.center).frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
                .scrollBounceBehavior(.basedOnSize).frame(height: min(tall, 300)).accessibilityIdentifier("notice-text")
            button
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 22).frame(maxWidth: 400)
        .background(Color(uiColor: .systemBackground).opacity(0.62), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous)).shadow(color: .black.opacity(0.16), radius: 30, y: 12)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityIdentifier("chat-notice")
        .task {
            guard wait > 0 else { filled = 1; ready = true; return }
            withAnimation(calm ? nil : .linear(duration: Double(wait))) { filled = 1 }
            try? await Task.sleep(for: .seconds(wait)); guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.25)) { ready = true }; Haptics.impact(.light)
        }
    }
    /// Grey at first. It fills up, and when it is full it can be pressed.
    private var button: some View {
        Button(action: close) {
            Text("OK").font(.headline).foregroundStyle(ready ? .white : .secondary).frame(maxWidth: .infinity).frame(height: 52)
                .background {
                    GeometryReader { space in
                        ZStack(alignment: .leading) { Color.primary.opacity(0.09); LovePalette.dusk.opacity(ready ? 1 : 0.38).frame(width: space.size.width * filled) }
                    }.clipShape(Capsule())
                }.contentShape(Capsule())
        }
        .buttonStyle(.lovePress).disabled(!ready).accessibilityLabel(ready ? "OK" : "OK, gleich möglich").accessibilityIdentifier("notice-ok")
    }
}

/// Quiet and small beneath the name: the own note is still there.
struct NoticeChip: View {
    let note: ChatNotice
    let open: () -> Void
    var body: some View {
        Button { Haptics.impact(.soft); open() } label: {
            HStack(spacing: 5) {
                Image(systemName: "heart.text.square.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(LovePalette.pink)
                Text("Deine Notiz" + (note.end.map { " bis " + CalmText.clock($0) } ?? " ist an")).font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1)
                if note.seenAt != nil { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).accessibilityLabel("Gesehen") }
            }.padding(.horizontal, 10).frame(minHeight: 30).contentShape(Capsule().inset(by: -5))
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge).glassEffect(.regular.tint(LovePalette.pink.opacity(0.08)).interactive(), in: Capsule())
        .transition(.scale(scale: 0.7).combined(with: .opacity))
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel("Deine Notiz ist an: \(note.text)").accessibilityHint("Ändern oder beenden").accessibilityIdentifier("notice-mine")
    }
}

/// The way to the note from the status and from "Ruhe & Fokus".
struct NoticeRow: View {
    @Environment(AppState.self) private var app
    @State private var center = NoticeCenter.shared
    @State private var editing = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        TimelineView(.everyMinute) { _ in
            let note = center.mine
            Button { editing = true } label: {
                HStack(spacing: 13) {
                    LoveIcon(symbol: "heart.text.square.fill", tint: LovePalette.pink, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note == nil ? "Notiz für \(name)" : note?.done == true ? "\(name) hat deine Notiz gesehen" : "Deine Notiz ist an").font(.headline)
                        Text(note.map { "„\($0.text)“" } ?? "Öffnet sich von selbst, wenn \(name) in den Chat kommt. Auch ohne Ruhezeit.").font(.subheadline).foregroundStyle(.secondary).lineLimit(note == nil ? 3 : 2).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading).loveCard().accessibilityIdentifier("notice-row")
        .sheet(isPresented: $editing) { NoticeSheet() }
    }
}

struct NoticeSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { NoticeForm { dismiss() }.padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 28) }
                .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).background(LoveBackground()).navigationTitle("Notiz für \(app.partner?.displayName ?? "Schatzi")").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }.presentationDetents([.fraction(0.8), .large]).presentationDragIndicator(.visible)
    }
}

/// Write the note, look at it, show it. Used on its own and inside "So geht’s mir".
struct NoticeForm: View {
    let done: () -> Void
    @Environment(AppState.self) private var app
    @State private var center = NoticeCenter.shared
    @AppStorage("rjlove.notice-repeats") private var repeats = true
    @AppStorage("rjlove.notice-hold") private var hold = 3
    @State private var text = ""
    @State private var length = Length.open
    @State private var busy = false
    @State private var problem: String?
    @State private var looking = false
    @FocusState private var typing: Bool
    private enum Length: Hashable { case open, quiet, keep, hours(Double) }
    private static let ideas = ["😴 Ich schlafe gerade", "🛌 Mache ein Nickerchen", "🤒 Mir geht’s nicht gut", "🌙 Brauche gerade Ruhe", "🫶 Melde mich später", "📵 Bin kurz nicht da"]
    static let longest = 200
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var clean: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var resting: Bool { app.myStatus?.isQuiet == true }
    /// The app over there is too old to show it.
    private var early: Bool { app.partner?.presence?.appVersion.map { $0.compare("13.13.0", options: .numeric) == .orderedAscending } ?? false }
    private var draft: ChatNotice { ChatNotice(id: "draft", text: clean, repeats: repeats, hold: hold, until: until?.rjISO8601, withQuiet: length == .quiet, createdAt: Date.now.rjISO8601) }
    private var until: Date? { switch length { case .open: nil; case .quiet: app.myStatus?.rest?.until; case .keep: center.mine?.end; case .hours(let hours): .now.addingTimeInterval(hours * 3600) } }
    private var lengths: [(String, Length)] {
        var list: [(String, Length)] = [("Bis ich sie beende", .open)]
        if let end = center.mine?.end, center.mine?.withQuiet != true { list.insert(("Bis " + CalmText.clock(end), .keep), at: 0) }
        if resting { list.insert(("Solange Ruhe ist", .quiet), at: 0) }
        return list + [("30 Min", .hours(0.5)), ("1 Std", .hours(1)), ("2 Std", .hours(2)), ("4 Std", .hours(4)), ("8 Std", .hours(8)), ("1 Tag", .hours(24))]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let note = center.mine { active(note) }
            words
            choice("Wie lange") {
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(lengths, id: \.1) { title, value in pill(title, length == value) { length = value } } }.padding(.horizontal, 18) }.scrollIndicators(.hidden).padding(.horizontal, -18)
            }
            choice("Wie oft") { Picker("Wie oft", selection: $repeats) { Text("Bei jedem Öffnen").tag(true); Text("Nur einmal").tag(false) }.pickerStyle(.segmented).accessibilityIdentifier("notice-repeats") }
            choice("Schließen geht") { Picker("Schließen geht", selection: $hold) { Text("Sofort").tag(0); Text("Nach 3 Sek.").tag(3); Text("Nach 5 Sek.").tag(5) }.pickerStyle(.segmented).accessibilityIdentifier("notice-hold") }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            if !center.enabled, !Self.pretending { Label("Dafür braucht euer Server das Update auf 13.13.0.", systemImage: "server.rack").font(.footnote.weight(.medium)).foregroundStyle(.secondary) }
            else if early { Label("\(name) sieht die Notiz, sobald dort die App 13.13.0 installiert ist.", systemImage: "arrow.down.app").font(.footnote.weight(.medium)).foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                Button { typing = false; looking = true } label: { Image(systemName: "eye").font(.headline).frame(width: 30).padding(.vertical, 6) }.buttonStyle(.glass).disabled(clean.isEmpty).accessibilityLabel("Ansehen").accessibilityIdentifier("notice-look")
                Button { send() } label: { Text(center.mine == nil ? "Notiz zeigen" : "Änderung übernehmen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glassProminent).tint(LovePalette.pink).disabled(clean.isEmpty || busy || !(center.enabled || Self.pretending)).accessibilityIdentifier("notice-send")
            }
        }
        .fullScreenCover(isPresented: $looking) { NoticeCard(note: draft, name: app.me?.displayName ?? "Du", mine: true) { looking = false }.padding(.horizontal, 28).frame(maxWidth: .infinity, maxHeight: .infinity).presentationBackground(.ultraThinMaterial) }
        .onAppear {
            if let note = center.mine { text = note.text; repeats = note.repeats; hold = note.hold; length = note.withQuiet ? .quiet : note.until == nil ? .open : .keep }
            else if resting { length = .quiet }
        }
    }
    private func active(_ note: ChatNotice) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.done ? "Schon gelesen, kommt nicht noch einmal" : "Gerade aktiv" + (note.end.map { " bis " + CalmText.clock($0) } ?? "")).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(note.seenAt.flatMap(ChatClock.date).map { "\(name) hat sie gesehen · " + ChatStore.when($0) } ?? "\(name) hat sie noch nicht gesehen").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Beenden", role: .destructive) { end() }.font(.subheadline.weight(.semibold)).buttonStyle(.glass).tint(.red).disabled(busy).accessibilityIdentifier("notice-end")
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Was soll \(name) wissen?", text: $text, axis: .vertical).lineLimit(2...6).focused($typing).padding(15).background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous)).accessibilityIdentifier("notice-field")
                .onChange(of: text) { _, new in if new.count > Self.longest { text = String(new.prefix(Self.longest)) } }
            if text.count > Self.longest - 40 { Text("\(text.count) von \(Self.longest)").font(.caption).foregroundStyle(.secondary).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing) }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach(Self.ideas, id: \.self) { idea in
                    Button { Haptics.selection(); text = idea; typing = false } label: { Text(idea).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: 44).background(text == idea ? LovePalette.pink.opacity(0.15) : LoveSurface.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }.buttonStyle(.lovePress)
                }
            }
        }
    }
    private func choice<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View { VStack(alignment: .leading, spacing: 9) { Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4); content() } }
    private func pill(_ title: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); act() } label: { Text(title).font(.subheadline.weight(.semibold)).monospacedDigit().padding(.horizontal, 14).padding(.vertical, 9).foregroundStyle(on ? .white : .primary).background(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress).accessibilityAddTraits(on ? .isSelected : [])
    }
    private static var pretending: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--preview")
        #else
        return false
        #endif
    }
    private func send() {
        typing = false
        var body: [String: Any] = ["text": clean, "repeats": repeats, "hold": hold]
        if length == .quiet { body["with_quiet"] = true } else if let until { body["until"] = until.rjISO8601 }
        act { try await center.save(body) }
    }
    private func end() { act { try await center.clear() } }
    private func act(_ work: @escaping () async throws -> Void) {
        busy = true; problem = nil
        Task { do { try await work(); Haptics.success(); done() } catch { problem = error.localizedDescription; Haptics.warning() }; busy = false }
    }
}
