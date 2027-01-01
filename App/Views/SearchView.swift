import SwiftUI

struct FoundItem: Decodable, Identifiable, Hashable {
    struct Place: Decodable, Hashable { let latitude, longitude: Double }
    let id, kind, group: String
    var ownerID, date, title, text, assetID, mediaKind: String?
    var picture: Bool?
    var place: Place?
    enum CodingKeys: String, CodingKey { case id, kind, group, date, title, text, picture, place; case ownerID = "owner_id", assetID = "asset_id", mediaKind = "media_kind" }
}
private struct FoundPage: Decodable { let results: [FoundItem]; let counts: [String: Int]?; let hasMore: Bool?; enum CodingKeys: String, CodingKey { case results, counts; case hasMore = "has_more" } }

enum FoundGroup: String, CaseIterable, Identifiable {
    case message, voice, photo, video, link, file, fart, moment, place, date, diary, more
    var id: String { rawValue }
    var title: String { switch self { case .message: "Nachrichten"; case .voice: "Stimmen"; case .photo: "Fotos"; case .video: "Videos"; case .link: "Links"; case .file: "Dokumente"; case .fart: "Fürze"; case .moment: "Momente"; case .place: "Orte"; case .date: "Termine"; case .diary: "Tagebuch"; case .more: "Mehr" } }
    var symbol: String { switch self { case .message: "text.bubble.fill"; case .voice: "waveform"; case .photo: "photo.fill"; case .video: "video.fill"; case .link: "link"; case .file: "doc.fill"; case .fart: "wind"; case .moment: "photo.stack"; case .place: "mappin.and.ellipse"; case .date: "calendar"; case .diary: "book.pages.fill"; case .more: "sparkles" } }
    var tint: Color { switch self { case .fart, .diary, .voice: LovePalette.violet; case .place, .date: LovePalette.cyan; case .file, .link, .photo, .video: LovePalette.blue; default: LovePalette.pink } }
}

