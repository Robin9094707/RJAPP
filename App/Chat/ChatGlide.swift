import UIKit

/// Carries the list to its end like a soft push with the finger. In every picture the true end is looked up anew, so nothing has to be
/// corrected afterwards, even while rows are measured for the first time or the keyboard moves. SwiftUI's own animated scrolling
/// jumps a lazy list and lets old and new rows lie on top of each other for a moment.
@MainActor final class ChatGlide: NSObject {
    private weak var scroll: UIScrollView?
    private var link: CADisplayLink?
    private var way: CGFloat = 0, began = 0.0
    private var done: (() -> Void)?
    private static let speed = 2 * Double.pi / 0.46
    var running: Bool { link != nil }

    static func end(_ scroll: UIScrollView) -> CGFloat { max(-scroll.adjustedContentInset.top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height) }

    /// At most a good screen of the way is really seen; whatever is farther away begins there.
    func start(_ scroll: UIScrollView, done: @escaping () -> Void) {
        stop()
        self.scroll = scroll; self.done = done
        way = min(max(0, Self.end(scroll) - scroll.contentOffset.y), scroll.bounds.height * 1.1)
        guard way > 1, !UIAccessibility.isReduceMotionEnabled else { scroll.contentOffset.y = Self.end(scroll); stop(); return }
        // The height of rows that were never on the screen is only guessed. Two looks are enough to stand at the right distance.
        for _ in 0..<2 where Self.end(scroll) - way > scroll.contentOffset.y + 1 { scroll.contentOffset.y = Self.end(scroll) - way; scroll.window?.layoutIfNeeded() }
        began = 0
        let link = CADisplayLink(target: self, selector: #selector(step)); link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common); self.link = link
    }
    /// Whoever waits for the end always hears of it, also when a finger takes over.
    func stop() { link?.invalidate(); link = nil; let done = done; self.done = nil; done?() }
    @objc private func step(_ link: CADisplayLink) {
        guard let scroll, scroll.window != nil else { stop(); return }
        if began == 0 { began = link.timestamp }
        // A spring that never swings past its end.
        let time = (link.targetTimestamp - began) * Self.speed, left = way * (1 + time) * exp(-time)
        scroll.contentOffset.y = Self.end(scroll) - (left < 0.4 ? 0 : left)
        if left < 0.4 { stop() }
    }
}
