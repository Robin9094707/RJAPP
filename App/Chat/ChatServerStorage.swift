import SwiftUI

/// What the two keep on their own server. It has nothing to do with the small copies on this iPhone.
struct ServerStorage: Decodable, Equatable {
    struct Share: Decodable, Equatable { let photos, videos, voice, farts, files, other, total: Int64
        func bytes(_ part: Part) -> Int64 { switch part { case .photos: photos; case .videos: videos; case .voice: voice; case .farts: farts; case .files: files; case .other: other } } }
    enum Part: String, CaseIterable, Identifiable { case photos = "Fotos", videos = "Videos", voice = "Sprachnachrichten", farts = "Fürze", files = "Dateien", other = "Übriges"; var id: String { rawValue }
        var color: Color { switch self { case .photos: LovePalette.pink; case .videos: LovePalette.violet; case .voice: LovePalette.blue; case .farts: .green; case .files: LovePalette.coral; case .other: Color(chatRGB: 0x8A8F9C) } } }
    let users: [String: Share]
    let freeBytes, totalBytes: Int64?
    enum CodingKeys: String, CodingKey { case users; case freeBytes = "free_bytes", totalBytes = "total_bytes" }
}
func storageText(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

struct StoredMedium: Decodable, Identifiable, Equatable {
    let assetID: String
    let videoID: String?
    let kind: ChatAttachment.Kind
    let name, mime, preview: String?
    let width, height, duration: Double?
    let recordID, ownerID, createdAt: String
    let size: Int64
    let hasPoster: Bool
    let messages: Int
    let usedIn: [String]
    enum CodingKeys: String, CodingKey { case kind, name, mime, preview, width, height, duration, size, messages; case assetID = "asset_id", videoID = "video_id", recordID = "record_id", ownerID = "owner_id", createdAt = "created_at", hasPoster = "has_poster", usedIn = "used_in" }
    var id: String { assetID }
    var attachment: ChatAttachment { ChatAttachment(assetID: assetID, kind: kind, videoID: videoID, name: name, mime: mime, preview: preview, width: width, height: height, size: Double(size), duration: duration) }
    var message: ChatMessage { var payload = ChatPayload(); payload.attachments = [attachment]; var message = ChatMessage(id: recordID, ownerID: ownerID, date: ChatClock.date(createdAt) ?? .distantPast, payload: payload); message.hasPoster = hasPoster; return message }
    var places: String? { usedIn.isEmpty ? nil : usedIn.map { ["moment": "Moment", "bereal": "BeReal", "diary": "Tagebuch", "group": "Chat zu dritt", "album": "Album", "background": "Chat-Hintergrund", "document": "Dokumente", "radio": "Funk", "planned": "Geplantes"][$0] ?? "andere Stelle" }.formatted(.list(type: .and)) }
}

@MainActor @Observable final class ServerStorageModel {
    static let shared = ServerStorageModel()
    private(set) var overview: ServerStorage?
    @ObservationIgnored private var loading = false
    func load(_ app: AppState) async {
        guard app.features?.storageEnabled == true, !loading else { return }
        loading = true; defer { loading = false }
        if let value = try? await app.api.execute(try app.api.request(path: "/v1/storage", method: "GET"), as: ServerStorage.self), value != overview { withAnimation(.smooth(duration: 0.4)) { overview = value } }
    }
    func take(_ value: ServerStorage) { withAnimation(.smooth(duration: 0.4)) { overview = value } }
}

/// The bar of one person, in the colours of its parts.
private struct StorageBar: View {
    let name: String
    let share: ServerStorage.Share
    let most: Int64
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(name).font(.subheadline.weight(.semibold)); Spacer(); Text(storageText(share.total)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).contentTransition(.numericText()) }
            GeometryReader { room in
                let parts = ServerStorage.Part.allCases.filter { share.bytes($0) > 0 }, width = max(12, room.size.width * Double(share.total) / Double(max(1, most)))
                HStack(spacing: 2) { ForEach(parts) { part in Rectangle().fill(part.color.gradient).frame(width: max(3, (width - 2 * Double(parts.count - 1)) * Double(share.bytes(part)) / Double(max(1, share.total)))) } }
                    .frame(width: width, alignment: .leading).clipShape(Capsule())
            }.frame(height: 14).background(LoveSurface.inset, in: Capsule())
        }.accessibilityElement(children: .combine)
    }
}
struct ServerStorageSummary: View {
    let storage: ServerStorage
    @Environment(AppState.self) private var app
    var body: some View {
        let people = [(app.me?.id, "Du"), (app.partner?.id, app.partner?.displayName ?? "Schatzi")].compactMap { id, name in id.flatMap { storage.users[$0] }.map { (name, $0) } }, most = people.map(\.1.total).max() ?? 1
        VStack(alignment: .leading, spacing: 16) {
            ForEach(people, id: \.0) { StorageBar(name: $0.0, share: $0.1, most: most) }
            table(people)
            if let free = storage.freeBytes, let total = storage.totalBytes, total > 0 {
                Divider()
                HStack(spacing: 12) { Image(systemName: "externaldrive.fill").font(.title3).foregroundStyle(LovePalette.blue); VStack(alignment: .leading, spacing: 1) { Text("\(storageText(free)) frei").font(.subheadline.weight(.semibold)).contentTransition(.numericText()); Text("von \(storageText(total)) auf eurem Server").font(.footnote).foregroundStyle(.secondary) }; Spacer(minLength: 0) }
            }
        }
    }
    /// Who needs how much for what.
    private func table(_ people: [(String, ServerStorage.Share)]) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow { Text("").gridColumnAlignment(.leading); ForEach(people, id: \.0) { Text($0.0).lineLimit(1).font(.caption.weight(.semibold)).foregroundStyle(.secondary) } }
            ForEach(ServerStorage.Part.allCases) { part in
                GridRow {
                    HStack(spacing: 8) { Circle().fill(part.color).frame(width: 9, height: 9); Text(part.rawValue).font(.footnote).lineLimit(1).minimumScaleFactor(0.75); Spacer(minLength: 0) }
                    ForEach(people, id: \.0) { person in Text(person.1.bytes(part) == 0 ? "–" : storageText(person.1.bytes(part))).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).contentTransition(.numericText()) }
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
/// In the chat profile.
struct ServerStorageCard: View {
    @Environment(AppState.self) private var app
    var body: some View {
        if app.features?.storageEnabled == true {
            LoveGroup("Auf eurem Server") {
                if let storage = ServerStorageModel.shared.overview { ServerStorageSummary(storage: storage) } else { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30) }
                Divider()
                Button { app.open(.serverStorage) } label: { HStack { Label("Größte Medien ansehen und aufräumen", systemImage: "square.stack.3d.up.fill").font(.subheadline.weight(.medium)); Spacer(minLength: 4); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.frame(minHeight: 34).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityIdentifier("partner-server-storage")
            }.task(id: app.storageByUser) { await ServerStorageModel.shared.load(app) }
        }
    }
}

struct ServerStoragePage: View {
    private enum Kind: String, CaseIterable, Identifiable { case all = "Alles", photo = "Fotos", video = "Videos", voice = "Stimmen", file = "Dateien"; var id: String { rawValue }; var key: String { switch self { case .all: "all"; case .photo: "photo"; case .video: "video"; case .voice: "voice"; case .file: "file" } } }
    private struct Page: Decodable { let items: [StoredMedium]; let count: Int; let bytes: Int64; let hasMore: Bool; enum CodingKeys: String, CodingKey { case items, count, bytes; case hasMore = "has_more" } }
    @Environment(AppState.self) private var app
    @State private var kind = Kind.all
    @State private var owner = ""
    @State private var byDate = false
    @State private var items: [StoredMedium] = []
    @State private var count = 0
    @State private var bytes: Int64 = 0
    @State private var more = false
    @State private var loading = true
    @State private var failed = false
    @State private var choosing = false
    @State private var chosen: [String: StoredMedium] = [:]
    @State private var viewing: ChatViewerItem?
    @State private var asking = false
    @State private var note: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    private var filter: String { kind.key + owner + (byDate ? "d" : "s") }
    private var sum: Int64 { chosen.values.reduce(0) { $0 + $1.size } }
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                if let storage = ServerStorageModel.shared.overview { ServerStorageSummary(storage: storage).loveCard() }
                Label("Hier geht es nur um euren Server. Die kleinen Kopien auf diesem iPhone stellst du unter „Speicher auf dem iPhone“ ein.", systemImage: "info.circle.fill").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                filters
                if items.isEmpty { empty } else {
                    LazyVStack(spacing: 0) { ForEach(items) { item in row(item); if item.id != items.last?.id { Divider().padding(.leading, 78) } } }.padding(.horizontal, 14).padding(.vertical, 5).loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
                    if more { ProgressView().padding().onAppear { Task { await load(fresh: false) } } }
                }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(LoveBackground()).chatReturn().navigationTitle("Serverspeicher").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(choosing ? "Fertig" : "Auswählen") { withAnimation(.smooth(duration: 0.25)) { choosing.toggle(); if !choosing { chosen = [:] } } }.disabled(items.isEmpty).accessibilityIdentifier("storage-choose") } }
        .safeAreaInset(edge: .bottom) { if choosing { bar.transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .task(id: filter) { await load(fresh: true) }
        .task(id: app.storageByUser) { await ServerStorageModel.shared.load(app); if !loading, !items.isEmpty { await load(fresh: true, quiet: true) } }
        .task { ChatStore.shared.watch(app) }.onDisappear { ChatStore.shared.unwatch() }
        .fullScreenCover(item: $viewing) { ChatViewer(items: [$0], selection: $0.id) }
        .sheet(isPresented: $asking) { StorageFarewell(items: Array(chosen.values), name: name) { answer in items.removeAll { chosen[$0.id] != nil }; chosen = [:]; choosing = false; note = answer; Task { await load(fresh: true, quiet: true) } } }
        .alert("Aufgeräumt", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) { Button("OK", role: .cancel) {} } message: { Text(note ?? "") }
    }
    private var filters: some View {
        VStack(spacing: 11) {
            Picker("Art", selection: $kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            HStack {
                Menu { Picker("Person", selection: $owner) { Text("Von euch beiden").tag(""); Text("Von dir").tag(app.me?.id ?? "-"); Text("Von \(name)").tag(app.partner?.id ?? "-") } } label: { chip(owner.isEmpty ? "Von euch beiden" : owner == app.me?.id ? "Von dir" : "Von \(name)", "person.2.fill") }
                Menu { Picker("Sortieren", selection: $byDate) { Text("Größte zuerst").tag(false); Text("Neueste zuerst").tag(true) } } label: { chip(byDate ? "Neueste zuerst" : "Größte zuerst", "arrow.up.arrow.down") }
                Spacer(minLength: 0)
            }
            if count > 0 { Text("\(count) Medien · \(storageText(bytes))").font(.footnote.monospacedDigit()).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).contentTransition(.numericText()) }
        }
    }
    private func chip(_ title: String, _ symbol: String) -> some View { Label(title, systemImage: symbol).font(.footnote.weight(.semibold)).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 8).background(LoveSurface.card, in: Capsule()) }
    @ViewBuilder private var empty: some View {
        if loading { ProgressView().padding(50) }
        else if failed { ContentUnavailableView { Label("Gerade nicht erreichbar", systemImage: "wifi.exclamationmark") } actions: { Button("Erneut laden") { Task { await load(fresh: true) } }.buttonStyle(.glass) } }
        else { ContentUnavailableView("Hier ist nichts", systemImage: "tray", description: Text("In dieser Auswahl liegt nichts auf eurem Server.")) }
    }
    private func row(_ item: StoredMedium) -> some View {
        let on = chosen[item.id] != nil
        return Button {
            if choosing { Haptics.selection(); withAnimation(.smooth(duration: 0.2)) { chosen[item.id] = on ? nil : item } }
            else if item.attachment.visual { viewing = ChatViewerItem(message: item.message, index: 0) } else { app.openOriginal("chat", item.recordID) }
        } label: {
            HStack(spacing: 12) {
                if choosing { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary)).contentTransition(.symbolEffect(.replace)) }
                Group {
                    if item.attachment.visual || item.kind == .sticker { ChatThumb(item: item.attachment, message: item.message).overlay { if item.kind == .video { Image(systemName: "play.fill").font(.footnote).foregroundStyle(.white).shadow(radius: 3) } } }
                    else { Image(systemName: item.kind == .audio ? "waveform" : "doc.fill").font(.title3).foregroundStyle(item.kind == .audio ? LovePalette.blue : LovePalette.coral).frame(maxWidth: .infinity, maxHeight: .infinity).background(LoveSurface.inset) }
                }.frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.kind == .file ? item.name ?? "Datei" : title(item)).font(.body).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.8)
                    Text((item.ownerID == app.me?.id ? "Du" : name) + " · " + (ChatClock.date(item.createdAt) ?? .now).formatted(.dateTime.day().month(.abbreviated).year())).font(.footnote).foregroundStyle(.secondary)
                    if let places = item.places { Label("Auch in: " + places, systemImage: "link").font(.caption).foregroundStyle(.orange).lineLimit(1) }
                }
                Spacer(minLength: 0); Text(storageText(item.size)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("storage-item")
    }
    private func title(_ item: StoredMedium) -> String { switch item.kind { case .image: "Foto"; case .live: "Live Photo"; case .gif: "GIF"; case .sticker: "Sticker"; case .video: "Video" + (item.duration.map { " · " + Duration.seconds($0).formatted(.time(pattern: .minuteSecond)) } ?? ""); case .audio: "Sprachnachricht" + (item.duration.map { " · " + Duration.seconds($0).formatted(.time(pattern: .minuteSecond)) } ?? ""); case .file: "Datei" } }
    private var bar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) { Text(chosen.isEmpty ? "Nichts ausgewählt" : chosen.count == 1 ? "1 ausgewählt" : "\(chosen.count) ausgewählt").font(.subheadline.weight(.semibold)); Text(storageText(sum)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary) }.contentTransition(.numericText())
            Spacer()
            Button("Löschen …", systemImage: "trash.fill", role: .destructive) { asking = true }.buttonStyle(.glassProminent).tint(.red).disabled(chosen.isEmpty).accessibilityIdentifier("storage-delete")
        }.padding(.horizontal, 20).padding(.vertical, 12).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 14).padding(.bottom, 6)
    }
    private func load(fresh: Bool, quiet: Bool = false) async {
        guard app.features?.storageEnabled == true else { loading = false; return }
        if fresh, !quiet { loading = true; items = [] }
        defer { loading = false }
        do {
            var call = try app.api.request(path: "/v1/storage/media", method: "GET"), url = URLComponents(url: call.url!, resolvingAgainstBaseURL: false)!
            url.queryItems = [URLQueryItem(name: "kind", value: kind.key), URLQueryItem(name: "owner", value: owner), URLQueryItem(name: "sort", value: byDate ? "date" : "size"), URLQueryItem(name: "offset", value: String(fresh ? 0 : items.count)), URLQueryItem(name: "limit", value: String(quiet ? max(60, min(200, items.count)) : 60))]; call.url = url.url
            let page = try await app.api.execute(call, as: Page.self); guard !Task.isCancelled else { return }
            withAnimation(quiet ? .smooth(duration: 0.3) : nil) { if fresh { items = page.items } else { let known = Set(items.map(\.id)); items += page.items.filter { !known.contains($0.id) } }; count = page.count; bytes = page.bytes; more = page.hasMore }
            if fresh { let there = Set(items.map(\.id)); if !page.hasMore, filter == "alls" { chosen = chosen.filter { there.contains($0.key) } } }
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }
}

