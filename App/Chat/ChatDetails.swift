import PhotosUI
import SwiftUI

/// Behind the header: profile, map, everything shared, search, look and storage.
struct ChatDetailsView: View {
    let jump: (String) -> Void
    var start: Tab? = nil
    enum Tab: String, CaseIterable, Identifiable { case media = "Fotos & Videos", links = "Links", files = "Dateien", audio = "Stimmen", places = "Orte", pinned = "Angeheftet"; var id: String { rawValue }
        var key: String { switch self { case .media: "media"; case .links: "links"; case .files: "files"; case .audio: "audio"; case .places: "places"; case .pinned: "pinned" } }
        var symbol: String { switch self { case .media: "photo.fill"; case .links: "link"; case .files: "doc.fill"; case .audio: "waveform"; case .places: "mappin"; case .pinned: "pin.fill" } } }
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var tab = Tab.media
    @State private var found: [ChatMessage] = []
    @State private var more = false
    @State private var loading = false
    @State private var viewing: ChatViewerItem?
    @State private var document: ChatDocument?
    @State private var searching = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) { PartnerAvatar(name: name, size: 92); Text(name).font(.loveDisplay(28)); if let status = app.partner?.presence?.visibleStatus { Text(status).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }; if let address = ChatWhereabouts.shared.address, app.partner?.presence?.locationSharing == true { Label(address, systemImage: "location.fill").font(.footnote).foregroundStyle(.secondary) } }.frame(maxWidth: .infinity)
                    HStack(spacing: 10) { quick("Profil", "person.fill") { PartnerProfileView() }; quick("Karte", "map.fill") { PartnerMapView() }; quick("Design", "paintpalette.fill") { ChatLookView() }; Button { searching = true } label: { quickLabel("Suchen", "magnifyingglass") }.buttonStyle(.lovePress) }
                    if let audio = app.partner?.presence?.audio { AudioDeviceCard(audio: audio, music: app.partner?.presence?.music, name: name, updated: app.partner?.presence?.updatedAt?.rjDate) }
                    VStack(alignment: .leading, spacing: 14) {
                        ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(Tab.allCases) { item in Button { tab = item } label: { Label(item.rawValue, systemImage: item.symbol).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).foregroundStyle(tab == item ? .white : .primary).background(tab == item ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress) } } }.scrollIndicators(.hidden).scrollClipDisabled()
                        shared
                    }
                    NavigationLink { ChatStorageView() } label: { HStack { Label("Speicher auf diesem iPhone", systemImage: "internaldrive.fill"); Spacer(); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }.loveCard() }.buttonStyle(.plain)
                }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }.background(LoveBackground()).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
                .task(id: tab) { await load(fresh: true) }.onAppear { if let start { tab = start } }
                .fullScreenCover(item: $viewing) { item in ChatViewer(items: pictures, selection: item.id) }
                .sheet(item: $document) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
                .sheet(isPresented: $searching) { ChatSearchView { id in searching = false; dismiss(); jump(id) } }
        }
    }
    private var pictures: [ChatViewerItem] { found.flatMap { message in message.payload.items.indices.filter { message.payload.items[$0].visual }.map { ChatViewerItem(message: message, index: $0) } } }
    private func quickLabel(_ title: String, _ symbol: String) -> some View { VStack(spacing: 7) { Image(systemName: symbol).font(.title3).foregroundStyle(LovePalette.pink).frame(height: 24); Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary) }.frame(maxWidth: .infinity).padding(.vertical, 13).loveGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous)) }
    private func quick<Goal: View>(_ title: String, _ symbol: String, @ViewBuilder goal: @escaping () -> Goal) -> some View { NavigationLink { goal() } label: { quickLabel(title, symbol) }.buttonStyle(.lovePress) }
    @ViewBuilder private var shared: some View {
        if found.isEmpty { if loading { ProgressView().frame(maxWidth: .infinity).padding(40) } else { ContentUnavailableView("Hier ist noch nichts", systemImage: tab.symbol, description: Text("Was ihr euch schickt, sammelt sich hier von selbst.")) } }
        else if tab == .media {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) { ForEach(pictures) { item in Button { viewing = item } label: { ChatThumb(item: item.attachment, message: item.message).aspectRatio(1, contentMode: .fill).overlay(alignment: .bottomTrailing) { if item.attachment.kind == .video { Image(systemName: "play.fill").font(.caption).foregroundStyle(.white).shadow(radius: 2).padding(7) } }.contentShape(Rectangle()) }.buttonStyle(.plain) } }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            moreButton
        } else {
            LazyVStack(spacing: 0) { ForEach(found) { message in
                Button { if tab == .files, let item = message.payload.items.first(where: { $0.kind == .file }) { Task { do { document = ChatDocument(url: try await ChatMedia.shared.named(item, api: app.api)) } catch { app.alert = AppAlert(title: "Datei", message: error.localizedDescription) } } } else { dismiss(); jump(message.id) } } label: { ChatResultRow(message: message, name: name) }.buttonStyle(.plain)
                if message.id != found.last?.id { Divider().padding(.leading, 52) }
            } }.padding(.horizontal, 14).padding(.vertical, 4).loveGlass(in: RoundedRectangle(cornerRadius: LoveMetrics.cardRadius, style: .continuous))
            moreButton
        }
    }
    @ViewBuilder private var moreButton: some View { if more { Button("Mehr laden") { Task { await load(fresh: false) } }.buttonStyle(.glass).frame(maxWidth: .infinity).disabled(loading) } }
    private func load(fresh: Bool) async {
        loading = true; defer { loading = false }; if fresh { found = []; more = false }
        guard let page = try? await app.api.chat("/shared", ["kind": tab.key, "offset": String(found.count)], as: ChatFindings.self), !Task.isCancelled else { return }
        found += page.messages; more = page.hasMore
    }
}
struct ChatResultRow: View {
    let message: ChatMessage
    let name: String
    var body: some View {
        HStack(spacing: 13) {
            if let item = message.payload.items.first, item.visual || item.kind == .sticker { ChatThumb(item: item, message: message).frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 10)) }
            else { Image(systemName: message.payload.place != nil ? "mappin.circle.fill" : message.payload.items.first?.kind == .audio ? "waveform" : message.payload.items.first?.kind == .file ? "doc.fill" : message.payload.text?.contains("http") == true ? "link" : "text.bubble.fill").font(.title3).foregroundStyle(LovePalette.pink).frame(width: 40, height: 40).background(LovePalette.pink.opacity(0.12), in: RoundedRectangle(cornerRadius: 10)) }
            VStack(alignment: .leading, spacing: 2) { Text(message.payload.effect == "ink" ? "Geheimtinte" : message.payload.summary).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading); Text((message.ownerID == ChatStore.shared.me ? "Du" : name) + " · " + message.date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute())).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(.vertical, 10).contentShape(Rectangle())
    }
}
struct ChatSearchView: View {
    let jump: (String) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var found: [ChatMessage] = []
    @State private var more = false
    @State private var searched = false
    @State private var typing = true
    var body: some View {
        NavigationStack {
            List { ForEach(found) { message in Button { jump(message.id) } label: { ChatResultRow(message: message, name: app.partner?.displayName ?? "Schatzi") }.buttonStyle(.plain) }; if more { Button("Mehr laden") { Task { await load(from: found.count) } } } }.listStyle(.plain)
                .overlay { if found.isEmpty { if searched { ContentUnavailableView.search(text: text) } else { ContentUnavailableView("Im ganzen Verlauf suchen", systemImage: "magnifyingglass", description: Text("Auch in Nachrichten, die nicht auf diesem iPhone liegen.")) } } }
                .searchable(text: $text, isPresented: $typing, placement: .navigationBarDrawer(displayMode: .always), prompt: "Wörter oder Dateinamen").navigationTitle("Suchen").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
                .task(id: text) { guard text.trimmingCharacters(in: .whitespaces).count > 1 else { found = []; searched = false; more = false; return }; try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { await load(from: 0) } }
        }
    }
    private func load(from offset: Int) async { guard let page = try? await app.api.chat("/search", ["q": text, "offset": String(offset)], as: ChatFindings.self), !Task.isCancelled else { return }; found = (offset == 0 ? [] : found) + page.messages; more = page.hasMore; searched = true }
}

