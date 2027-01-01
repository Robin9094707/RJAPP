import Foundation

/// Reading position is a choice. A keyboard resize, an image settling or an outbox
/// acknowledgement can change the measured gap but cannot make that choice.
struct ChatScroll {
    enum Correction: Equatable { case none, follow, closeHole }
    private(set) var follows = true
    private(set) var touching = false
    private(set) var generation = 0
    private(set) var gap: Double = 0

    mutating func measure(_ value: Double) {
        guard value.isFinite else { return }
        gap = value
        if gap >= -3 { follows = true }
        else if touching { follows = false }
    }

    mutating func interaction(_ active: Bool) {
        if active && !touching { generation += 1 }
        touching = active
    }

    mutating func select(end: Bool) {
        generation += 1
        follows = end
    }

    func correction(idle: Bool, visible: Bool, newer: Bool) -> Correction {
        guard idle, visible, !touching else { return .none }
        if gap > 2 { return .closeHole }
        if follows && !newer && gap < -3 { return .follow }
        return .none
    }
}
