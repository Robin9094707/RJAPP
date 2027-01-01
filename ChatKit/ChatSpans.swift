import Foundation

/// How some letters of a message look (13.16). Everything left out is as always.
struct TextLook: Codable, Hashable, Sendable {
    /// "thin", "bold" or "heavy".
    var weight: String?
    var italic: Bool?
    var underline: Bool?
    var strike: Bool?
    /// "small", "big" or "huge".
    var size: String?
    /// "round", "serif" or "mono".
    var font: String?
    /// "#rrggbb", two of them for a gradient, or "rainbow".
    var color: String?
    /// One of `TextLook.effects`. Something newer simply stands still.
    var effect: String?
    /// Hidden until the other one taps ("tap") or wipes it free ("wipe").
    var cover: String?
    static let effects = ["shake", "wave", "bounce", "pulse", "dance", "glow", "sparkle", "rainbow"]
    var plain: Bool { self == TextLook() }
}

/// A piece of the text and its look. Places are counted in UTF-16, like in every text field of Apple and on the server.
struct TextSpan: Codable, Hashable, Sendable {
    var at: Int
    var count: Int
    var look: TextLook
    var end: Int { at + count }
    init(at: Int, count: Int, look: TextLook) { self.at = at; self.count = count; self.look = look }
    enum CodingKeys: String, CodingKey { case at, count }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        at = try box.decode(Int.self, forKey: .at); count = try box.decode(Int.self, forKey: .count); look = try TextLook(from: decoder)
    }
    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(at, forKey: .at); try box.encode(count, forKey: .count); try look.encode(to: encoder)
    }
}

/// All rules about looks and their places, without any view. Checked by `ChatSpansSmoke`.
enum ChatSpans {
    static let most = 200

    /// Sorted, inside the text, never over each other, and neighbours with the same look are one.
    static func tidy(_ spans: [TextSpan], length: Int) -> [TextSpan] {
        var result: [TextSpan] = []
        for span in spans.sorted(by: { $0.at < $1.at }) {
            // Numbers may come from anywhere: compared first, added afterwards.
            guard span.at >= 0, span.at < length, span.count > 0, !span.look.plain else { continue }
            let from = max(span.at, result.last?.end ?? 0), to = span.at + min(span.count, length - span.at)
            guard to > from else { continue }
            if let last = result.last, last.end == from, last.look == span.look { result[result.count - 1].count = to - last.at }
            else { result.append(TextSpan(at: from, count: to - from, look: span.look)) }
        }
        return Array(result.prefix(most))
    }
    static func look(at place: Int, in spans: [TextSpan]) -> TextLook { spans.first { $0.at <= place && place < $0.end }?.look ?? TextLook() }

    /// Changes the look of a selection. What was there before and is not touched by the change stays.
    static func change(_ spans: [TextSpan], in range: Range<Int>, length: Int, _ change: (inout TextLook) -> Void) -> [TextSpan] {
        let from = max(0, range.lowerBound), to = min(length, range.upperBound)
        guard to > from else { return spans }
        var result: [TextSpan] = [], place = from
        func put(_ start: Int, _ end: Int, _ look: TextLook) { guard end > start else { return }; var look = look; change(&look); result.append(TextSpan(at: start, count: end - start, look: look)) }
        for span in spans {
            if span.at < from { result.append(TextSpan(at: span.at, count: min(span.end, from) - span.at, look: span.look)) }
            if span.end > to { let start = max(span.at, to); result.append(TextSpan(at: start, count: span.end - start, look: span.look)) }
            let start = max(span.at, from), end = min(span.end, to)
            if end > start { put(place, start, TextLook()); put(start, end, span.look); place = end }
        }
        put(place, to, TextLook())
        return tidy(result, length: length)
    }

    /// The text was changed by typing, dictating or the keyboard: every look stays on its own letters.
    static func follow(_ spans: [TextSpan], from old: String, to new: String, caret: Int? = nil) -> [TextSpan] {
        guard !spans.isEmpty, old != new else { return spans }
        let a = Array(old.utf16), b = Array(new.utf16), shorter = min(a.count, b.count)
        var head = 0, tail = 0
        // Letters that repeat leave open where something was put in ("aa|a"). The cursor knows it.
        let limit = caret.map { min(shorter, b.count >= a.count ? max(0, $0 - (b.count - a.count)) : $0) } ?? shorter
        while head < limit, a[head] == b[head] { head += 1 }
        while tail < shorter - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        let cut = a.count - tail, grown = b.count - a.count, added = b.count - tail - head
        return tidy(spans.compactMap { span in
            // Written before or after it, also right at its edge: the look does not grow.
            if span.end <= head { return span }
            if span.at >= cut { return TextSpan(at: span.at + grown, count: span.count, look: span.look) }
            // Something inside was replaced, or exactly this word: the new letters take its look.
            if span.at <= head, span.end >= cut { return span.count + grown > 0 ? TextSpan(at: span.at, count: span.count + grown, look: span.look) : nil }
            // Only its beginning or its end was replaced.
            if span.at < head { return TextSpan(at: span.at, count: head - span.at, look: span.look) }
            if span.end > cut { return TextSpan(at: head + added, count: span.end - cut, look: span.look) }
            return nil
        }, length: b.count)
    }

    /// Messages travel without blanks around them, so the places move along.
    static func trimmed(_ text: String, _ spans: [TextSpan]) -> (String, [TextSpan]) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !spans.isEmpty, !words.isEmpty, let start = text.range(of: words)?.lowerBound else { return (words, []) }
        let before = text.utf16.distance(from: text.startIndex, to: start), length = words.utf16.count
        return (words, tidy(spans.compactMap { let from = max(0, $0.at - before), to = min(length, $0.end - before); return to > from ? TextSpan(at: from, count: to - from, look: $0.look) : nil }, length: length))
    }

    /// The text with everything hidden blacked out, for lists, quotes and notifications. The server does the same.
    static func covered(_ text: String, _ spans: [TextSpan]?) -> String {
        guard let hidden = spans?.filter({ $0.look.cover != nil }), !hidden.isEmpty else { return text }
        let units = Array(text.utf16); var result = "", place = 0, open = false
        for span in tidy(hidden.map { TextSpan(at: $0.at, count: $0.count, look: TextLook(cover: "tap")) }, length: units.count) {
            if span.at > place || !open { result += String(decoding: units[place..<span.at], as: UTF16.self) + "▒▒▒" }
            place = span.end; open = true
        }
        return result + String(decoding: units[place...], as: UTF16.self)
    }
}
