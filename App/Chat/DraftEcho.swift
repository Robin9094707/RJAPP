import Foundation

/// Dictation of iOS goes on for a moment after a message was sent, and then writes its whole sentence into the empty field again.
/// This recognizes exactly that: the words that just went out, put back in one piece. What somebody types or pastes is never touched.
struct DraftEcho {
    private(set) var sent = ""
    private var until = 0.0
    private static let patience = 4.0

    mutating func went(_ text: String, at now: Double) { sent = text.trimmingCharacters(in: .whitespacesAndNewlines); until = sent.isEmpty ? 0 : now + Self.patience }
    mutating func forget() { sent = ""; until = 0 }

    /// What may stay of the new text, or nothing when there is nothing to correct.
    mutating func cleaned(_ text: String, before: String, dictating: Bool, pasted: Bool, at now: Double) -> String? {
        guard !sent.isEmpty, now < until else { return nil }
        if pasted { forget(); return nil }
        let words = Self.words(sent)
        guard !words.isEmpty, dictating || words.count > 1 else { return nil }
        // Typing brings one letter or one word of the keyboard at a time. An echo comes as a whole.
        guard text.count - before.count >= min(sent.count, 200) * 3 / 4, text.count > before.count else { return nil }
        guard let rest = Self.rest(of: text, after: words) else { return nil }
        // While it is still listening the same sentence comes back with every new word.
        until = now + Self.patience
        return rest
    }

    /// Compares only the words: dictation still changes capitals, commas and full stops afterwards.
    private static func words(_ text: String) -> [String] { text.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() } }
    private static func rest(of text: String, after words: [String]) -> String? {
        var place = text.startIndex
        for word in words {
            while place < text.endIndex, !text[place].isLetter, !text[place].isNumber { place = text.index(after: place) }
            var end = place
            while end < text.endIndex, text[end].isLetter || text[end].isNumber { end = text.index(after: end) }
            guard place < end, text[place..<end].lowercased() == word else { return nil }
            place = end
        }
        return String(text[place...].drop { !$0.isLetter && !$0.isNumber })
    }
}
