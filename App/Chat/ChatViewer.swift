import AVKit
import Photos
import QuickLook
import SwiftUI

struct ChatViewerItem: Identifiable, Equatable { let message: ChatMessage; let index: Int; var id: String { "\(message.id)#\(index)" }; var attachment: ChatAttachment { message.payload.items[index] } }

/// Photos at full size, videos streamed, everything can be saved or shared.
struct ChatViewer: View {
    let items: [ChatViewerItem]
    @State var selection: String
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var progress = 0.0
    @State private var note: String?
    @State private var share: [URL] = []
    @State private var sharing = false
    private var current: ChatViewerItem? { items.first { $0.id == selection } }
    var body: some View {
        NavigationStack {
            TabView(selection: $selection) { ForEach(items) { ChatViewerPage(item: $0, active: $0.id == selection).tag($0.id) } }.tabViewStyle(.page(indexDisplayMode: .never)).background(.black).ignoresSafeArea()
                .overlay(alignment: .bottom) { VStack(spacing: 8) { if busy { ProgressView(value: progress).frame(width: 180).tint(.white) }; if let note { Text(note).font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 8).glassEffect(.regular, in: Capsule()) } }.padding(.bottom, 26).foregroundStyle(.white) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .principal) { if let current { VStack(spacing: 0) { Text(current.message.ownerID == app.me?.id ? "Du" : app.partner?.displayName ?? "Schatzi").font(.subheadline.weight(.semibold)); Text(ChatStore.when(current.message.date)).font(.caption2).foregroundStyle(.secondary) } } }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("In Fotos sichern", systemImage: "square.and.arrow.down") { Task { await run { try await ChatSaver.photos(current!.attachment, api: app.api, progress: report); note = "In Fotos gesichert" } } }.disabled(busy)
                        Button("Teilen oder in Dateien sichern", systemImage: "square.and.arrow.up") { Task { await run { share = [try await ChatMedia.shared.named(current!.attachment, api: app.api, progress: report)]; sharing = true } } }.disabled(busy)
                    }
                }.toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        }.preferredColorScheme(.dark).sheet(isPresented: $sharing) { FileShareView(urls: share) }.onChange(of: selection) { _, _ in note = nil }
    }
    private var report: @Sendable (Double) -> Void { { value in Task { @MainActor in progress = value } } }
    private func run(_ work: () async throws -> Void) async { busy = true; progress = 0; note = nil; defer { busy = false }; do { try await work(); Haptics.success() } catch { note = error.localizedDescription } }
}
enum ChatSaver {
    @MainActor static func photos(_ item: ChatAttachment, api: APIClient, progress: (@Sendable (Double) -> Void)? = nil) async throws {
        let allowed = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard allowed == .authorized || allowed == .limited else { throw APIClientError.transport("Bitte erlaube RJ Love in den Einstellungen das Sichern in Fotos.") }
        let file = try await ChatMedia.shared.file(item, api: api, progress: progress), video = item.kind == .live && item.videoID != nil ? try await ChatMedia.shared.file(item, video: true, api: api) : nil, kind = item.kind
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: kind == .video ? .video : .photo, fileURL: file, options: nil)
            if let video { request.addResource(with: .pairedVideo, fileURL: video, options: nil) }
        }
    }
}
private struct ChatViewerPage: View {
    let item: ChatViewerItem
    let active: Bool
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var image: UIImage?
    @State private var player: AVPlayer?
    @State private var live: [URL] = []
    @State private var owner = UUID()
    @State private var error: String?
    @State private var attempt = 0
    var body: some View {
        ZStack {
            Color.black
            if item.attachment.kind == .gif { ChatGIF(item: item.attachment, message: item.message, fit: true) }
            else if let player { VideoPlayer(player: player) }
            else if live.count == 2 { LivePhotoDisplay(files: live) }
            else if let image { MomentZoomImage(image: image) }
            else { ChatThumb(item: item.attachment, message: item.message, fit: true); if error == nil { ProgressView().tint(.white).padding(18).background(.black.opacity(0.4), in: Circle()) } }
            if let error { VStack(spacing: 14) { Text(error).multilineTextAlignment(.center); Button("Erneut laden") { attempt += 1 }.buttonStyle(.glassProminent) }.foregroundStyle(.white).padding(24) }
        }.task(id: "\(active)\(attempt)") { await load() }.onDisappear(perform: stop).onChange(of: phase) { _, value in if value == .background { player?.pause() } }
    }
    private func stop() { player?.pause(); if player != nil { MomentVideoAudio.shared.release(owner: owner) }; player = nil }
    private func load() async {
        guard active else { stop(); return }
        error = nil; let attachment = item.attachment
        do {
            switch attachment.kind {
            case .video:
                // From the local copy if there is one, otherwise streamed: a long video starts at once and fills no storage.
                let url: URL = if let stored = ChatMedia.shared.stored(attachment) { stored } else { try await app.api.playbackURL(assetID: attachment.assetID) }
                guard !Task.isCancelled else { return }
                ChatAudio.shared.stop(); let next = AVPlayer(url: url); try MomentVideoAudio.shared.activate(next, owner: owner); player = next; next.play()
                for _ in 0..<60 { if next.currentItem?.status == .failed { stop(); throw MediaError.unreadable }; if next.currentItem?.status == .readyToPlay { break }; try await Task.sleep(for: .milliseconds(500)) }
            case .live where attachment.videoID != nil: live = [try await ChatMedia.shared.file(attachment, api: app.api), try await ChatMedia.shared.file(attachment, video: true, api: app.api)]
            case .gif: break
            default: image = await ChatMedia.decode(try await ChatMedia.shared.file(attachment, api: app.api), pixels: 3200); if image == nil { throw MediaError.unreadable }
            }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

/// Documents open right here; the preview brings its own share button for the Files app.
struct ChatDocument: Identifiable { let id = UUID(); let url: URL }
struct ChatDocumentView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Source { Source(url) }
    func makeUIViewController(context: Context) -> UINavigationController { let preview = QLPreviewController(); preview.dataSource = context.coordinator; preview.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak preview] _ in preview?.dismiss(animated: true) }); return UINavigationController(rootViewController: preview) }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
    final class Source: NSObject, QLPreviewControllerDataSource { let url: URL; init(_ url: URL) { self.url = url }; func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }; func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL } }
}