/// Several clear words one after the other before anything is gone for good.
private struct StorageFarewell: View {
    let items: [StoredMedium]
    let name: String
    let done: (String) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var working = false
    @State private var error: String?
    private var size: Int64 { items.reduce(0) { $0 + $1.size } }
    private var shared: [StoredMedium] { items.filter { !$0.usedIn.isEmpty } }
    private struct Word { let symbol: String, tint: Color, title: String, text: String }
    private var words: [Word] {
        [Word(symbol: "iphone.slash", tint: LovePalette.blue, title: "Kein iPhone-Speicher", text: "Das gibt keinen iPhone-Speicher frei, sondern nur Platz auf eurem Server. Die kleinen Kopien auf dem iPhone räumst du an einer anderen Stelle auf."),
         Word(symbol: "heart.text.square.fill", tint: LovePalette.pink, title: "Habt ihr darüber gesprochen?", text: "Danach sind diese Medien für euch beide weg. Sprich es am besten vorher mit deinem Lieblingsmenschen ab. Die Nachrichten selbst bleiben mit einem kleinen Hinweis stehen.")]
        + (shared.isEmpty ? [] : [Word(symbol: "link", tint: .orange, title: shared.count == 1 ? "1 Medium wird noch gebraucht" : "\(shared.count) Medien werden noch gebraucht", text: "Verwendet in: " + Set(shared.compactMap(\.places)).sorted().joined(separator: "; ") + ". Dort bleiben sie erhalten und verschwinden nur aus dem Chat. Ihr Platz wird deshalb nicht frei.")])
        + [Word(symbol: "trash.fill", tint: .red, title: items.count == 1 ? "1 Medium löschen?" : "\(items.count) Medien löschen?", text: "Zusammen \(storageText(size)). Das lässt sich nicht rückgängig machen.")]
    }
    var body: some View {
        let word = words[min(step, words.count - 1)], last = step >= words.count - 1
        VStack(spacing: 18) {
            HStack(spacing: 6) { ForEach(words.indices, id: \.self) { Capsule().fill($0 <= step ? word.tint : Color.secondary.opacity(0.25)).frame(width: $0 == step ? 26 : 10, height: 6) } }.padding(.top, 34).accessibilityLabel("Hinweis \(step + 1) von \(words.count)")
            Spacer(minLength: 0)
            VStack(spacing: 16) {
                Image(systemName: word.symbol).font(.system(size: 38, weight: .semibold)).foregroundStyle(.white).frame(width: 88, height: 88).background(word.tint.gradient, in: Circle())
                Text(word.title).font(.title2.bold()).multilineTextAlignment(.center)
                Text(word.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if let error { Label(error, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange) }
            }.id(step).transition(.asymmetric(insertion: .offset(x: 50).combined(with: .opacity), removal: .offset(x: -50).combined(with: .opacity)))
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                Button { if last { Task { await delete() } } else { Haptics.impact(.light); withAnimation(.smooth(duration: 0.3)) { step += 1 } } } label: { Group { if working { ProgressView().tint(.white) } else { Text(last ? "Endgültig löschen" : "Verstanden, weiter").font(.headline) } }.frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(last ? .red : word.tint).controlSize(.large).disabled(working).accessibilityIdentifier("storage-next")
                Button("Abbrechen") { dismiss() }.buttonStyle(.glass).controlSize(.large).disabled(working)
            }
        }.padding(.horizontal, 26).padding(.bottom, 18).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).interactiveDismissDisabled(working)
    }
    private func delete() async {
        struct Answer: Decodable { let removed: Int; let freed_bytes: Int64; let kept: [String] }
        working = true; error = nil; defer { working = false }
        do {
            var removed = 0, freed: Int64 = 0, kept = 0
            for part in stride(from: 0, to: items.count, by: 400).map({ Array(items[$0..<min(items.count, $0 + 400)]) }) {
                let body = try JSONSerialization.data(withJSONObject: ["asset_ids": part.map(\.assetID), "confirmed": true])
                let answer = try await app.api.execute(try app.api.request(path: "/v1/storage/delete", method: "POST", body: body), as: Answer.self)
                removed += answer.removed; freed += answer.freed_bytes; kept += answer.kept.count
                for item in part { ChatMedia.shared.forget(item.message) }
            }
            Haptics.success(); dismiss()
            done((removed == 1 ? "1 Medium" : "\(removed) Medien") + " aus dem Chat gelöscht, \(storageText(freed)) auf eurem Server frei." + (kept == 0 ? "" : kept == 1 ? " 1 bleibt an einer anderen Stelle erhalten." : " \(kept) bleiben an anderen Stellen erhalten."))
        } catch { self.error = error.localizedDescription; Haptics.warning() }
    }
}

/// What stays in a message where a medium was.
struct ChatGoneNote: View {
    let removed: [ChatPayload.Removed]
    let mine: Bool
    let partner: String
    var body: some View {
        Label(ChatPayload.gone(removed), systemImage: "externaldrive.badge.xmark").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading).padding(.horizontal, 12).padding(.vertical, 8)
            .overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
            .accessibilityHint("Gelöscht von " + (removed.last?.by == ChatStore.shared.me ? "dir" : partner)).accessibilityIdentifier("chat-gone")
    }
}