struct ChatLookView: View {
    @Environment(AppState.self) private var app
    @State private var draft = ChatStore.shared.theme
    @State private var first = Color.blue
    @State private var second = Color.purple
    @State private var choosing = false
    @State private var saving = false
    @State private var saver: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ZStack { ChatBackdrop(theme: draft); VStack(spacing: 7) { sample("Na, wie gefällt dir das?", false); sample("Sieht richtig schön aus 💗", true); sample("Bleibt so!", false) }.padding(18) }.frame(height: 232).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.primary.opacity(0.08)) }
                Label("Gilt sofort für euch beide.", systemImage: "heart.fill").font(.footnote).foregroundStyle(.secondary)
                LoveSectionTitle("Farbe der Blasen")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74))], spacing: 14) {
                    ForEach(ChatTheme.presets) { preset in choice(preset.name, draft.theme == preset.id) { Circle().fill(LinearGradient(colors: preset.colors.map(Color.init(chatRGB:)), startPoint: .top, endPoint: .bottom)) } act: { draft.theme = preset.id; draft.bubble = nil; draft.bubble2 = nil; apply() } }
                    choice("Eigene", draft.theme == "custom") { Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center)) } act: { custom() }
                }
                if draft.theme == "custom" { VStack { ColorPicker("Oben", selection: $first, supportsOpacity: false); ColorPicker("Unten", selection: $second, supportsOpacity: false) }.loveCard().onChange(of: first) { _, _ in custom() }.onChange(of: second) { _, _ in custom() } }
                LoveSectionTitle("Hintergrund")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 14) {
                    ForEach(ChatTheme.backdrops, id: \.id) { item in backdrop(item.id, item.name) { var look = draft; look.backdrop = item.id; look.assetID = nil; return look } act: { draft.backdrop = item.id; draft.assetID = nil; apply() } }
                    Button { choosing = true } label: { VStack(spacing: 7) { ZStack { if draft.backdrop == "photo" { ChatBackdrop(theme: draft, small: true) } else { RoundedRectangle(cornerRadius: 18).fill(.quaternary) }; if saving { ProgressView() } else { Image(systemName: "photo.badge.plus").font(.title2).foregroundStyle(draft.backdrop == "photo" ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)) } }.frame(height: 124).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(draft.backdrop == "photo" ? LovePalette.pink : .primary.opacity(0.08), lineWidth: draft.backdrop == "photo" ? 3 : 1) }; Text("Eigenes Foto").font(.caption) } }.buttonStyle(.lovePress).disabled(saving)
                }
                if draft.backdrop == "photo" { VStack { slider("Abdunkeln", "sun.min.fill", Binding(get: { draft.dim ?? 0.1 }, set: { draft.dim = $0; apply() })); slider("Weichzeichnen", "drop.fill", Binding(get: { draft.blur ?? 0 }, set: { draft.blur = $0; apply() })) }.loveCard() }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }.background(LoveBackground()).navigationTitle("Hintergrund & Farben").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $choosing) { ChatPhotoPicker(limit: 1) { results in choosing = false; if let result = results.first { Task { await photo(result) } } }.ignoresSafeArea() }
            .onAppear { let colors = draft.colors; first = colors[0]; second = colors.last ?? colors[0] }
    }
    private func slider(_ title: String, _ symbol: String, _ value: Binding<Double>) -> some View { HStack { Label(title, systemImage: symbol).font(.subheadline).frame(width: 150, alignment: .leading); Slider(value: value, in: 0...1) } }
    private func sample(_ text: String, _ mine: Bool) -> some View { Text(text).foregroundStyle(mine ? draft.ink : .primary).padding(.horizontal, 13).padding(.vertical, 8).background { if mine { BubbleShape(mine: true).fill(draft.gradient) } else { BubbleShape(mine: false).fill(Color.chatTheirs) } }.frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading) }
    private func choice<Mark: View>(_ name: String, _ on: Bool, @ViewBuilder mark: () -> Mark, act: @escaping () -> Void) -> some View { Button { act(); Haptics.selection() } label: { VStack(spacing: 7) { mark().frame(width: 50, height: 50).padding(4).overlay { if on { Circle().strokeBorder(LovePalette.pink, lineWidth: 3) } }; Text(name).font(.caption).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8) } }.buttonStyle(.lovePress).accessibilityAddTraits(on ? .isSelected : []) }
    private func backdrop(_ id: String, _ name: String, look: () -> ChatTheme, act: @escaping () -> Void) -> some View { Button { act(); Haptics.selection() } label: { VStack(spacing: 7) { ChatBackdrop(theme: look(), small: true).frame(height: 124).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(draft.backdrop == id ? LovePalette.pink : .primary.opacity(0.08), lineWidth: draft.backdrop == id ? 3 : 1) }; Text(name).font(.caption).foregroundStyle(.primary) } }.buttonStyle(.lovePress).accessibilityAddTraits(draft.backdrop == id ? .isSelected : []) }
    private func custom() { draft.theme = "custom"; draft.bubble = first.chatHex; draft.bubble2 = second.chatHex; apply() }
    /// Sliders and colour wheels move constantly; only where they stop is sent.
    private func apply() { let value = draft; saver?.cancel(); saver = Task { try? await Task.sleep(for: .milliseconds(350)); guard !Task.isCancelled else { return }; if !(await ChatStore.shared.setTheme(value)) { draft = ChatStore.shared.theme; app.alert = AppAlert(title: "Design", message: ChatStore.shared.error ?? "Nicht gespeichert."); ChatStore.shared.error = nil } } }
    private func photo(_ result: PHPickerResult) async {
        saving = true; defer { saving = false }
        guard let file = await ChatPhotoPicker.copy(result.itemProvider, .image), let data = ChatDrafts.small(file, pixels: 2000, quality: 0.82) else { return }
        let ready = ChatDrafts.temporary("jpg")
        do { try data.write(to: ready); draft.assetID = try await app.api.uploadAsset(file: ready, mime: "image/jpeg") { _ in }; draft.backdrop = "photo"; draft.dim = draft.dim ?? 0.1; draft.blur = draft.blur ?? 0; apply() } catch { app.alert = AppAlert(title: "Hintergrund", message: error.localizedDescription) }
    }
}

