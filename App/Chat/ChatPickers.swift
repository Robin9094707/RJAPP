import AVFoundation
import CoreLocation
import MapKit
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// Several photos, videos, Live Photos and GIFs at once, always as originals.
struct ChatPhotoPicker: UIViewControllerRepresentable {
    var limit = 20
    /// Only photos, for example for a profile picture.
    var still = false
    let picked: ([PHPickerResult]) -> Void
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var setup = PHPickerConfiguration(photoLibrary: .shared()); setup.filter = still ? .images : .any(of: [.images, .videos, .livePhotos]); setup.selectionLimit = limit; setup.selection = .ordered; setup.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: setup); picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(picked) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let picked: ([PHPickerResult]) -> Void
        init(_ picked: @escaping ([PHPickerResult]) -> Void) { self.picked = picked }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) { picked(results) }
    }
    static func load(_ result: PHPickerResult) async -> ChatDraft? {
        let provider = result.itemProvider
        if provider.canLoadObject(ofClass: PHLivePhoto.self), let live = await livePhoto(provider) { return live }
        let types: [UTType] = provider.hasItemConformingToTypeIdentifier(UTType.gif.identifier) ? [.gif] : provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) ? [.movie] : [.image]
        guard let file = await copy(provider, types[0]) else { return nil }
        return types[0] == .movie ? await ChatDrafts.video(file) : ChatDrafts.image(file)
    }
    static func copy(_ provider: NSItemProvider, _ type: UTType) async -> URL? {
        await withCheckedContinuation { done in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { file, _ in
                guard let file else { done.resume(returning: nil); return }
                let target = ChatDrafts.temporary(file.pathExtension.lowercased())
                done.resume(returning: (try? FileManager.default.copyItem(at: file, to: target)) != nil ? target : nil)
            }
        }
    }
    private static func livePhoto(_ provider: NSItemProvider) async -> ChatDraft? {
        guard let live: PHLivePhoto = await withCheckedContinuation({ done in _ = provider.loadObject(ofClass: PHLivePhoto.self) { value, _ in done.resume(returning: value as? PHLivePhoto) } }) else { return nil }
        let parts = PHAssetResource.assetResources(for: live)
        guard let photo = parts.first(where: { $0.type == .fullSizePhoto }) ?? parts.first(where: { $0.type == .photo }), let video = parts.first(where: { $0.type == .fullSizePairedVideo }) ?? parts.first(where: { $0.type == .pairedVideo }) else { return nil }
        var files: [URL] = []
        for part in [photo, video] {
            let file = ChatDrafts.temporary(URL(fileURLWithPath: part.originalFilename).pathExtension.lowercased()), options = PHAssetResourceRequestOptions(); options.isNetworkAccessAllowed = true
            guard (try? await PHAssetResourceManager.default().writeData(for: part, toFile: file, options: options)) != nil else { return nil }
            files.append(file)
        }
        return ChatDrafts.image(files[0], kind: .live, video: files[1])
    }
}

struct ChatPlacePicker: View {
    let picked: (ChatPlace) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var center: CLLocationCoordinate2D?
    @State private var name = ""
    @State private var address = ""
    @State private var query = ""
    @State private var found: [MKMapItem] = []
    @State private var looking: Task<Void, Never>?
    var body: some View {
        NavigationStack {
            ZStack {
                Map(position: $camera) { UserAnnotation() }.mapControls { MapUserLocationButton(); MapCompass() }
                    .onMapCameraChange(frequency: .onEnd) { look(at: $0.region.center) }
                VStack(spacing: 0) { Image(systemName: "mappin.circle.fill").font(.system(size: 42)).foregroundStyle(.white, LovePalette.pink).shadow(radius: 5); Capsule().fill(LovePalette.pink).frame(width: 3, height: 14) }.offset(y: -28).allowsHitTesting(false)
                if !found.isEmpty { List(found, id: \.self) { item in Button { go(item) } label: { VStack(alignment: .leading) { Text(item.name ?? "Ort"); Text(item.address?.shortAddress ?? "").font(.caption).foregroundStyle(.secondary) } } }.listStyle(.plain) }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    VStack(spacing: 2) { Text(name.isEmpty ? "Ort wird gesucht …" : name).font(.headline).lineLimit(1); Text(address).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
                    Button { if let center { picked(ChatPlace(latitude: center.latitude, longitude: center.longitude, name: name.isEmpty ? "Standort" : name, address: address)); dismiss() } } label: { Text("Diesen Ort senden").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(center == nil)
                }.padding(16).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28)).padding(12)
            }
            .searchable(text: $query, prompt: "Ort suchen").onSubmit(of: .search) { Task { let request = MKLocalSearch.Request(); request.naturalLanguageQuery = query; if let center { request.region = MKCoordinateRegion(center: center, latitudinalMeters: 30000, longitudinalMeters: 30000) }; found = (try? await MKLocalSearch(request: request).start().mapItems) ?? [] } }
            .onChange(of: query) { _, value in if value.isEmpty { found = [] } }
            .navigationTitle("Standort senden").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .onAppear { if let here = app.location.lastLocation { camera = .region(MKCoordinateRegion(center: here.coordinate, latitudinalMeters: 500, longitudinalMeters: 500)) } }
        }
    }
    private func go(_ item: MKMapItem) { found = []; query = ""; camera = .region(MKCoordinateRegion(center: item.location.coordinate, latitudinalMeters: 400, longitudinalMeters: 400)) }
    private func look(at place: CLLocationCoordinate2D) {
        center = place; looking?.cancel()
        looking = Task {
            try? await Task.sleep(for: .milliseconds(350)); guard !Task.isCancelled, let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: place.latitude, longitude: place.longitude)).first, !Task.isCancelled else { return }
            name = mark.areasOfInterest?.first ?? [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " "); if name.isEmpty { name = mark.locality ?? "Standort" }
            address = [mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " ")
        }
    }
}

