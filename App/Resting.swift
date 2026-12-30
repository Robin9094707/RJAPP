import SwiftUI

extension EnvironmentValues {
    /// True while another page lies over this one. Nobody sees its movements then, but they would still cost time.
    @Entry var resting = false
}
/// Reads the open pages in its own small place, so the page itself is not computed anew.
struct RestWhenCovered: ViewModifier {
    @Environment(AppState.self) private var app
    func body(content: Content) -> some View { content.environment(\.resting, !app.path.isEmpty) }
}

/// Rings that spread from a symbol. Core Animation moves them; the app itself has nothing to do meanwhile.
struct SpreadingRings: UIViewRepresentable {
    var color = UIColor.white
    final class Rings: UIView {
        private let rings = (0..<3).map { _ in CAShapeLayer() }
        var color = UIColor.white { didSet { for ring in rings { ring.strokeColor = color.cgColor } } }
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; for ring in rings { ring.fillColor = nil; ring.strokeColor = color.cgColor; ring.lineWidth = 1.5; ring.opacity = 0; layer.addSublayer(ring) } }
        required init?(coder: NSCoder) { nil }
        override func layoutSubviews() { super.layoutSubviews(); for ring in rings { ring.frame = bounds; ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75)).cgPath }; start() }
        override func didMoveToWindow() { super.didMoveToWindow(); start() }
        private func start() {
            for (index, ring) in rings.enumerated() {
                ring.removeAllAnimations(); guard window != nil else { continue }
                let size = CABasicAnimation(keyPath: "transform.scale"); size.fromValue = 1; size.toValue = 1.45
                let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0.4; fade.toValue = 0
                let both = CAAnimationGroup(); both.animations = [size, fade]; both.duration = 2.4; both.repeatCount = .infinity; both.timeOffset = 0.8 * Double(index); both.isRemovedOnCompletion = false
                ring.add(both, forKey: "spread")
            }
        }
    }
    func makeUIView(context: Context) -> Rings { let view = Rings(); view.color = color; return view }
    func updateUIView(_ view: Rings, context: Context) {}
}
