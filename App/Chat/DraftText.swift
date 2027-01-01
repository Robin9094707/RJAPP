import Foundation
import Observation

/// What stands in the input field of the chat: the words and how they look. There is only this one place for it.
/// Dictation used to add to a copy of the field from an earlier moment, and so brought back words that had long been sent.
@MainActor @Observable final class DraftText {
    static let shared = DraftText()
    private(set) var text: String
    private(set) var spans: [TextSpan]
    /// What is selected in the field, in UTF-16.
    var selection: Range<Int> = 0..<0
    @ObservationIgnored private let key: String
    @ObservationIgnored private let store: UserDefaults
    static let limit = 4000

    init(key: String? = nil, store: UserDefaults = .standard) {
        var name = "rjlove.chat-draft"
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { name = "rjlove.preview-chat-draft" }
        #endif
        self.key = key ?? name; self.store = store
        let words = store.string(forKey: self.key) ?? ""
        text = words
        spans = ChatSpans.tidy(store.data(forKey: self.key + "-look").flatMap { try? JSONDecoder().decode([TextSpan].self, from: $0) } ?? [], length: words.utf16.count)
    }

    func set(_ words: String, _ looks: [TextSpan] = []) {
        text = words; spans = ChatSpans.tidy(looks, length: words.utf16.count)
        if selection.upperBound > words.utf16.count { selection = 0..<0 }
        keep()
    }
    func clear() { guard !text.isEmpty || !spans.isEmpty else { return }; set("") }
    /// The field itself has changed.
    func typed(_ words: String, caret: Int? = nil) {
        guard words != text else { return }
        set(words, ChatSpans.follow(spans, from: text, to: words, caret: caret))
    }
    /// Dictated or dropped words come after what is there. Nothing is replaced. Gives back whether everything fitted.
    @discardableResult func append(_ words: String, by gap: String = " ") -> Bool {
        let more = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !more.isEmpty else { return true }
        let apart = text.isEmpty || text.last?.isWhitespace == true ? "" : gap, whole = text + apart + more
        set(whole.count > Self.limit ? String(whole.prefix(max(Self.limit, text.count))) : whole, spans)
        return whole.count <= Self.limit
    }
    func change(_ change: (inout TextLook) -> Void) { spans = ChatSpans.change(spans, in: selection, length: text.utf16.count, change); keep() }
    /// What the first letter of the selection looks like. The buttons show that.
    var look: TextLook { ChatSpans.look(at: selection.lowerBound, in: spans) }

    private func keep() {
        store.set(text, forKey: key)
        if spans.isEmpty { store.removeObject(forKey: key + "-look") } else { store.set(try? JSONEncoder().encode(spans), forKey: key + "-look") }
    }
}
