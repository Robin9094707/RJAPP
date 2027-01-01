import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The text field of the chat. A UITextView, because only that one takes stickers, Memoji and GIFs from the keyboard and the clipboard.
struct ChatInput: UIViewRepresentable {
    /// Only so that a change is noticed. What counts is always read from `DraftText`.
    let text: String
    let spans: [TextSpan]
    @Binding var focused: Bool
    let placeholder: String
    let tint: Color
    let received: (ChatDraft) -> Void
    let dropped: ([NSItemProvider]) -> Void
    let hovering: (Bool) -> Void

    final class Field: UITextView {
        var received: ((ChatDraft) -> Void)?
        var dropped: (([NSItemProvider]) -> Void)?
        /// Files and several pictures at once. Copied words keep the usual way, even when a picture comes with them.
        private var filesOnBoard: Bool { let board = UIPasteboard.general; return !board.hasStrings && !board.hasURLs && (board.numberOfItems > 1 || !board.hasImages) && ChatDrop.hasFiles(board.itemProviders) }
        let hint = UILabel()
        /// Heights by width for the words and the size of type they were measured with.
        fileprivate var measured: (words: String, looks: [TextSpan], type: CGFloat, heights: [CGFloat: CGFloat]) = ("", [], 0, [:])
        fileprivate var dressed: [TextSpan] = [], busy = false
        fileprivate var echo = DraftEcho(), shown = "", pasting = false
        #if DEBUG
        var emoji = false
        override var textInputMode: UITextInputMode? { emoji ? UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } : super.textInputMode }
        #endif
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { action == #selector(paste(_:)) && (UIPasteboard.general.hasImages || filesOnBoard) ? true : super.canPerformAction(action, withSender: sender) }
        override func paste(_ sender: Any?) {
            let board = UIPasteboard.general
            if filesOnBoard { dropped?(board.itemProviders); return }
            if let data = board.data(forPasteboardType: UTType.gif.identifier), let draft = ChatDrafts.picture(data, type: .gif) { received?(draft) }
            else if board.hasImages, !board.hasStrings, let data = board.data(forPasteboardType: UTType.png.identifier) ?? board.data(forPasteboardType: UTType.heic.identifier) ?? board.data(forPasteboardType: UTType.jpeg.identifier) ?? board.image?.pngData(), let draft = ChatDrafts.picture(data, type: nil) { received?(draft) }
            else { pasting = true; super.paste(sender); pasting = false }
        }
        override func layoutSubviews() { super.layoutSubviews(); hint.frame = CGRect(x: textContainerInset.left + 1, y: textContainerInset.top, width: bounds.width - 20, height: hint.intrinsicContentSize.height) }
    }
    final class Coordinator: NSObject, UITextViewDelegate, UITextDropDelegate {
        var parent: ChatInput
        init(_ parent: ChatInput) { self.parent = parent }
        func textViewDidChange(_ view: UITextView) {
            takeStickers(view)
            if let field = view as? Field {
                if let rest = field.echo.cleaned(field.text, before: field.shown, dictating: field.textInputMode?.primaryLanguage == "dictation", pasted: field.pasting, at: CACurrentMediaTime()) { field.text = rest; ChatInput.style(field) }
                field.shown = field.text
            }
            (view as? Field)?.hint.isHidden = !view.text.isEmpty
            DraftText.shared.typed(view.text, caret: view.selectedRange.length == 0 ? view.selectedRange.location : nil)
            if let field = view as? Field { ChatInput.dress(field) }
            tell(view); view.invalidateIntrinsicContentSize(); ChatInput.settle(view)
        }
        func textViewDidChangeSelection(_ view: UITextView) { if (view as? Field)?.busy != true { tell(view) } }
        func tell(_ view: UITextView) {
            let range = view.selectedRange, length = DraftText.shared.text.utf16.count
            let next = range.location == NSNotFound || !view.isFirstResponder ? 0..<0 : min(length, range.location)..<min(length, range.location + range.length)
            if DraftText.shared.selection != next { DraftText.shared.selection = next }
        }
        func textViewDidBeginEditing(_ view: UITextView) { if !parent.focused { parent.focused = true } }
        func textViewDidEndEditing(_ view: UITextView) { DraftText.shared.selection = 0..<0; if parent.focused { parent.focused = false } }
        // Words dropped here go where the finger is, as always. Pictures and files become attachments.
        func textDroppableView(_ view: UIView & UITextDroppable, proposalForDrop drop: UITextDropRequest) -> UITextDropProposal {
            guard ChatDrop.hasFiles(drop.dropSession.items.map(\.itemProvider)) else { return drop.suggestedProposal }
            let proposal = UITextDropProposal(operation: .copy); proposal.dropPerformer = .delegate; return proposal
        }
        func textDroppableView(_ view: UIView & UITextDroppable, willPerformDrop drop: UITextDropRequest) {
            let providers = drop.dropSession.items.map(\.itemProvider); if ChatDrop.hasFiles(providers) { parent.dropped(providers) }
        }
        func textDroppableView(_ view: UIView & UITextDroppable, dropSessionDidEnter session: UIDropSession) { if ChatDrop.hasFiles(session.items.map(\.itemProvider)) { parent.hovering(true) } }
        func textDroppableView(_ view: UIView & UITextDroppable, dropSessionDidExit session: UIDropSession) { parent.hovering(false) }
        func textDroppableView(_ view: UIView & UITextDroppable, dropSessionDidEnd session: UIDropSession) { parent.hovering(false) }
        /// Stickers and Genmoji arrive as pictures inside the text: they become real stickers of their own.
        private func takeStickers(_ view: UITextView) {
            var found: [(NSRange, NSAdaptiveImageGlyph)] = []
            view.attributedText.enumerateAttribute(.adaptiveImageGlyph, in: NSRange(location: 0, length: view.attributedText.length)) { value, range, _ in if let glyph = value as? NSAdaptiveImageGlyph { found.append((range, glyph)) } }
            guard !found.isEmpty else { return }
            for (range, glyph) in found.reversed() {
                view.textStorage.deleteCharacters(in: range)
                if let draft = ChatDrafts.sticker(glyph.imageContent) { parent.received(draft) }
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Field {
        let view = Field(); Self.field = view; view.delegate = context.coordinator; view.textDropDelegate = context.coordinator; view.pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: ChatDrop.types.map(\.identifier)); view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body); view.textColor = .label; view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 9, left: 4, bottom: 9, right: 0); view.textContainer.lineFragmentPadding = 1
        view.supportsAdaptiveImageGlyph = true; view.isScrollEnabled = false; view.showsVerticalScrollIndicator = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); view.accessibilityIdentifier = "chat-message-input"
        view.hint.font = view.font; view.hint.adjustsFontForContentSizeCategory = true; view.hint.textColor = .placeholderText; view.addSubview(view.hint)
        return view
    }
    func updateUIView(_ view: Field, context: Context) {
        context.coordinator.parent = self
        view.received = received; view.dropped = dropped; view.tintColor = UIColor(tint); if view.hint.text != placeholder { view.hint.text = placeholder; view.setNeedsLayout() }; view.accessibilityLabel = placeholder
        // Read now: this pass may have been ordered before the last letter was typed.
        let text = DraftText.shared.text
        if view.text != text {
            view.busy = true
            if view.markedTextRange != nil { view.unmarkText() }
            view.text = text; view.shown = text; Self.style(view); view.dressed = []; Self.dress(view)
            view.selectedRange = NSRange(location: text.utf16.count, length: 0); view.busy = false
            view.invalidateIntrinsicContentSize(); Self.settle(view); if view.isScrollEnabled { view.scrollRangeToVisible(view.selectedRange) }
            let keeper = context.coordinator; DispatchQueue.main.async { keeper.tell(view) }
        } else if view.dressed != DraftText.shared.spans { Self.dress(view); view.invalidateIntrinsicContentSize(); Self.settle(view) }
        view.hint.isHidden = !text.isEmpty
        if focused, !view.isFirstResponder { DispatchQueue.main.async { if self.focused { view.becomeFirstResponder() } } }
        else if !focused, view.isFirstResponder { DispatchQueue.main.async { if !self.focused { view.resignFirstResponder() } } }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        // Asked for several widths in every picture that moves. Only new words or another size of type change the answers.
        let width = proposal.width ?? 200, words = uiView.text ?? "", type = uiView.font?.lineHeight ?? 0
        if uiView.measured.type != type || uiView.measured.words != words || uiView.measured.looks != uiView.dressed { uiView.measured = (words, uiView.dressed, type, [:]) }
        if let known = uiView.measured.heights[width] { return CGSize(width: width, height: known) }
        let height = min(uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height, Self.tallest)
        if uiView.measured.heights.count > 24 { uiView.measured.heights = [:] }
        uiView.measured.heights[width] = height
        return CGSize(width: width, height: height)
    }
    private static func style(_ view: UITextView) { view.typingAttributes = [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label]; view.textColor = .label }
    /// The looks inside the field. They never touch the words, the cursor or the selection.
    fileprivate static func dress(_ view: Field) {
        let spans = DraftText.shared.spans
        guard view.markedTextRange == nil, !spans.isEmpty || !view.dressed.isEmpty else { return }
        let all = NSRange(location: 0, length: view.textStorage.length), plain: [NSAttributedString.Key: Any] = [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label]
        view.textStorage.beginEditing(); view.textStorage.setAttributes(plain, range: all)
        RichStyle.paint(view.textStorage, ChatSpans.tidy(spans, length: all.length), tint: view.tintColor, on: UIColor.systemBackground.resolvedColor(with: view.traitCollection))
        view.textStorage.endEditing(); view.dressed = spans; view.typingAttributes = plain
    }
    private static weak var field: Field?
    /// Empties the field in the moment of sending. Waiting for the next pass of the view would leave a gap in which the keyboard puts the old words back.
    static func sent() {
        guard let view = field, !view.text.isEmpty else { return }
        view.echo.went(view.text, at: CACurrentMediaTime())
        if view.markedTextRange != nil { view.unmarkText() }
        view.busy = true; view.text = ""; view.shown = ""; view.dressed = []; style(view); view.busy = false; view.hint.isHidden = false; view.invalidateIntrinsicContentSize(); settle(view)
    }
    private static let tallest: CGFloat = 148
    /// While everything fits there is nothing to scroll. Otherwise the first line slips away for a moment whenever a new one begins.
    static func settle(_ view: UITextView) {
        guard view.bounds.width > 0 else { return }
        let scrolls = view.sizeThatFits(CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude)).height > tallest
        if view.isScrollEnabled != scrolls { view.isScrollEnabled = scrolls; if !scrolls { view.contentOffset = .zero } }
    }
}

