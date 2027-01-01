import SwiftUI
import UIKit

/// One thing in the list: a row of the conversation, or one of the few lines around it.
enum ChatLine: Equatable, Identifiable {
    case row(ChatRow), typing(String), begin, older, newer
    var id: String { switch self { case .row(let row): row.id; case .typing: "typing"; case .begin: "begin"; case .older: "older"; case .newer: "newer" } }
    var row: ChatRow? { if case .row(let row) = self { row } else { nil } }
    /// Only these hold the place while something around them changes.
    var stays: Bool { row.map { if case .day = $0.kind { false } else { true } } ?? false }
}

/// What a mounted row shows. SwiftUI watches it, so a changed message is drawn anew and everything else is left alone.
@MainActor @Observable final class ChatRowBox {
    var line: ChatLine
    var mine = false
    var theme = ChatTheme()
    var partner = ""
    var quoted: ChatMessage?
    var highlighted = false
    var resting = false
    /// Most of it is really between header and field.
    var seen = false
    @ObservationIgnored let actions: ChatActions
    @ObservationIgnored weak var view: UIView?
    /// The bubble inside its row, without any scrolling.
    @ObservationIgnored var bubble = CGRect.zero
    @ObservationIgnored var resized: ((CGFloat) -> Void)?
    init(_ line: ChatLine, actions: ChatActions) { self.line = line; self.actions = actions }
    /// Where something in the row is on the screen right now, also in the middle of a movement.
    func onScreen(_ rect: CGRect) -> CGRect {
        guard let view, let parent = view.superview, let window = view.window else { return rect }
        let frame = (view.layer.presentation() ?? view.layer).frame
        return parent.convert(rect.offsetBy(dx: frame.minX, dy: frame.minY), to: window)
    }
}
extension EnvironmentValues { @Entry var chatRowBox: ChatRowBox? = nil }

private struct ChatRowHost: View {
    let box: ChatRowBox
    let app: AppState
    var body: some View {
        content
            .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [box] in box.resized?($0) }
            .coordinateSpace(.named("chat-row")).modifier(ChatRevealShift())
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(app).environment(\.resting, box.resting).environment(\.chatRowBox, box)
    }
    @ViewBuilder private var content: some View {
        switch box.line {
        case .row(let row):
            ChatRowView(row: row, mine: box.mine, theme: box.theme, quoted: box.quoted, quotedMine: box.quoted?.ownerID == ChatStore.shared.me, partner: box.partner, highlighted: box.highlighted, actions: box.actions).equatable().padding(.horizontal, 16)
        case .typing(let kind): TypingBubble(kind: kind).padding(.top, 7).padding(.horizontal, 16)
        case .begin: VStack(spacing: 7) { Image(systemName: "heart.fill").font(.title3).foregroundStyle(box.theme.tint); Text("Hier hat euer Gespräch angefangen.").font(.footnote).foregroundStyle(.secondary) }.padding(.vertical, 26)
        case .older, .newer: ProgressView().frame(height: 44)
        }
    }
}
struct ChatRevealShift: ViewModifier { func body(content: Content) -> some View { content.offset(x: ChatReveal.shared.offset) } }

/// The conversation as a list that never jumps.
///
/// Only the rows on the screen and a narrow margin exist as views, however long the conversation is. Every change is applied at
/// once and completely: rows, heights, keyboard, place. Afterwards each row glides from where it was seen to where it is now, and
/// only its picture moves. So there is never a moment in which the list counts with something that is not true any more.
@MainActor final class ChatListView: UIScrollView, UIScrollViewDelegate {
    struct Look: Equatable { var theme = ChatTheme(); var partner = ""; var highlighted: String?; var resting = false }
    private final class Cell { let box: ChatRowBox; let view: UIView; let content: UIView; init(box: ChatRowBox, view: UIView, content: UIView) { self.box = box; self.view = view; self.content = content } }
    private struct Known { let line: ChatLine; let width, height: CGFloat }
    /// A place to return to: the end, or a row at a height on the screen.
    private enum Hold { case end, row(String, CGFloat), middle(String) }

