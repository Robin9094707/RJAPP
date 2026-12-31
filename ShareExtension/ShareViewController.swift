import AVFoundation
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Teilen" in other apps: shows what was chosen, takes a few words and sends it into the chat.
/// Whatever iOS does not let finish here stays in the outbox and is sent by RJ Love.
final class ShareViewController: UIViewController {
    private let model = ShareModel()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareView(model: model) { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) } cancel: { [weak self] in self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) })
        addChild(host); host.view.frame = view.bounds; host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(host.view); host.didMove(toParent: self)
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        Task { await model.load(items) }
    }
}

@MainActor @Observable final class ShareModel {
    var text = ""
    private(set) var drafts: [ChatDraft] = []
    private(set) var loading = true
    private(set) var progress: Double?
    private(set) var finished = false
    private(set) var later = false
    var error: String?
    let signedIn = ChatAccess.load() != nil

    func load(_ items: [NSExtensionItem]) async {
        var words: [String] = []
        for provider in items.flatMap({ $0.attachments ?? [] }) {
            if let type = [UTType.gif, .image, .movie, .audio].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) { if let draft = await file(provider, type) { drafts.append(draft) } }
            else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) || (provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) && !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) && !provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)) { if let draft = await file(provider, .data) { drafts.append(draft) } }
            else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) { if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL { words.append(url.absoluteString) } }
            else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) { if let value = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String { words.append(value) } }
        }
        // Many apps put the same link into the text as well.
        var kept: [String] = []; for word in words where !kept.contains(where: { $0.contains(word) }) { kept.removeAll { word.contains($0) }; kept.append(word) }
        text = kept.joined(separator: "\n"); loading = false
        if drafts.isEmpty, kept.isEmpty { error = "Diesen Inhalt kann RJ Love nicht senden." }
    }
    private func file(_ provider: NSItemProvider, _ type: UTType) async -> ChatDraft? {
        let known = provider.registeredTypeIdentifiers.compactMap { UTType($0) }.first { $0.conforms(to: type) } ?? type
        let name = provider.suggestedName
        guard let file: URL = await withCheckedContinuation({ done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: known.identifier) { source, _ in
                guard let source else { done.resume(returning: nil); return }
                let ending = source.pathExtension.isEmpty ? known.preferredFilenameExtension ?? "bin" : source.pathExtension
                let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ending)
                done.resume(returning: (try? FileManager.default.copyItem(at: source, to: target)) != nil ? target : nil)
            }
        }) else { return nil }
        let ending = file.pathExtension, own = UTType(filenameExtension: ending) ?? known, title = name.map { ($0 as NSString).pathExtension.isEmpty ? $0 + "." + ending : $0 } ?? "Datei." + ending
        var draft = ChatDraft(kind: .file, file: file, mime: own.preferredMIMEType ?? "application/octet-stream", name: title)
        if own.conforms(to: .image), let size = Self.measure(file) {
            draft.kind = own == .gif ? .gif : .image; draft.width = size.width; draft.height = size.height; draft.thumb = Self.small(file, 700, 0.7); draft.preview = Self.small(file, 36, 0.5)?.base64EncodedString()
        } else if own.conforms(to: .movie) {
            let asset = AVURLAsset(url: file), maker = AVAssetImageGenerator(asset: asset); maker.appliesPreferredTrackTransform = true; maker.maximumSize = CGSize(width: 700, height: 700)
            draft.kind = .video; draft.duration = try? await asset.load(.duration).seconds
            if let image = try? await maker.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image { draft.width = Double(image.width); draft.height = Double(image.height); draft.thumb = UIImage(cgImage: image).jpegData(compressionQuality: 0.7) }
        } else if own.conforms(to: .audio) { draft.kind = .audio; draft.duration = try? await AVURLAsset(url: file).load(.duration).seconds }
        return draft
    }
    private static func measure(_ file: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double else { return nil }
        return (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
    /// An extension gets little memory: never decode the whole picture.
    private static func small(_ file: URL, _ pixels: Int, _ quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: quality)
    }
    func send() async {
        guard progress == nil else { return }
        progress = 0
        var payload = ChatPayload(); let words = text.trimmingCharacters(in: .whitespacesAndNewlines); payload.text = words.isEmpty ? nil : String(words.prefix(4000))
        do {
            let item = try ChatOutbox.add(payload: payload, drafts: drafts, shrink: ChatShrink.on)
            for draft in drafts { try? FileManager.default.removeItem(at: draft.file) }
            guard let transport = ChatTransport() else { later = true; finished = true; return }
            ChatOutbox.claim(item.id)
            do {
                _ = try await ChatOutbox.deliver(item, over: transport, claiming: true) { value in Task { @MainActor in self.progress = max(self.progress ?? 0, value) } }
                ChatOutbox.remove(item.id)
            } catch let problem as ChatSendError where !problem.temporary { ChatOutbox.remove(item.id); error = problem.localizedDescription; progress = nil; return }
            catch { try? FileManager.default.removeItem(at: ChatOutbox.home(item.id).appendingPathComponent("claimed")); later = true }
            finished = true
        } catch { self.error = error.localizedDescription; progress = nil }
    }
}

