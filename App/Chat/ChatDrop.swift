import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Whatever another app hands over, by dragging or through the clipboard: pictures, videos, sound and files become attachments, links and words become text.
enum ChatDrop {
    static let types: [UTType] = [.image, .movie, .audio, .url, .text, .data]
    enum Kind { case file(UTType), link, words }

    static func kind(_ provider: NSItemProvider) -> Kind? {
        let known = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        for wanted in [UTType.gif, .image, .movie, .audio] { if let own = known.first(where: { $0.conforms(to: wanted) }) { return .file(own) } }
        // A file also carries its address. Only an address without a file is a link.
        if !known.contains(.fileURL), known.contains(where: { $0.conforms(to: .url) }) { return .link }
        // Dragged words have no name, a text file has one.
        if provider.suggestedName == nil, known.contains(where: { $0.conforms(to: .plainText) }) { return .words }
        return known.first { $0.conforms(to: .data) && !$0.conforms(to: .url) }.map { .file($0) }
    }
    static func hasFiles(_ providers: [NSItemProvider]) -> Bool { providers.contains { if case .file = kind($0) { true } else { false } } }

    /// iOS deletes its copy as soon as the handler returns, so it is moved to a folder of its own and keeps its name.
    static func copy(_ provider: NSItemProvider, _ type: UTType, done: @escaping @Sendable (URL?) -> Void) {
        let name = provider.suggestedName
        _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { source, _ in
            guard let source else { done(nil); return }
            let ending = source.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "bin" : source.pathExtension
            var title = (name ?? source.lastPathComponent).replacingOccurrences(of: "/", with: "-")
            if (title as NSString).pathExtension.lowercased() != ending.lowercased() { title += "." + ending }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true), target = folder.appendingPathComponent(title)
            let kept = (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil && (try? FileManager.default.copyItem(at: source, to: target)) != nil
            done(kept ? target : nil)
        }
    }
}

extension ChatDraftModel {
    /// The loading has to begin before the drop ends; afterwards iOS no longer gives anything away.
    func take(_ providers: [NSItemProvider], words: @escaping @MainActor (String) -> Void) {
        for provider in providers {
            switch ChatDrop.kind(provider) {
            case .file(let type):
                preparing += 1
                ChatDrop.copy(provider, type) { url in
                    Task { @MainActor in
                        let draft = if let url { await ChatDrafts.file(url) } else { ChatDraft?.none }
                        if let url { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                        if let draft { withAnimation(.spring(duration: 0.3)) { self.drafts.append(draft) } } else { self.note = "Das konnte nicht geladen werden." }
                        self.preparing -= 1
                    }
                }
            case .link: _ = provider.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in words(url.absoluteString) } } }
            case .words: _ = provider.loadObject(ofClass: String.self) { value, _ in if let value { Task { @MainActor in words(value) } } }
            case nil: note = "Diesen Inhalt kann RJ Love nicht senden."
            }
        }
    }
}

/// Shown while something from another app hovers over the chat.
struct ChatDropHint: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lifted = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous).fill(tint.opacity(0.10))
            RoundedRectangle(cornerRadius: 34, style: .continuous).strokeBorder(tint.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [9, 8]))
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square.fill").font(.system(size: 38, weight: .semibold)).foregroundStyle(tint).offset(y: lifted ? 3 : -3)
                Text("Hier loslassen").font(.headline)
                Text("Bilder, Videos und Dateien").font(.footnote).foregroundStyle(.secondary)
            }.padding(.horizontal, 30).padding(.vertical, 24).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }.padding(12).allowsHitTesting(false).accessibilityHidden(true)
            .onAppear { if !still { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { lifted = true } } }
    }
}

#if DEBUG
/// Something to drag around in the simulator, which cannot carry a drag from one app to another.
struct ChatDropSource: View {
    private func source(_ title: String, _ make: @escaping () -> NSItemProvider) -> some View { Text(title).frame(width: 90, height: 60).background(.yellow, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.black).onDrag(make) }
    private func file(_ name: String, _ data: Data) -> NSItemProvider {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name); try? data.write(to: url)
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider(); provider.suggestedName = name; return provider
    }
    var body: some View {
        HStack {
            source("Bild") { file("Herz.png", UIImage(systemName: "heart.fill")?.withTintColor(.red).pngData() ?? Data()) }
            source("PDF") { file("Plan.pdf", UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200)).pdfData { $0.beginPage() }) }
            source("Text") { NSItemProvider(object: "Hallo du" as NSString) }
        }
    }
}
#endif