/// One sticker of the collection. Both share the stickers, but everyone keeps order in their own collection.
struct StickerEntry: Decodable, Identifiable, Equatable {
    let attachment: ChatAttachment
    let recordID: String, ownerID: String, createdAt: String
    var used = 1
    var hidden = false, favorite = false
    var id: String { attachment.assetID }
    enum CodingKeys: String, CodingKey { case attachment, used, hidden, favorite; case recordID = "record_id", ownerID = "owner_id", createdAt = "created_at" }
    var message: ChatMessage { var payload = ChatPayload(); payload.attachments = [attachment]; return ChatMessage(id: recordID, ownerID: ownerID, date: ChatClock.date(createdAt) ?? .now, payload: payload) }
}
struct StickerList: Decodable { let stickers: [StickerEntry] }

/// Your own stickers: cut out of a photo by the iPhone, kept for both on the server.
struct ChatStickerSheet: View {
    let send: (ChatPayload, [ChatDraft]) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var all: [StickerEntry] = []
    @State private var loading = true
    @State private var choosing = false
    @State private var cutting = false
    @State private var fresh: ChatDraft?
    @State private var note: String?
    @State private var picking = false
    @State private var picked: Set<String> = []
    @State private var asking: [StickerEntry] = []
    @State private var showHidden = false
    /// Older servers only list the stickers.
    private var tidy: Bool { app.features?.stickersEnabled == true }
    private var shown: [StickerEntry] { all.filter { !$0.hidden } }
    private var favorites: [StickerEntry] { shown.filter(\.favorite) }
    private var others: [StickerEntry] { shown.filter { !$0.favorite } }
    private var gone: [StickerEntry] { all.filter(\.hidden) }
    var body: some View {
        NavigationStack {
            ScrollView { content.padding(.vertical, 20) }
                .navigationTitle(picking ? (picked.isEmpty ? "Auswählen" : "\(picked.count) ausgewählt") : "Sticker").navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .safeAreaInset(edge: .bottom) { if picking { tools } }
                .sheet(isPresented: $choosing) { ChatPhotoPicker(limit: 1) { results in choosing = false; if let first = results.first { Task { await cut(first) } } }.ignoresSafeArea() }
                .alert(asking.count == 1 ? "Sticker löschen?" : "\(asking.count) Sticker löschen?", isPresented: Binding(get: { !asking.isEmpty }, set: { if !$0 { asking = [] } }), presenting: asking) { list in
                    Button("Löschen", role: .destructive) { mark(list.map(\.id), "hide"); withAnimation { picking = false; picked = [] } }
                    Button("Abbrechen", role: .cancel) {}
                } message: { _ in Text("Weg aus deiner Sammlung. Im Chat bleibt alles, wie es ist, und du kannst Sticker unten wiederherstellen.") }
                .task { await load() }
        }.presentationDetents([.medium, .large])
    }
    @ViewBuilder private var content: some View {
        VStack(spacing: 20) {
            if !picking {
                if cutting { ProgressView("Motiv wird ausgeschnitten …").padding(40) }
                else if let fresh, let image = UIImage(contentsOfFile: fresh.file.path) {
                    VStack(spacing: 14) { Image(uiImage: image).resizable().scaledToFit().frame(height: 190).shadow(radius: 6); Button { send(ChatPayload(), [fresh]); dismiss() } label: { Text("Sticker senden").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large) }.padding(.horizontal)
                }
                Button { choosing = true } label: { Label("Neuer Sticker aus einem Foto", systemImage: "person.and.background.dotted").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large).padding(.horizontal)
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.orange).padding(.horizontal) }
            if !favorites.isEmpty { section("Favoriten", favorites) }
            if !others.isEmpty { section(favorites.isEmpty ? nil : "Zuletzt benutzt", others) }
            if shown.isEmpty {
                if loading { ProgressView().padding(30) }
                else { ContentUnavailableView("Noch keine Sticker", systemImage: "face.smiling.inverse", description: Text("Schneide euch aus einem Foto aus. Sticker, Memoji und Genmoji aus der Emoji-Tastatur gehen auch direkt im Textfeld.")) }
            }
            if !gone.isEmpty, !picking { hiddenOnes }
        }
    }
    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { if picking { Button("Fertig") { withAnimation { picking = false; picked = [] } } } else { Button("Schließen") { dismiss() } } }
        ToolbarItem(placement: .primaryAction) {
            if picking { Button(picked.count == shown.count ? "Keine" : "Alle") { picked = picked.count == shown.count ? [] : Set(shown.map(\.id)) } }
            else if tidy, !shown.isEmpty { Button("Auswählen") { withAnimation { picking = true; fresh = nil } }.accessibilityIdentifier("stickers-select") }
        }
    }
    private var tools: some View {
        let chosen = shown.filter { picked.contains($0.id) }, loved = !chosen.isEmpty && chosen.allSatisfy(\.favorite)
        return HStack(spacing: 14) {
            Button { mark(chosen.map(\.id), loved ? "unfavorite" : "favorite"); withAnimation { picking = false; picked = [] } } label: { Label(loved ? "Kein Favorit" : "Favorit", systemImage: loved ? "star.slash" : "star").frame(maxWidth: .infinity) }.buttonStyle(.glass)
            Button { asking = chosen } label: { Label("Löschen", systemImage: "trash").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(.red).accessibilityIdentifier("stickers-delete")
        }.controlSize(.large).disabled(chosen.isEmpty).padding(.horizontal).padding(.bottom, 8)
    }
    private func section(_ title: String?, _ list: [StickerEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.headline).padding(.horizontal) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 14)], spacing: 14) { ForEach(list) { cell($0) } }.padding(.horizontal)
        }
    }
    private func cell(_ entry: StickerEntry) -> some View {
        let chosen = picked.contains(entry.id)
        return Button { if picking { Haptics.selection(); if chosen { picked.remove(entry.id) } else { picked.insert(entry.id) } } else { use(entry) } } label: {
            ChatGIF(item: entry.attachment, message: entry.message, fit: true).frame(height: 84).opacity(picking && !chosen ? 0.55 : 1)
                .overlay(alignment: .bottomTrailing) { if picking { Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3).symbolRenderingMode(.palette).foregroundStyle(chosen ? .white : .secondary, chosen ? LovePalette.pink : .clear) } }
        }
        .buttonStyle(.lovePress).accessibilityLabel(picking ? (chosen ? "Sticker, ausgewählt" : "Sticker") : "Sticker senden").accessibilityIdentifier("sticker")
        .contextMenu { if !picking { menu(entry) } }
    }
    @ViewBuilder private func menu(_ entry: StickerEntry) -> some View {
        Button("Senden", systemImage: "arrow.up.circle") { use(entry) }
        if tidy {
            Button(entry.favorite ? "Kein Favorit mehr" : "Zu den Favoriten", systemImage: entry.favorite ? "star.slash" : "star") { mark([entry.id], entry.favorite ? "unfavorite" : "favorite") }
            Button("Löschen", systemImage: "trash", role: .destructive) { asking = [entry] }
        }
    }
    private var hiddenOnes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(.smooth(duration: 0.3)) { showHidden.toggle() } } label: {
                HStack { Label("Gelöschte Sticker (\(gone.count))", systemImage: "trash"); Spacer(); Image(systemName: "chevron.down").rotationEffect(.degrees(showHidden ? 180 : 0)) }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("stickers-gone")
            if showHidden {
                Text("Antippen holt einen Sticker zurück.").font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 12)], spacing: 12) {
                    ForEach(gone) { entry in Button { mark([entry.id], "show") } label: { ChatGIF(item: entry.attachment, message: entry.message, fit: true).frame(height: 62).opacity(0.6) }.buttonStyle(.lovePress).accessibilityLabel("Sticker wiederherstellen") }
                }
            }
        }.padding(.horizontal).padding(.top, 6)
    }
    private func use(_ entry: StickerEntry) { var payload = ChatPayload(); payload.attachments = [entry.attachment]; send(payload, []); dismiss() }
    private func load() async {
        defer { loading = false }
        if tidy {
            if let list = try? await app.api.chat("/stickers", as: StickerList.self) { withAnimation(.smooth(duration: 0.25)) { all = list.stickers } }
        } else if let page = try? await app.api.chat("/shared", ["kind": "stickers"], as: ChatFindings.self) {
            var seen = Set<String>()
            all = page.messages.flatMap { message in message.payload.items.filter { $0.kind == .sticker }.map { StickerEntry(attachment: $0, recordID: message.id, ownerID: message.ownerID, createdAt: "") } }.filter { seen.insert($0.id).inserted }
        }
    }
    private func mark(_ ids: [String], _ action: String) {
        guard !ids.isEmpty else { return }
        Haptics.selection(); note = nil
        Task {
            do { let list = try await app.api.chatPost("/stickers", ["asset_ids": ids, "action": action], as: StickerList.self); withAnimation(.smooth(duration: 0.3)) { all = list.stickers } }
            catch { note = error.localizedDescription }
        }
    }
    private func cut(_ result: PHPickerResult) async {
        cutting = true; note = nil; defer { cutting = false }
        guard let file = await ChatPhotoPicker.copy(result.itemProvider, .image) else { note = "Das Foto konnte nicht geladen werden."; return }
        let png = await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let image = MediaPicker.Coordinator.displayImage(file: file)?.cgImage else { return nil }
            let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
            guard (try? handler.perform([request])) != nil, let mask = request.results?.first, let buffer = try? mask.generateMaskedImage(ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
            let cutout = CIImage(cvPixelBuffer: buffer), scale = min(1, 640 / max(cutout.extent.width, cutout.extent.height))
            guard let result = CIContext().createCGImage(cutout.transformed(by: CGAffineTransform(scaleX: scale, y: scale)), from: cutout.extent.applying(CGAffineTransform(scaleX: scale, y: scale))) else { return nil }
            return Self.outlined(UIImage(cgImage: result)).pngData()
        }.value
        if let png, let draft = ChatDrafts.sticker(png) { fresh = draft; Haptics.success() } else { note = "Auf diesem Foto wurde kein klares Motiv gefunden. Probier eins mit ruhigem Hintergrund." }
    }
    /// The white edge that makes a cut-out look like a sticker.
    nonisolated private static func outlined(_ image: UIImage) -> UIImage {
        let edge: CGFloat = 9, size = CGSize(width: image.size.width + edge * 2, height: image.size.height + edge * 2), format = UIGraphicsImageRendererFormat(); format.scale = 1
        let white = UIGraphicsImageRenderer(size: image.size, format: format).image { context in image.draw(at: .zero); context.cgContext.setBlendMode(.sourceIn); UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: image.size)) }
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            for step in 0..<28 { let angle = CGFloat(step) / 28 * 2 * .pi; white.draw(at: CGPoint(x: edge + cos(angle) * edge * 0.9, y: edge + sin(angle) * edge * 0.9)) }
            image.draw(at: CGPoint(x: edge, y: edge))
        }
    }
}

/// Opens the emoji keyboard directly and hands over the first one.
struct EmojiCatcher: UIViewRepresentable {
    let picked: (String) -> Void
    final class Field: UITextField { override var textInputContextIdentifier: String? { "" }; override var textInputMode: UITextInputMode? { UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode } }
    final class Coordinator: NSObject, UITextFieldDelegate {
        let picked: (String) -> Void
        init(_ picked: @escaping (String) -> Void) { self.picked = picked }
        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if let first = string.first, first.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }) { picked(String(first)) }
            return false
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(picked) }
    func makeUIView(context: Context) -> Field { let field = Field(); field.delegate = context.coordinator; field.tintColor = .clear; field.accessibilityLabel = "Emoji auswählen"; DispatchQueue.main.async { field.becomeFirstResponder() }; return field }
    func updateUIView(_ field: Field, context: Context) {}
}