    private let app: AppState
    private let actions: ChatActions
    var me = ""
    /// Near the end, and near the edges where more has to come.
    var changed: ((Bool) -> Void)?
    var wantsOlder: (() -> Void)?
    var wantsNewer: (() -> Void)?
    var rested: (() -> Void)?

    private(set) var lines: [ChatLine] = []
    private var slots: [String: Int] = [:]
    private var places = ChatPlaces()
    private var cells: [String: Cell] = [:]
    private var known: [String: Known] = [:]
    private var look = Look()
    private var bars = UIEdgeInsets.zero
    private(set) var motion = ChatScroll()
    private let probe = UIView()
    private var waiting = false, down = false, lastY: CGFloat = 0
    private var working = false, near = true, size = CGSize.zero
    /// What was visible before a movement stays until it is over.
    private var trail: (from: CGFloat, to: CGFloat, until: Double)?
    private var target: (id: String, animated: Bool)?
    /// The end of the whole conversation is not loaded, so the last row here is not its end.
    private var open = false
    private static let margin: CGFloat = 420, below: CGFloat = 6

    init(app: AppState, actions: ChatActions) {
        self.app = app; self.actions = actions
        super.init(frame: .zero)
        delegate = self; scrollsToTop = false; alwaysBounceVertical = true; contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .interactive; showsHorizontalScrollIndicator = false; automaticallyAdjustsScrollIndicatorInsets = false
        backgroundColor = .clear; clipsToBounds = true
        topEdgeEffect.style = .soft; bottomEdgeEffect.style = .soft
        NotificationCenter.default.addObserver(self, selector: #selector(textSize), name: UIContentSizeCategory.didChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
    @objc private func textSize() { known = [:]; guard !lines.isEmpty else { return }; change(.now) { remeasure() } }

    // MARK: What can be asked

    private var start: CGFloat { -contentInset.top }
    private var finish: CGFloat { max(start, places.maxY + Self.below + bars.bottom - bounds.height) }
    /// How far the reader is above the end.
    var gap: CGFloat { finish - contentOffset.y }
    private var moving: Bool { isTracking || isDragging || isDecelerating }
    private var window_: ClosedRange<CGFloat> { let y = contentOffset.y + bars.top; return y...max(y, contentOffset.y + bounds.height - bars.bottom) }
    var visible: [String] { guard bounds.height > 0 else { return [] }; return places.rows(from: window_.lowerBound, to: window_.upperBound).map { places.ids[$0] }.filter { cells[$0] != nil } }
    var mounted: Int { cells.count }
    func bubble(_ id: String) -> CGRect? { cells[id].map { $0.box.onScreen($0.box.bubble) } }
    /// How far below its real place the last row is drawn in this moment. Only for measuring.
    var drift: CGFloat { guard let id = lines.last?.id, let cell = cells[id] else { return .nan }; return (cell.view.layer.presentation() ?? cell.view.layer).frame.maxY - contentOffset.y - (bounds.height - bars.bottom - Self.below) }

    // MARK: Changes from outside

    enum Motion { case now, glide, keyboard }
    func show(_ fresh: [ChatLine], look: Look, open: Bool, animated: Bool) {
        let relook = look != self.look
        let previous = self.look; self.look = look; self.open = open
        guard fresh != lines else {
            if relook { for cell in cells.values { dress(cell, previous) } }
            arriveIfWanted(); return
        }
        let old = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), tail = lines.last { $0.stays }?.id, had = !lines.isEmpty
        change(had && animated ? .glide : .now) {
            let anchor = anchorRow(surviving: Set(fresh.map(\.id)))
            lines = fresh; slots = Dictionary(uniqueKeysWithValues: fresh.enumerated().map { ($0.element.id, $0.offset) })
            for line in fresh { if let cell = cells[line.id] { let before = cell.box.line; if before != line { cell.box.line = line }; dress(cell, previous, force: before != line); if before != line { known[line.id] = nil; cell.content.setNeedsLayout() } } }
            for (id, cell) in cells where slots[id] == nil { cell.view.removeFromSuperview(); cells[id] = nil }
            if known.count > fresh.count + 400 { known = known.filter { slots[$0.key] != nil } }
            places.set(fresh.map(\.id), anchor: anchor) { guess($0) }
        } appeared: { id in
            // Only what is new at the end rises into its place. Older rows were always there.
            guard had, old[id] == nil, let tail, let now = self.slots[tail], let index = self.slots[id] else { return false }
            return index > now
        }
        arriveIfWanted()
    }
    func set(bars fresh: UIEdgeInsets) {
        guard fresh != bars else { return }
        let step = fresh.bottom - bars.bottom
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--list-log") { print(String(format: "BARS %.3f top %.1f bottom %.1f -> %.1f size %.1f offset %.1f follows %d cells %d", CACurrentMediaTime(), fresh.top, bars.bottom, fresh.bottom, bounds.height, contentOffset.y, motion.follows ? 1 : 0, cells.count)); fflush(stdout) }
        #endif
        guard bounds.height > 0, !lines.isEmpty else { bars = fresh; setNeedsLayout(); return }
        // While a finger pulls the keyboard down the words stay under the finger. Otherwise the list goes with the keyboard, always.
        let finger = isTracking && isDragging
        change(abs(step) > 24 && !finger ? .keyboard : .now, carry: finger ? 0 : step) { bars = fresh }
    }
    /// To the end, wherever the list is and whatever it is doing.
    func toEnd(animated: Bool = true) {
        halt(); motion.select(end: true); target = nil
        guard !lines.isEmpty, bounds.height > 0 else { return }
        let far = gap > bounds.height * 1.6
        if far, animated { working = true; contentOffset.y = finish - bounds.height; working = false; settle(nil) ; motion.select(end: true) }
        change(animated ? .glide : .now) {}
        tell()
    }
    /// Puts a row in the middle. When it is not loaded yet it follows as soon as it is.
    func go(to id: String, animated: Bool = true) { halt(); motion.select(end: false); target = (id, animated); arriveIfWanted() }
    private func arriveIfWanted() {
        guard let wish = target, let top = places.top(wish.id), bounds.height > 0 else { return }
        target = nil; motion.select(end: false)
        let near = abs(top - contentOffset.y) < bounds.height * 2.5
        change(wish.animated && near ? .glide : .now, hold: .middle(wish.id)) {}
        motion.moved(gap: open ? .greatestFiniteMagnitude : Double(gap)); tell()
    }
    /// Stops a list that still rolls, and lets go of a finger that rests on it.
    private func halt() {
        guard moving else { return }
        panGestureRecognizer.isEnabled = false; panGestureRecognizer.isEnabled = true
        setContentOffset(contentOffset, animated: false); motion.interaction(false)
    }

    // MARK: The one way anything changes

    private func change(_ motion: Motion, carry: CGFloat = 0, hold wanted: Hold? = nil, _ apply: () -> Void, appeared: ((String) -> Bool)? = nil) {
        guard bounds.height > 0 else { apply(); setNeedsLayout(); return }
        let before = places, offset = contentOffset.y, calm = UIAccessibility.isReduceMotionEnabled
        let hold: Hold = wanted ?? (self.motion.follows && !open && !(isTracking || isDragging) ? .end : anchorHold())
        if motion != .now, !calm { trail = (min(offset, trail?.from ?? offset), max(offset + bounds.height, trail?.to ?? 0), CACurrentMediaTime() + 0.7) }
        if case .end = hold, isDecelerating { halt() }
        let seen = Set(cells.keys)
        let curve = motion == .keyboard ? borrowedCurve() : nil
        var goal = hold
        if carry != 0, case .row(let id, let y) = hold { goal = .row(id, y - carry) }
        // The keyboard calls from inside its own animation. iOS would move everything a second time.
        UIView.performWithoutAnimation { working = true; apply(); working = false; settle(goal) }
        guard motion != .now, !calm, window != nil else { return }
        // Each row glides from where it was seen to where it is now.
        let step = contentOffset.y - offset, most = bounds.height * 1.7
        for (id, cell) in cells {
            guard let top = places.top(id) else { continue }
            let fresh = !seen.contains(id) && appeared?(id) == true
            let way = fresh ? step : (before.top(id).map { $0 - offset } ?? top - contentOffset.y) - (top - contentOffset.y)
            if fresh { rise(cell) }
            guard abs(way) > 0.5, abs(way) < most else { continue }
            let glide: CABasicAnimation
            if motion == .keyboard, let curve { glide = curve.copy() as! CABasicAnimation }
            else { let spring = CASpringAnimation(perceptualDuration: 0.36, bounce: 0); spring.duration = spring.settlingDuration; glide = spring }
            glide.keyPath = "position.y"; glide.isAdditive = true; glide.fromValue = way; glide.toValue = 0
            cell.view.layer.add(glide, forKey: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in self?.setNeedsLayout() }
    }
    /// The very movement iOS carries the keyboard with, so the words and the field above it arrive together.
    private func borrowedCurve() -> CABasicAnimation? {
        if probe.superview == nil { probe.isHidden = true; probe.isUserInteractionEnabled = false; UIView.performWithoutAnimation { addSubview(probe) } }
        probe.layer.removeAllAnimations(); probe.center.y += 1
        let found = probe.layer.animation(forKey: "position") as? CABasicAnimation
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--list-log") { print("CURVE", found.map { "\($0) \($0.duration) \(($0 as? CASpringAnimation)?.stiffness ?? 0) \(($0 as? CASpringAnimation)?.damping ?? 0) begin \($0.beginTime)" } ?? "none"); fflush(stdout) }
        #endif
        guard let copy = found?.copy() as? CABasicAnimation else { return nil }
        copy.byValue = nil; copy.delegate = nil; copy.isRemovedOnCompletion = true; return copy
    }
    /// A new row at the end grows into its place.
    private func rise(_ cell: Cell) {
        let mine = cell.box.mine && cell.box.line.row?.message != nil, layer = cell.view.layer, size = cell.view.bounds.size
        let x = (mine ? 0.5 : -0.5) * size.width, y = 0.5 * size.height
        var from = CATransform3DMakeTranslation(x, y + (mine ? 26 : 0), 0)
        from = CATransform3DScale(from, mine ? 1.05 : 0.86, mine ? 0.94 : 0.86, 1); from = CATransform3DTranslate(from, -x, -y, 0)
        let grow = CASpringAnimation(perceptualDuration: 0.36, bounce: 0.12); grow.keyPath = "transform"; grow.fromValue = from; grow.toValue = CATransform3DIdentity; grow.duration = grow.settlingDuration
        let light = CABasicAnimation(keyPath: "opacity"); light.fromValue = 0; light.toValue = 1; light.duration = 0.16
        layer.add(grow, forKey: "rise"); layer.add(light, forKey: "light")
    }
    /// The first row in sight that holds its place, and where it stands.
    private func anchorHold() -> Hold {
        guard let id = anchorRow(surviving: nil), let top = places.top(id) else { return .end }
        return .row(id, top - contentOffset.y)
    }
    private func anchorRow(surviving: Set<String>?) -> String? {
        let fits = { (index: Int) -> Bool in self.lines.indices.contains(index) && self.lines[index].stays && surviving?.contains(self.lines[index].id) != false }
        let range = places.rows(from: window_.lowerBound, to: window_.upperBound)
        if motion.follows, !open, let index = range.last(where: fits) { return places.ids[index] }
        if let index = range.first(where: { fits($0) && places.tops[$0] >= window_.lowerBound - 1 }) ?? range.first(where: fits) { return places.ids[index] }
        return nil
    }
    /// Stands where it should, with every row in sight measured. Rows that were only guessed until now may need a second look.
    private func settle(_ hold: Hold?) {
        guard bounds.height > 0 else { return }
        let was = working; working = true; defer { working = was }
        for _ in 0..<8 {
            fit()
            var wish = contentOffset.y
            switch hold {
            case .end: wish = finish
            case .row(let id, let y): if let top = places.top(id) { wish = top - y }
            case .middle(let id): if let index = places.index(id) { let room = bounds.height - bars.top - bars.bottom; wish = places.tops[index] - bars.top - max(8, (room - places.heights[index]) / 2) }
            case nil: break
            }
            if hold != nil, !(isTracking || isDragging) { wish = min(finish, max(start, wish)) }
            if abs(wish - contentOffset.y) > 0.01 { contentOffset.y = wish }
            if !mount() { break }
        }
    }
    /// The range that can be scrolled. Whoever adds to it must not move anything, so the place is put back at once.
    private func fit() {
        let height = max(1, places.maxY + Self.below), lack = places.maxY + Self.below - height
        let wanted = CGSize(width: bounds.width, height: height)
        var inset = UIEdgeInsets(top: bars.top + 8 - places.minY, left: 0, bottom: bars.bottom + lack, right: 0)
        // A short conversation stands at the bottom, above the field.
        inset.top = max(inset.top, bounds.height - bars.bottom - places.maxY - Self.below)
        guard wanted != contentSize || inset != contentInset else { return }
        let offset = contentOffset
        contentSize = wanted; contentInset = inset
        verticalScrollIndicatorInsets = UIEdgeInsets(top: bars.top, left: 0, bottom: bars.bottom, right: 0)
        if contentOffset != offset { contentOffset = offset }
    }

    // MARK: Rows

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !working, bounds.width > 0, !lines.isEmpty else { return }
        if size != bounds.size {
            let wide = size.width != bounds.width, first = size == .zero
            size = bounds.size
            if wide { known = [:] }
            working = true; if wide { remeasure() }; working = false
            settle(first || motion.follows && !open ? .end : anchorHold()); tell(); arriveIfWanted(); return
        }
        working = true
        // Rows come into sight and may turn out taller than guessed. What can be seen already stays where it is.
        for _ in 0..<4 { if mount() { fit() } else { break } }
        working = false; watchCards()
    }
    /// Cards that want to know whether they were really looked at, and words that move only while somebody can see them.
    private func watchCards() {
        for cell in cells.values {
            let row = cell.box.line.row, card = row?.event?.kind == "instant"
            guard card || row?.message?.payload.formats?.isEmpty == false else { continue }
            let frame = cell.view.frame, shown = min(frame.maxY, contentOffset.y + bounds.height - bars.bottom) - max(frame.minY, contentOffset.y + bars.top)
            let seen = card ? shown > min(frame.height, bounds.height - bars.top - bars.bottom) * 0.6 : shown > 1
            if cell.box.seen != seen { cell.box.seen = seen }
        }
    }
    private func remeasure() {
        let anchor = anchorRow(surviving: nil)
        for cell in cells.values { cell.view.frame.size.width = bounds.width }
        places.set(lines.map(\.id), anchor: anchor) { guess($0) }
    }
    /// True when a height was different from what was assumed.
    private func mount() -> Bool {
        let now = CACurrentMediaTime(), offset = contentOffset.y
        var from = offset - Self.margin, to = offset + bounds.height + Self.margin
        let keep = from...to
        let reach = bounds.height * 1.8
        if let trail { if trail.until > now { from = min(from, max(trail.from, offset - reach)); to = max(to, min(trail.to, offset + bounds.height + reach)) } else { self.trail = nil } }
        let range = places.rows(from: from, to: to), middle = window_
        for (id, cell) in cells { if let index = places.index(id), range.contains(index) || (places.bottom(index) > keep.lowerBound && places.tops[index] < keep.upperBound) { continue }; cell.view.removeFromSuperview(); cells[id] = nil }
        var differs = false
        // From the middle outwards is not needed: a row above the screen grows upwards, one below it downwards.
        // What is in sight comes first and always. The margin around it is filled in small portions between two pictures.
        let sight = places.rows(from: offset - 40, to: offset + bounds.height + 40)
        let order = Array(sight) + (down ? Array(range.suffix(from: max(range.lowerBound, min(sight.upperBound, range.upperBound)))) + range.prefix(upTo: min(range.upperBound, max(sight.lowerBound, range.lowerBound))).reversed() : range.prefix(upTo: min(range.upperBound, max(sight.lowerBound, range.lowerBound))).reversed() + Array(range.suffix(from: max(range.lowerBound, min(sight.upperBound, range.upperBound)))))
        for index in order {
            let line = lines[index]
            if cells[line.id] == nil, !sight.contains(index), CACurrentMediaTime() - now > 0.003 { later(); break }
            let cell = cells[line.id] ?? make(line)
            let height = measure(line, cell)
            if abs(height - places.heights[index]) > 0.4 {
                places.resize(index, height, up: motion.follows && !open ? true : places.bottom(index) <= middle.lowerBound + 1 || (places.tops[index] < middle.lowerBound && places.bottom(index) < middle.upperBound)); differs = true
            }
        }
        for index in range { if let cell = cells[places.ids[index]] { place(cell, index) } }
        return differs
    }
    private func later() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [weak self] in self?.waiting = false; self?.setNeedsLayout() }
    }
    private func place(_ cell: Cell, _ index: Int) {
        let frame = CGRect(x: 0, y: places.tops[index], width: bounds.width, height: places.heights[index])
        guard cell.view.frame != frame else { return }
        UIView.performWithoutAnimation { cell.view.frame = frame; cell.content.frame = cell.view.bounds }
    }
    private func make(_ line: ChatLine) -> Cell {
        let box = ChatRowBox(line, actions: actions), view = UIView()
        let app = app
        let content = UIHostingConfiguration { ChatRowHost(box: box, app: app) }.margins(.all, 0).minSize(width: 0, height: 0).makeContentView()
        let cell = Cell(box: box, view: view, content: content); box.view = view
        dress(cell, Look(), force: true)
        box.resized = { [weak self, weak box] height in if let self, let box { self.resized(box.line.id, height) } }
        content.backgroundColor = .clear; view.addSubview(content); addSubview(view)
        cells[line.id] = cell
        return cell
    }
    private func dress(_ cell: Cell, _ previous: Look, force: Bool = false) {
        let box = cell.box, row = box.line.row
        if force {
            let mine = (row?.message?.ownerID ?? row?.event?.ownerID) == me; if box.mine != mine { box.mine = mine }
            let quoted = row?.message.flatMap(ChatStore.shared.answered); if box.quoted != quoted { box.quoted = quoted }
        }
        if force || look.theme != previous.theme { box.theme = look.theme }
        if force || look.partner != previous.partner { box.partner = look.partner }
        if box.resting != look.resting { box.resting = look.resting }
        let lit = row != nil && look.highlighted == row?.id; if box.highlighted != lit { box.highlighted = lit }
    }
    private func measure(_ line: ChatLine, _ cell: Cell) -> CGFloat {
        if let old = known[line.id], old.width == bounds.width, old.line == line { return old.height }
        let height = cell.content.systemLayoutSizeFitting(CGSize(width: bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        known[line.id] = Known(line: line, width: bounds.width, height: height)
        return height
    }
    /// Good enough for a row nobody has seen yet; it is measured before it comes into sight.
    private func guess(_ id: String) -> CGFloat {
        if let old = known[id], old.width == bounds.width { return old.height }
        guard let index = slots[id] else { return 44 }
        switch lines[index] {
        case .row(let row):
            if case .day = row.kind { return 38 }
            guard let message = row.message else { return 92 }
            let words = CGFloat(message.payload.words.count), across = max(20, (bounds.width - 110) / 8.2)
            return (message.payload.items.contains { $0.visual } ? 240 : message.payload.items.isEmpty ? 0 : 62) + (words > 0 ? 17 + ceil(words / across) * 20.5 : 0) + (row.first ? 7 : 0)
        case .begin: return 96
        default: return 44
        }
    }
    /// A row changed by itself: a transcript opened, a reaction came, a picture told its size.
    private func resized(_ id: String, _ height: CGFloat) {
        guard let index = places.index(id), cells[id] != nil, height > 0 else { return }
        known[id] = Known(line: lines[index], width: bounds.width, height: height)
        guard !working, abs(height - places.heights[index]) > 0.4 else { return }
        let step = height - places.heights[index], up = motion.follows && !open || places.tops[index] < window_.lowerBound - 1
        change(abs(step) > 9 ? .glide : .now, hold: motion.follows && !open && !(isTracking || isDragging) ? .end : .row(up ? places.ids[min(index + 1, places.ids.count - 1)] : id, (up ? places.tops[min(index + 1, places.ids.count - 1)] : places.tops[index]) - contentOffset.y)) { places.resize(index, height, up: up) }
    }

    // MARK: Fingers

    /// Something was loaded: maybe the edge is still close.
    func setNeedsMore() { tell() }
    private func tell() {
        let close = gap < 170 && !open
        if close != near { near = close; changed?(close) }
        guard !lines.isEmpty, size != .zero else { return }
        if contentOffset.y - places.minY < 3200 { wantsOlder?() }
        if open, places.maxY - contentOffset.y < bounds.height + 2400 { wantsNewer?() }
    }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !working else { return }
        down = contentOffset.y > lastY; lastY = contentOffset.y
        if size == bounds.size { motion.moved(gap: open ? .greatestFiniteMagnitude : Double(gap)) }
        tell()
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { target = nil; motion.interaction(true) }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) { if !willDecelerate { rest() } }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rest() }
    /// Nobody moves the list any more: places start from zero again, which changes nothing that can be seen.
    private func rest() {
        motion.interaction(false)
        if abs(places.minY) > 0.5 {
            let step = -places.minY, offset = contentOffset.y
            working = true
            places.move(step); trail = nil
            for (id, cell) in cells { if let index = places.index(id) { place(cell, index) } }
            fit(); contentOffset.y = offset + step
            working = false
        }
        tell(); rested?()
    }
    func forgetHeights() { known = known.filter { cells[$0.key] != nil } }
}

/// What the conversation needs from its list without owning it.
@MainActor final class ChatListLink { weak var view: ChatListView? }

struct ChatList: UIViewRepresentable {
    let link: ChatListLink
    let app: AppState
    let lines: [ChatLine]
    let look: ChatListView.Look
    let open: Bool
    let bars: EdgeInsets
    let animated: Bool
    let actions: ChatActions
    let ready: (ChatListView) -> Void
    func makeUIView(context: Context) -> ChatListView { let view = ChatListView(app: app, actions: actions); view.me = ChatStore.shared.me; link.view = view; EffectSpot.shared.find = { [weak view] id in view?.bubble(id) }; ready(view); return view }
    func updateUIView(_ view: ChatListView, context: Context) {
        view.me = ChatStore.shared.me
        view.set(bars: UIEdgeInsets(top: bars.top, left: 0, bottom: bars.bottom, right: 0))
        view.show(lines, look: look, open: open, animated: animated)
    }
}
