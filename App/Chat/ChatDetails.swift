import PhotosUI
import SwiftUI

/// Everything the two sent each other, sorted by kind.
struct ChatDetailsView: View {
    var start = Tab.media
    enum Tab: String, CaseIterable, Identifiable { case media = "Fotos & Videos", links = "Links", files = "Dateien", audio = "Stimmen", places = "Orte", pinned = "Angeheftet", tags = "Themen"; var id: String { rawValue }
        var key: String { switch self { case .media: "media"; case .links: "links"; case .files: "files"; case .audio: "audio"; case .places: "places"; case .pinned: "pinned"; case .tags: "tag" } }
        var symbol: String { switch self { case .media: "photo.fill"; case .links: "link"; case .files: "doc.fill"; case .audio: "waveform"; case .places: "mappin"; case .pinned: "pin.fill"; case .tags: "tag.fill" } } }
    @Environment(AppState.self) private var app
    @State private var chosen: Tab?
    @State private var found: [ChatMessage] = []
    @State private var more = false
    @State private var loading = false
    @State private var document: ChatDocument?
    private var tab: Tab { chosen ?? start }
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(Tab.allCases.filter { $0 != .tags || app.features?.tagsEnabled == true || tab == .tags }) { item in Button { chosen = item } label: { Label(item.rawValue, systemImage: item.symbol).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9).foregroundStyle(tab == item ? .white : .primary).background(tab == item ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(LoveSurface.card), in: Capsule()) }.buttonStyle(.lovePress).accessibilityAddTraits(tab == item ? .isSelected : []) } }.padding(.horizontal, 18) }.scrollIndicators(.hidden).padding(.horizontal, -18)
                if tab == .media { ChatMediaTimeline() } else if tab == .tags { ChatTopicBrowser() } else { shared }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }.background(LoveBackground()).chatReturn().navigationTitle("Geteilt").navigationBarTitleDisplayMode(.inline)
            .task(id: tab) { if tab != .media, tab != .tags { await load(fresh: true) } }
            .sheet(item: $document) { ChatDocumentView(url: $0.url).ignoresSafeArea() }
    }
    @ViewBuilder private var shared: some View {
        if found.isEmpty { if loading { ProgressView().frame(maxWidth: .infinity).padding(40) } else { ContentUnavailableView("Hier ist noch nichts", systemImage: tab.symbol, description: Text("Was ihr euch schickt, sammelt sich hier von selbst.")) } }
        else {
            LazyVStack(spacing: 0) { ForEach(found) { message in
                Button { if tab == .files, let item = message.payload.items.first(where: { $0.kind == .file }) { Task { do { document = ChatDocument(url: try await ChatMedia.shared.named(item, api: app.api)) } catch { app.alert = AppAlert(title: "Datei", message: error.localizedDescription) } } } else { app.openOriginal("chat", message.id) } } label: { ChatResultRow(message: message, name: name) }.buttonStyle(.plain)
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
struct ChatLookView: View {
    @Environment(AppState.self) private var app
    @State private var draft = ChatStore.shared.theme
    @AppStorage(ChatHeader.overlapKey) private var nameInFront = false
    @AppStorage(SkyHalo.key) private var sky = true
    @State private var first = Color.blue
    @State private var second = Color.purple
    @State private var choosing = false
    @State private var saving = false
    @State private var saver: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ZStack { ChatBackdrop(theme: draft); VStack(spacing: 7) { sample("Na, wie gefällt dir das?", false); sample("Sieht richtig schön aus 💗", true); sample("Bleibt so!", false) }.padding(18) }.frame(height: 232).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.primary.opacity(0.08)) }
                Toggle(isOn: $sky) { VStack(alignment: .leading, spacing: 2) { Text("Himmel am Profilbild"); Text("Sonne, Wolken, Mond und Sterne passend zur Uhrzeit. Gilt nur für dich.").font(.footnote).foregroundStyle(.secondary) } }.tint(.green).loveCard().accessibilityIdentifier("look-sky")
                Toggle(isOn: $nameInFront) { VStack(alignment: .leading, spacing: 2) { Text("Name vor dem Profilbild"); Text("Die frühere Ansicht oben im Chat. Gilt nur für dich.").font(.footnote).foregroundStyle(.secondary) } }.tint(.green).loveCard().accessibilityIdentifier("look-name-in-front")
                Label("Alles Weitere gilt sofort für euch beide.", systemImage: "heart.fill").font(.footnote).foregroundStyle(.secondary)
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
    @AppStorage(VideoStreaming.key) private var videoLimit = 30
    @AppStorage(ChatShrink.key, store: ChatShrink.store) private var lighter = true
    private let steps = [100, 250, 500, 1000, 2000, 5000]
    var body: some View {
        Form {
            Section { LabeledContent("Auf diesem iPhone", value: ByteCountFormatter.string(fromByteCount: media.usedBytes, countStyle: .file)); if media.automatic { ProgressView(value: min(1, Double(media.usedBytes) / Double(Int64(media.limitMB) << 20))).tint(LovePalette.pink) } } footer: { Text("Kopien von Fotos, Videos, Dateien und Stimmen aus dem Chat.") }
            Section { Toggle("Automatisch aufräumen", isOn: $media.automatic); if media.automatic { Picker("Höchstens", selection: $media.limitMB) { ForEach(steps, id: \.self) { Text($0 < 1000 ? "\($0) MB" : "\($0 / 1000) GB").tag($0) } } } } footer: { Text("Was am längsten nicht angesehen wurde, wird zuerst entfernt. Es sind nur Kopien: Auf eurem Server bleibt immer alles, und beim Antippen wird es wieder geladen.") }
            Section { Toggle("Platzsparend senden", isOn: $lighter) } footer: { Text("Fotos und Videos werden beim Senden verkleinert und bleiben trotzdem scharf. In Apple Fotos ändert sich nichts. Für ein einzelnes Original tippst du beim Senden unter dem Bild auf „Platzsparend“.") }
            Section { Picker("Videos als Kopie bis", selection: $videoLimit) { ForEach(VideoStreaming.steps, id: \.self) { Text("\($0) MB").tag($0) } } } footer: { Text("Größere Videos starten sofort als Stream und belegen hier nichts. Mit „In Fotos sichern“ bleiben sie trotzdem auf dem iPhone.") }
            Section { Button(emptied ? "Aufgeräumt" : "Jetzt alle Kopien entfernen", systemImage: emptied ? "checkmark" : "sparkles") { Task { await media.tidy(all: true); emptied = true; Haptics.success() } }.disabled(emptied || media.usedBytes == 0) }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Speicher auf dem iPhone").navigationBarTitleDisplayMode(.inline).task { await media.tidy() }
    }
}