/// Turns whatever was chosen into something that can be sent: a copy of the file, a preview and its facts.
enum ChatDrafts {
    static func temporary(_ ending: String) -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ending) }
    static func small(_ file: URL, pixels: Int, quality: Double) -> Data? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) else { return nil }
        return opaque(UIImage(cgImage: image)).jpegData(compressionQuality: quality)
    }
    private static func opaque(_ image: UIImage) -> UIImage { let format = UIGraphicsImageRendererFormat(); format.opaque = true; format.scale = 1; return UIGraphicsImageRenderer(size: image.size, format: format).image { UIColor.white.setFill(); $0.fill(CGRect(origin: .zero, size: image.size)); image.draw(at: .zero) } }
    static func measure(_ file: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double else { return nil }
        return (facts[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }
    static func image(_ file: URL, kind: ChatAttachment.Kind = .image, video: URL? = nil, name: String? = nil) -> ChatDraft {
        let type = UTType(filenameExtension: file.pathExtension) ?? .jpeg, size = measure(file)
        let gif = type == .gif && kind == .image
        return ChatDraft(kind: gif ? .gif : kind, file: file, mime: type.preferredMIMEType ?? "image/jpeg", name: name ?? (gif ? "GIF.gif" : "Foto." + file.pathExtension), video: video, thumb: small(file, pixels: 900, quality: 0.72), preview: kind == .sticker ? nil : small(file, pixels: 36, quality: 0.5)?.base64EncodedString(), width: size.map { Double($0.width) }, height: size.map { Double($0.height) })
    }
    static func video(_ file: URL, name: String? = nil) async -> ChatDraft {
        let asset = AVURLAsset(url: file), poster = await MomentPreparation.videoPoster(file: file), image = poster.flatMap(UIImage.init(data:)), seconds = (try? await asset.load(.duration).seconds) ?? 0
        var tiny: String?
        if let poster { let still = temporary("jpg"); try? poster.write(to: still); tiny = small(still, pixels: 36, quality: 0.5)?.base64EncodedString(); try? FileManager.default.removeItem(at: still) }
        return ChatDraft(kind: .video, file: file, mime: file.pathExtension.lowercased() == "mp4" ? "video/mp4" : "video/quicktime", name: name ?? "Video." + file.pathExtension, thumb: poster, preview: tiny, width: image.map { Double($0.size.width) }, height: image.map { Double($0.size.height) }, duration: seconds.isFinite ? seconds : nil)
    }
    static func picture(_ data: Data, type: UTType?) -> ChatDraft? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let own = (CGImageSourceGetType(source) as String?).flatMap({ UTType($0) }) ?? type else { return nil }
        let file = temporary(own.preferredFilenameExtension ?? "png"); guard (try? data.write(to: file)) != nil else { return nil }
        return image(file)
    }
    /// Keeps the cut-out shape: a sticker is a PNG with a transparent surrounding.
    static func sticker(_ data: Data) -> ChatDraft? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // The glyph carries several sizes; the largest one is the sharpest.
        var best: CGImage?; for index in 0..<CGImageSourceGetCount(source) { if let image = CGImageSourceCreateImageAtIndex(source, index, nil), image.width > best?.width ?? 0 { best = image } }
        guard let best, let png = UIImage(cgImage: best).pngData() else { return nil }
        let file = temporary("png"); guard (try? png.write(to: file)) != nil else { return nil }
        return image(file, kind: .sticker, name: "Sticker.png")
    }
    /// A file from another app: pictures and videos are shown, everything else stays a document.
    static func file(_ source: URL) async -> ChatDraft? {
        let access = source.startAccessingSecurityScopedResource(); defer { if access { source.stopAccessingSecurityScopedResource() } }
        let copy = temporary(source.pathExtension.isEmpty ? "bin" : source.pathExtension); guard (try? FileManager.default.copyItem(at: source, to: copy)) != nil else { return nil }
        let type = UTType(filenameExtension: source.pathExtension) ?? .data, name = source.lastPathComponent
        if type.conforms(to: .image), measure(copy) != nil { return image(copy, name: name) }
        if type.conforms(to: .movie) { return await video(copy, name: name) }
        if type.conforms(to: .audio) { let seconds = try? await AVURLAsset(url: copy).load(.duration).seconds; return ChatDraft(kind: .audio, file: copy, mime: type.preferredMIMEType ?? "audio/mp4", name: name, duration: seconds) }
        return ChatDraft(kind: .file, file: copy, mime: type.preferredMIMEType ?? "application/octet-stream", name: name)
    }
}
import AVFoundation