struct ChatStorageView: View {
    @State private var media = ChatMedia.shared
    @State private var emptied = false
    private let steps = [100, 250, 500, 1000, 2000, 5000]
    var body: some View {
        Form {
            Section { LabeledContent("Auf diesem iPhone", value: ByteCountFormatter.string(fromByteCount: media.usedBytes, countStyle: .file)); if media.automatic { ProgressView(value: min(1, Double(media.usedBytes) / Double(Int64(media.limitMB) << 20))).tint(LovePalette.pink) } } footer: { Text("Kopien von Fotos, Videos, Dateien und Stimmen aus dem Chat.") }
            Section { Toggle("Automatisch aufräumen", isOn: $media.automatic); if media.automatic { Picker("Höchstens", selection: $media.limitMB) { ForEach(steps, id: \.self) { Text($0 < 1000 ? "\($0) MB" : "\($0 / 1000) GB").tag($0) } } } } footer: { Text("Was am längsten nicht angesehen wurde, wird zuerst entfernt. Es sind nur Kopien: Auf eurem Server bleibt immer alles, und beim Antippen wird es wieder geladen.") }
            Section { Button(emptied ? "Aufgeräumt" : "Jetzt alle Kopien entfernen", systemImage: emptied ? "checkmark" : "sparkles") { Task { await media.tidy(all: true); emptied = true; Haptics.success() } }.disabled(emptied || media.usedBytes == 0) }
        }.scrollContentBackground(.hidden).background(LoveBackground()).navigationTitle("Speicher").navigationBarTitleDisplayMode(.inline).task { await media.tidy() }
    }
}