struct ShareView: View {
    @Bindable var model: ShareModel
    let done: () -> Void
    let cancel: () -> Void
    @FocusState private var writing: Bool
    private let pink = Color(red: 0.93, green: 0.27, blue: 0.46)
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if !model.signedIn { ContentUnavailableView("Erst in RJ Love anmelden", systemImage: "heart.slash", description: Text("Öffne RJ Love einmal, dann kannst du von hier aus direkt senden.")) }
                else if model.finished { ContentUnavailableView(model.later ? "Liegt im Ausgang" : "Gesendet", systemImage: model.later ? "clock.badge.checkmark" : "checkmark.circle.fill", description: Text(model.later ? "Gerade ist der Server nicht erreichbar. RJ Love sendet es, sobald es geht." : "Ist schon in eurem Chat.")).foregroundStyle(pink) }
                else {
                    if model.loading { ProgressView("Wird vorbereitet …").padding(40) }
                    else if !model.drafts.isEmpty {
                        ScrollView(.horizontal) { HStack(spacing: 10) { ForEach(model.drafts) { draft in
                            Group {
                                if let image = draft.thumb.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFill().frame(width: model.drafts.count == 1 ? 220 : 130, height: model.drafts.count == 1 ? 220 : 160).overlay { if draft.kind == .video { Image(systemName: "play.fill").font(.title2).foregroundStyle(.white).padding(14).background(.black.opacity(0.4), in: Circle()) } } }
                                else { VStack(spacing: 8) { Image(systemName: draft.kind == .audio ? "waveform" : "doc.fill").font(.largeTitle).foregroundStyle(pink); Text(draft.name).font(.caption).lineLimit(3).multilineTextAlignment(.center) }.padding(12).frame(width: 150, height: 160).background(.quaternary) }
                            }.clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        } }.padding(.horizontal, 20) }.scrollIndicators(.hidden).defaultScrollAnchor(.center, for: .alignment)
                    }
                    TextField(model.drafts.isEmpty ? "Nachricht" : "Etwas dazu schreiben", text: $model.text, axis: .vertical).lineLimit(1...8).focused($writing).padding(.horizontal, 17).padding(.vertical, 13).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 20)
                    if let error = model.error { Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center).padding(.horizontal, 24) }
                    if let progress = model.progress { VStack(spacing: 7) { ProgressView(value: progress).tint(pink); Text("Wird gesendet …").font(.footnote).foregroundStyle(.secondary) }.padding(.horizontal, 28) }
                }
                Spacer(minLength: 0)
            }.padding(.top, 18).navigationTitle("An unseren Chat").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { if model.finished { Button("Fertig", action: done) } else { Button("Abbrechen", action: cancel).disabled(model.progress != nil) } }
                    ToolbarItem(placement: .confirmationAction) { if model.signedIn, !model.finished { Button("Senden", systemImage: "arrow.up") { writing = false; Task { await model.send(); if model.finished { try? await Task.sleep(for: .seconds(model.later ? 2.2 : 0.8)); done() } } }.buttonStyle(.glassProminent).tint(pink).disabled(model.loading || model.progress != nil || (model.drafts.isEmpty && model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)) } }
                }
        }
    }
}
