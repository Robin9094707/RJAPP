import CoreGraphics
import Foundation

/// Where every row of the conversation stands. Pure arithmetic, so it can be tested without a screen (`ChatScrollSmoke`).
///
/// One rule keeps the chat calm: places are always worked out from a row that stays where it is. Older messages
/// therefore get places above it (also negative ones), and nothing that somebody is reading ever moves.
struct ChatPlaces {
    private(set) var ids: [String] = []
    private(set) var tops: [CGFloat] = []
    private(set) var heights: [CGFloat] = []
    private var slots: [String: Int] = [:]
    var spacing: CGFloat = 2.5

    var isEmpty: Bool { ids.isEmpty }
    var minY: CGFloat { tops.first ?? 0 }
    var maxY: CGFloat { tops.last.map { $0 + heights[heights.count - 1] } ?? 0 }
    func index(_ id: String) -> Int? { slots[id] }
    func top(_ id: String) -> CGFloat? { slots[id].map { tops[$0] } }
    func bottom(_ index: Int) -> CGFloat { tops[index] + heights[index] }

    /// New rows. The first known one near `anchor` keeps its place, everything else follows from it.
    mutating func set(_ fresh: [String], anchor: String?, height: (String) -> CGFloat) {
        let old = self
        var keep = 0, y: CGFloat = 0
        var next: [String: Int] = [:]; next.reserveCapacity(fresh.count)
        for (index, id) in fresh.enumerated() { next[id] = index }
        if let anchor, let index = next[anchor], let top = old.top(anchor) { keep = index; y = top }
        else if let index = old.ids.lastIndex(where: { next[$0] != nil }), let slot = next[old.ids[index]] { keep = slot; y = old.tops[index] }
        ids = fresh; slots = next
        heights = fresh.map(height)
        tops = Array(repeating: 0, count: fresh.count)
        spread(from: keep, at: y)
    }
    private mutating func spread(from keep: Int, at y: CGFloat) {
        guard tops.indices.contains(keep) else { return }
        tops[keep] = y
        var index = keep + 1
        while index < tops.count { tops[index] = tops[index - 1] + heights[index - 1] + spacing; index += 1 }
        index = keep - 1
        while index >= 0 { tops[index] = tops[index + 1] - spacing - heights[index]; index -= 1 }
    }
    /// A row turned out taller or lower. `up`: it grows upwards, so what is below it stays. Otherwise what is above stays.
    mutating func resize(_ index: Int, _ height: CGFloat, up: Bool) {
        let more = height - heights[index]
        guard more != 0 else { return }
        heights[index] = height
        if up { for slot in 0...index { tops[slot] -= more } }
        else if index + 1 < tops.count { for slot in (index + 1)..<tops.count { tops[slot] += more } }
    }
    mutating func move(_ step: CGFloat) { for index in tops.indices { tops[index] += step } }

    /// The rows that touch this stretch.
    func rows(from upper: CGFloat, to lower: CGFloat) -> Range<Int> {
        guard !ids.isEmpty, lower >= upper else { return 0..<0 }
        var low = 0, high = ids.count
        while low < high { let middle = (low + high) / 2; if bottom(middle) < upper { low = middle + 1 } else { high = middle } }
        let first = low; high = ids.count
        while low < high { let middle = (low + high) / 2; if tops[middle] <= lower { low = middle + 1 } else { high = middle } }
        return first..<max(first, low)
    }
}

/// Whether the reader is at the end is a choice only a finger or a button makes. A keyboard, a picture that
/// settles or a new message can change the distance, but never that choice.
struct ChatScroll {
    private(set) var follows = true
    private(set) var touching = false
    mutating func moved(gap: Double) { guard gap.isFinite else { return }; follows = gap <= 3 }
    mutating func interaction(_ active: Bool) { touching = active }
    mutating func select(end: Bool) { follows = end }
    /// How far the list goes along when the space below it changes by `step`, for example with the keyboard.
    static func carry(_ step: CGFloat, offset: CGFloat, start: CGFloat, end: CGFloat) -> CGFloat { min(end, max(start, offset + step)) }
}