/// One search for everything: the conversation, everything shared, every function and every setting. It needs no AI.
struct SearchView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var typing = true
    @State private var group: FoundGroup?
    @State private var span = Span.all
    @State private var from = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var until = Date.now
    @State private var found: [FoundItem] = []
    @State private var counts: [String: Int] = [:]
    @State private var more = false
    @State private var loading = false
    @State private var failure: String?
    @State private var asked = ""
    @State private var topics: [ChatTopic] = []
    @AppStorage("rjlove.search-recent") private var recent = ""
    private enum Span: String, CaseIterable { case all = "Jederzeit", today = "Heute", week = "Letzte 7 Tage", month = "Letzte 30 Tage", year = "Dieses Jahr", custom = "Zeitraum wählen" }
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var functions: [FunctionEntry] { group == nil && span == .all ? Array(FunctionEntry.find(words).prefix(6)) : [] }
    private var active: Bool { words.count > 1 || group != nil || span != .all }
    private var key: String { [words, group?.rawValue ?? "", span.rawValue, span == .custom ? "\(from.timeIntervalSince1970)\(until.timeIntervalSince1970)" : ""].joined(separator: "|") }

    var body: some View {
        NavigationStack {
            List {
                if active || !words.isEmpty { results } else { suggestions }
            }
            .task { if app.features?.tagsEnabled == true { topics = (try? await app.api.topics()) ?? [] } }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(LoveBackground())
            .safeAreaBar(edge: .top, spacing: 0) { filters }
            .searchable(text: $text, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always), prompt: "Alles durchsuchen")
            .navigationTitle("Suchen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
            .task(id: key) {
                guard active else { found = []; counts = [:]; more = false; failure = nil; return }
                try? await Task.sleep(for: .milliseconds(260)); if !Task.isCancelled { await load(0) }
            }
            .onSubmit(of: .search) { remember() }
            #if DEBUG
            .onAppear { if let given = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--search=") }) { text = String(given.dropFirst(9)) } }
            #endif
        }
    }

    private var filters: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Menu { Picker("Zeitraum", selection: $span) { ForEach(Span.allCases, id: \.self) { Text($0.rawValue).tag($0) } } } label: { chip(span == .all ? "Zeitraum" : span == .custom ? "Eigener Zeitraum" : span.rawValue, "calendar", span != .all) }.accessibilityIdentifier("search-time")
                    ForEach(FoundGroup.allCases) { item in
                        Button { withAnimation(.easeOut(duration: 0.15)) { group = group == item ? nil : item } } label: { chip(item.title + (counts[item.rawValue].map { $0 > 0 ? " \($0)" : "" } ?? ""), item.symbol, group == item) }.accessibilityAddTraits(group == item ? .isSelected : []).accessibilityIdentifier("search-" + item.rawValue)
                    }
                }.buttonStyle(.plain).padding(.horizontal, 16)
            }.scrollIndicators(.hidden)
            if span == .custom {
                HStack { DatePicker("Von", selection: $from, in: ...until, displayedComponents: .date).labelsHidden(); Text("bis"); DatePicker("Bis", selection: $until, in: from...Date.now, displayedComponents: .date).labelsHidden() }.font(.subheadline)
            }
        }.padding(.vertical, 8)
    }
    private func chip(_ title: String, _ symbol: String, _ on: Bool) -> some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1).fixedSize().padding(.horizontal, 13).padding(.vertical, 8).foregroundStyle(on ? .white : .primary).background(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(LoveSurface.card), in: Capsule()).contentShape(Capsule())
    }

    @ViewBuilder private var suggestions: some View {
        let last = recent.split(separator: "\n").map(String.init)
        if !last.isEmpty {
            Section { ForEach(last, id: \.self) { item in Button { text = item } label: { Label(item, systemImage: "clock.arrow.circlepath").foregroundStyle(Color.primary) } } } header: { HStack { Text("Zuletzt gesucht"); Spacer(); Button("Leeren") { recent = "" }.font(.footnote) } }
        }
        if !topics.isEmpty { Section("Themen") { ForEach(topics.prefix(6)) { topic in Button { text = topic.name } label: { Label { HStack { Text(topic.name).foregroundStyle(Color.primary); Spacer(); Text("\(topic.count)").foregroundStyle(.secondary).monospacedDigit() } } icon: { Image(systemName: "tag.fill").foregroundStyle(LovePalette.violet) } }.accessibilityIdentifier("search-topic") } } }
        Section("Vorschläge") {
            ForEach(["studio", "map", "timeline", "moments", "diary", "walkie", "s-delivery", "widgets"], id: \.self) { id in if let entry = FunctionEntry.all.first(where: { $0.id == id }) { function(entry) } }
        }
        Section { Label("Such nach Worten, auch mit Tippfehlern, oder wähle oben nur eine Art oder einen Zeitraum.", systemImage: "lightbulb").font(.footnote).foregroundStyle(.secondary) }
    }
    @ViewBuilder private var results: some View {
        if !functions.isEmpty { Section("Funktionen & Einstellungen") { ForEach(functions) { function($0) } } }
        let own = privatePages
        if !own.isEmpty { Section("Nur auf diesem iPhone") { ForEach(own) { page in Button { remember(); app.open(.diary) } label: { row(page.title, page.text, page.day.isEmpty ? nil : DiaryDay.date(page.day), "lock.fill", LovePalette.violet) } } } }
        if !found.isEmpty {
            Section(group?.title ?? "Gefunden") {
                ForEach(found) { item in Button { remember(); app.openOriginal(item.kind, item.id) } label: { self.item(item) }.accessibilityIdentifier("found-" + item.kind) }
                if more { Button("Mehr laden") { Task { await load(found.count) } }.disabled(loading) }
            }
        } else if loading || asked != key { if active { HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear) } }
        else if functions.isEmpty, own.isEmpty, failure == nil { ContentUnavailableView.search(text: words).listRowBackground(Color.clear) }
        if let failure { Section { Label(failure, systemImage: "wifi.slash").font(.footnote).foregroundStyle(.secondary) } }
    }
    private func function(_ entry: FunctionEntry) -> some View { Button { remember(); app.open(entry.place) } label: { SettingsLine(title: entry.title, symbol: entry.symbol, tint: entry.tint) }.accessibilityIdentifier("function-" + entry.id) }
    private func item(_ item: FoundItem) -> some View {
        let kind = FoundGroup(rawValue: item.group) ?? .more, who = item.ownerID == app.me?.id ? "Du" : app.partner?.displayName ?? "Schatzi"
        return row(item.title?.isEmpty == false ? item.title! : kind.title, item.text, item.date?.rjDate, kind.symbol, kind.tint, who: item.ownerID == nil ? nil : who, picture: item.picture == true ? "/v1/moments/\(item.id)/thumbnail" : nil)
    }
    private func row(_ title: String, _ detail: String?, _ date: Date?, _ symbol: String, _ tint: Color, who: String? = nil, picture: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let picture { ChatEventPicture(path: picture).frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 9)) }
            else { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint).frame(width: 40, height: 40).background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(2)
                if let detail, !detail.isEmpty, detail != title { Text(marked(detail)).font(.subheadline).foregroundStyle(Color.secondary).lineLimit(3) }
                Text([who, date?.formatted(.dateTime.day().month(.abbreviated).year().hour().minute())].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Color(uiColor: .tertiaryLabel))
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }.contentShape(Rectangle())
    }
    /// The words that were looked for stand out.
    private func marked(_ text: String) -> AttributedString {
        var line = AttributedString(text)
        for word in words.split(separator: " ") where word.count > 1 { if let range = line.range(of: String(word), options: [.caseInsensitive, .diacriticInsensitive]) { line[range].foregroundColor = .primary; line[range].font = .subheadline.weight(.semibold) } }
        return line
    }

    /// Private pages exist only on this iPhone. They are never sent to the server for a search, and a locked diary stays closed.
    private var privatePages: [DiaryPage] {
        guard words.count > 1, group == nil || group == .diary, span == .all, !DiaryLock.enabled else { return [] }
        let wanted = FuzzyWords.words(words)
        return Array(app.diaryPages().filter { $0.visibility == .privateOnly && FuzzyWords.score(wanted, in: FuzzyWords.words($0.title + " " + $0.text)) > 0 }.prefix(5))
    }
    private func remember() {
        guard words.count > 1 else { return }
        recent = ([words] + recent.split(separator: "\n").map(String.init).filter { $0.caseInsensitiveCompare(words) != .orderedSame }).prefix(6).joined(separator: "\n")
    }
    private var range: (Date?, Date?) {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        switch span {
        case .all: return (nil, nil)
        case .today: return (today, nil)
        case .week: return (calendar.date(byAdding: .day, value: -7, to: today), nil)
        case .month: return (calendar.date(byAdding: .day, value: -30, to: today), nil)
        case .year: return (calendar.dateInterval(of: .year, for: .now)?.start, nil)
        case .custom: return (calendar.startOfDay(for: from), calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: until)))
        }
    }
    private func load(_ offset: Int) async {
        let wanted = key; loading = true; defer { if wanted == key { loading = false } }
        do {
            var page: FoundPage
            if app.features?.searchEnabled == true {
                var parts = ["q": words, "offset": String(offset)]
                if let group { parts["kinds"] = group.rawValue }
                if let start = range.0 { parts["from"] = ChatClock.text(start) }; if let end = range.1 { parts["to"] = ChatClock.text(end) }
                page = try await app.api.find(parts)
            } else { page = try await older(offset) }
            guard wanted == key, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { found = (offset == 0 ? [] : found) + page.results.filter { new in offset == 0 || !found.contains { $0.id == new.id } }; counts = page.counts ?? counts; more = page.hasMore ?? false; failure = nil; asked = wanted }
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }
            found = local(); counts = [:]; more = false; asked = wanted; failure = "Keine Verbindung zum Server. Du siehst nur, was auf diesem iPhone liegt."
        }
    }
    /// Servers before 13.0 only search messages; the rest comes from what this iPhone already has.
    private func older(_ offset: Int) async throws -> FoundPage {
        var list = offset == 0 ? local() : [], more = false
        if words.count > 1, group == nil || group == .message, app.features?.messengerEnabled == true {
            let page = try await app.api.chat("/search", ["q": words, "offset": String(offset)], as: ChatFindings.self)
            let known = Set(list.map(\.id)); list += page.messages.filter { inside($0.date) && !known.contains($0.id) }.map(Self.item); more = page.hasMore
        }
        return FoundPage(results: list, counts: nil, hasMore: more)
    }
    private func inside(_ date: Date?) -> Bool { let (start, end) = range; guard start != nil || end != nil else { return true }; guard let date else { return false }; return date >= start ?? .distantPast && date < end ?? .distantFuture }
    private static func item(_ message: ChatMessage) -> FoundItem { FoundItem(id: message.id, kind: "chat", group: "message", ownerID: message.ownerID, date: message.createdAt, title: "Nachricht", text: message.payload.effect == "ink" ? "Geheimtinte" : message.payload.words.isEmpty ? message.payload.transcript ?? message.payload.summary : message.payload.shownWords) }
    private func local() -> [FoundItem] {
        let wanted = FuzzyWords.words(words)
        func fits(_ text: String) -> Bool { wanted.isEmpty || FuzzyWords.score(wanted, in: FuzzyWords.words(text)) > 0 }
        var list: [FoundItem] = []
        for message in ChatStore.shared.messages.reversed() where !message.deleted && message.payload.effect != "ink" && fits(message.payload.shownWords + " " + (message.payload.transcript ?? "") + " " + message.payload.items.compactMap(\.name).joined(separator: " ")) {
            var item = Self.item(message); if let first = message.payload.items.first { item = FoundItem(id: item.id, kind: "chat", group: first.kind == .audio ? "voice" : first.kind == .video ? "video" : first.kind == .file ? "file" : first.visual ? "photo" : "message", ownerID: item.ownerID, date: item.date, title: message.payload.summary, text: item.text) }
            list.append(item)
        }
        for clip in app.farts where fits(clip.title + " " + clip.caption + " " + clip.category + " furz") { list.append(FoundItem(id: clip.id, kind: "fart", group: "fart", ownerID: clip.ownerID, date: clip.recordedAt ?? clip.createdAt, title: clip.title, text: clip.caption)) }
        let groups: [RecordKind: String] = [.moment: "moment", .instant: "moment", .calendar: "date", .reminder: "date", .milestone: "date", .geofence: "place", .diary: "diary", .ritual: "diary", .note: "more", .wish: "more", .coupon: "more", .gratitude: "more", .checkin: "more", .poop: "more"]
        for record in app.records { if let group = groups[record.kind], fits([record.payload.title, record.payload.text, record.payload.message, record.payload.caption].compactMap { $0 }.joined(separator: " ")) { list.append(FoundItem(id: record.id, kind: record.kind.rawValue, group: group, ownerID: record.ownerID, date: record.createdAt, title: record.payload.title ?? record.payload.caption, text: record.payload.text ?? record.payload.message)) } }
        return Array(list.filter { inside($0.date?.rjDate) && (group == nil || $0.group == group!.rawValue) }.sorted { ($0.date ?? "") > ($1.date ?? "") }.prefix(80))
    }
}
private extension APIClient {
    func find(_ query: [String: String]) async throws -> FoundPage {
        var call = try request(path: "/v1/search", method: "GET")
        var parts = URLComponents(url: call.url!, resolvingAgainstBaseURL: false)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        call.url = parts.url
        return try await execute(call, as: FoundPage.self)
    }
}
