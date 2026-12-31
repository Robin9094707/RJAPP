import SwiftUI

/// Every photo and video the two sent each other, along the days. Each person arranges it as they like.
struct ChatMediaTimeline: View {
    @Environment(AppState.self) private var app
    @AppStorage("rjlove.timeline-span") private var span = "month"
    @AppStorage("rjlove.timeline-columns") private var columns = 3
    @AppStorage("rjlove.timeline-times") private var times = false
    @State private var kind = Kind.all
    @State private var owner: String?
    @State private var until: Date?
    @State private var picking = false
    @State private var day = Date.now
    @State private var found: [ChatViewerItem] = []
    @State private var groups: [Group_] = []
    @State private var count = 0
    @State private var more = false
    @State private var loading = false
    @State private var failed = false
    @State private var viewing: ChatViewerItem?
    private enum Kind: String, CaseIterable { case all = "Alle", photos = "Fotos", videos = "Videos" }
    private struct Group_: Identifiable { let id: Date; let title: String; var items: [ChatViewerItem] }
    private var partner: String { app.partner?.displayName ?? "Schatzi" }
    private var request: String { "\(until?.timeIntervalSince1970 ?? 0)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            controls
            if groups.isEmpty {
                if loading || more { ProgressView().frame(maxWidth: .infinity).padding(40) }
                else { ContentUnavailableView(failed ? "Keine Verbindung" : "Hier ist noch nichts", systemImage: failed ? "wifi.slash" : "photo.on.rectangle", description: Text(failed ? "Zieh nach unten oder öffne die Seite noch einmal." : "Fotos und Videos aus eurem Chat sammeln sich hier von selbst.")) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), alignment: .leading, spacing: 3, pinnedViews: .sectionHeaders) {
                ForEach(groups) { group in
                    Section { ForEach(group.items) { tile($0) } } header: { header(group) }
                }
            }
            if more, !groups.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(12).onAppear { Task { await load() } }.id(count) }
        }
        .task(id: request) { await fresh() }
        .onChange(of: span) { _, _ in arrange() }.onChange(of: kind) { _, _ in arrange(); Task { await fill() } }.onChange(of: owner) { _, _ in arrange(); Task { await fill() } }
        .fullScreenCover(item: $viewing) { item in ChatViewer(items: groups.flatMap(\.items), selection: item.id) }
        .sheet(isPresented: $picking) {
            NavigationStack {
                DatePicker("Bis zu diesem Tag", selection: $day, in: ...Date.now, displayedComponents: .date).datePickerStyle(.graphical).padding().frame(maxHeight: .infinity, alignment: .top)
                    .navigationTitle("Zu einem Tag").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Neueste") { until = nil; picking = false } }; ToolbarItem(placement: .confirmationAction) { Button("Zeigen", systemImage: "checkmark") { until = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: day)); picking = false } } }
            }.presentationDetents([.medium, .large])
        }
        .accessibilityIdentifier("chat-timeline")
    }
    private var controls: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Art", selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Von", selection: $owner) { Text("Von euch beiden").tag(String?.none); Text("Von dir").tag(app.me?.id); Text("Von " + partner).tag(app.partner?.id) }
            } label: { chip(owner == nil ? kind.rawValue : kind.rawValue + (owner == app.me?.id ? " · du" : " · " + partner), "line.3.horizontal.decrease") }.accessibilityIdentifier("timeline-filter")
            Menu {
                Picker("Ordnen nach", selection: $span) { Text("Tage").tag("day"); Text("Monate").tag("month"); Text("Jahre").tag("year") }
                Picker("Größe", selection: $columns) { Text("Groß").tag(2); Text("Mittel").tag(3); Text("Klein").tag(5) }
                Toggle("Datum auf den Bildern", isOn: $times)
            } label: { chip("Ansicht", "slider.horizontal.3") }.accessibilityIdentifier("timeline-look")
            Spacer(minLength: 0)
            if app.features?.tagsEnabled == true { Button { picking = true } label: { chip(until == nil ? "Datum" : day.formatted(.dateTime.day().month(.twoDigits).year(.twoDigits)), "calendar") }.accessibilityIdentifier("timeline-date") }
        }.buttonStyle(.plain)
    }
    private func chip(_ title: String, _ symbol: String) -> some View { Label(title, systemImage: symbol).font(.subheadline.weight(.medium)).lineLimit(1).foregroundStyle(Color.primary).padding(.horizontal, 13).padding(.vertical, 9).background(LoveSurface.card, in: Capsule()) }
    private func header(_ group: Group_) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(group.title).font(.headline); Spacer(); Text("\(group.items.count)").font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary) }
            .padding(.horizontal, 12).padding(.vertical, 8).background(.regularMaterial, in: Capsule()).padding(.top, 8).padding(.bottom, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    private func tile(_ item: ChatViewerItem) -> some View {
        Button { viewing = item } label: {
            ChatThumb(item: item.attachment, message: item.message, small: columns > 2).aspectRatio(1, contentMode: .fill)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 3) {
                        if times { Text(item.message.date.formatted(columns > 3 ? .dateTime.day().month(.defaultDigits) : .dateTime.day().month(.defaultDigits).hour().minute())) }
                        Spacer(minLength: 0)
                        if item.attachment.kind == .video { Image(systemName: "play.fill"); if columns < 5, let seconds = item.attachment.duration { Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))) } }
                    }.font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2).padding(6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel((item.attachment.kind == .video ? "Video" : "Foto") + " von \(item.message.ownerID == app.me?.id ? "dir" : partner), " + item.message.date.formatted(date: .long, time: .shortened))
    }

    // MARK: Loading

    private func fresh() async { found = []; count = 0; more = true; failed = false; groups = []; loading = false; await load(); await fill() }
    /// A filter can leave a page nearly empty; then the next ones follow at once.
    private func fill() async { var tries = 0; while more, !failed, !Task.isCancelled, tries < 12, groups.reduce(0, { $0 + $1.items.count }) < 24 { tries += 1; await load() } }
    private func load() async {
        guard more, !loading else { return }
        loading = true; defer { loading = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview"), !ProcessInfo.processInfo.arguments.contains("--ui-test-server") { found = ChatStore.shared.messages.reversed().flatMap(Self.pictures); more = false; arrange(); return }
        #endif
        let asked = request, begin = count
        var query = ["kind": "media", "offset": String(begin)]; if let until { query["until"] = until.rjISO8601 }
        do {
            let page = try await app.api.chat("/shared", query, as: ChatFindings.self)
            guard asked == request, begin == count else { return }
            // Something new in between moves the pages by one: nothing may appear twice.
            let known = Set(found.map(\.id)); count += page.messages.count; more = page.hasMore; failed = false
            found += page.messages.flatMap(Self.pictures).filter { !known.contains($0.id) }
        } catch {
            guard asked == request, !Task.isCancelled else { return }
            more = false; failed = found.isEmpty
        }
        arrange()
    }
    static func pictures(_ message: ChatMessage) -> [ChatViewerItem] { message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } }
    private func arrange() {
        let calendar = Calendar.current, unit: Calendar.Component = span == "day" ? .day : span == "year" ? .year : .month
        var result: [Group_] = []
        for item in found where (owner == nil || item.message.ownerID == owner) && (kind == .all || (kind == .videos) == (item.attachment.kind == .video)) {
            let start = calendar.dateInterval(of: unit, for: item.message.date)?.start ?? item.message.date
            if result.last?.id == start { result[result.count - 1].items.append(item) } else { result.append(Group_(id: start, title: title(start), items: [item])) }
        }
        groups = result
    }
    private func title(_ date: Date) -> String {
        switch span {
        case "year": return date.formatted(.dateTime.year())
        case "day":
            if Calendar.current.isDateInToday(date) { return "Heute" }; if Calendar.current.isDateInYesterday(date) { return "Gestern" }
            return date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        default: return date.formatted(.dateTime.month(.wide).year())
        }
    }
}
