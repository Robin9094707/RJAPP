import SwiftUI

/// How a bubble arrives: it slams down, swells up or appears softly.
struct ChatArrival: ViewModifier {
    let effect: ChatEffect?
    let trigger: Int
    let mine: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    private struct Pose { var scale = 1.0, turn = 0.0, x = 0.0, y = 0.0, opacity = 1.0 }
    func body(content: Content) -> some View {
        if let effect, !calm, [.slam, .loud, .gentle].contains(effect) {
            content.keyframeAnimator(initialValue: Pose(), trigger: trigger) { view, pose in
                view.scaleEffect(pose.scale, anchor: mine ? .bottomTrailing : .bottomLeading).rotationEffect(.degrees(pose.turn)).offset(x: pose.x, y: pose.y).opacity(pose.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    switch effect {
                    case .slam: MoveKeyframe(2.3); CubicKeyframe(2.5, duration: 0.18); CubicKeyframe(0.92, duration: 0.13); SpringKeyframe(1, duration: 0.4, spring: .bouncy)
                    case .loud: MoveKeyframe(0.6); SpringKeyframe(1.75, duration: 0.45, spring: .bouncy); LinearKeyframe(1.75, duration: 0.55); SpringKeyframe(1, duration: 0.5, spring: .snappy)
                    default: MoveKeyframe(0.45); LinearKeyframe(0.5, duration: 0.9); CubicKeyframe(1, duration: 1.1)
                    }
                }
                KeyframeTrack(\.turn) {
                    if effect == .loud { LinearKeyframe(0, duration: 0.35); for k in 0..<9 { LinearKeyframe(k.isMultiple(of: 2) ? 3.2 : -3.2, duration: 0.07) }; LinearKeyframe(0, duration: 0.07) }
                    else if effect == .slam { MoveKeyframe(-7); LinearKeyframe(-7, duration: 0.18); CubicKeyframe(0, duration: 0.13) } else { LinearKeyframe(0, duration: 0.1) }
                }
                KeyframeTrack(\.opacity) {
                    if effect == .gentle { MoveKeyframe(0); CubicKeyframe(0.55, duration: 0.9); CubicKeyframe(1, duration: 1.1) } else { MoveKeyframe(0); LinearKeyframe(1, duration: 0.12) }
                }
            }
        } else { content }
    }
}

/// Invisible ink: glittering dust that a finger wipes away.
struct ChatInk: ViewModifier {
    // The positions never change. Only the small movements depend on the clock.
    private static let seeds: [CGPoint] = (0..<520).map { index in
        let a = sin(Double(index) * 12.9898) * 43758.5453
        let b = sin(Double(index) * 78.233) * 12543.123
        return CGPoint(x: a - floor(a), y: b - floor(b))
    }
    let active: Bool
    let dust: Color
    @State private var revealed = false
    @State private var hiding: Task<Void, Never>?
    @Environment(\.resting) private var resting
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content) -> some View {
        if active {
            content.blur(radius: revealed ? 0 : 14).opacity(revealed ? 1 : 0.25)
                .overlay {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: revealed || calm || resting)) { line in
                        Canvas(rendersAsynchronously: true) { c, s in
                            let t = line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000)
                            let count = Int(min(520, s.width * s.height / 34))
                            // Batch equally bright dots, keeping the colour dynamic in dark mode.
                            var paths = Array(repeating: Path(), count: 16)
                            for i in 0..<count {
                                let seed = Self.seeds[i], phase = Double(i)
                                let x = seed.x * s.width + sin(t * 1.3 + phase) * 3
                                let y = seed.y * s.height + cos(t * 1.1 + phase) * 3
                                let d = 0.8 + abs(sin(t * 2 + phase * 1.7)) * 1.7
                                let level = Int((15 * abs(sin(t * 1.6 + phase))).rounded())
                                paths[level].addEllipse(in: CGRect(x: x, y: y, width: d, height: d))
                            }
                            for i in paths.indices where !paths[i].isEmpty {
                                c.fill(paths[i], with: .color(dust.opacity(0.35 + 0.04 * Double(i))))
                            }
                        }
                    }.opacity(revealed ? 0 : 1).allowsHitTesting(false)
                }
                .contentShape(Rectangle()).onTapGesture { show() }
                .animation(.easeInOut(duration: 0.5), value: revealed)
                .accessibilityElement(children: revealed ? .combine : .ignore).accessibilityLabel(revealed ? "" : "Nachricht mit Geheimtinte. Doppeltippen zum Lesen.").accessibilityAction { show() }
        } else { content }
    }
    private func show() { revealed.toggle(); Haptics.impact(.soft); hiding?.cancel(); if revealed { hiding = Task { try? await Task.sleep(for: .seconds(10)); if !Task.isCancelled { revealed = false } } } }
}
