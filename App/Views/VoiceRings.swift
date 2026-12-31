import SwiftUI


/// Rings that travel outwards while someone is speaking; their size follows the voice.
struct VoiceRings: View {
    let active: Bool
    let level: Double
    var tint: Color = LovePalette.pink
    var size: CGFloat = 96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            if active && reduceMotion { Circle().fill(tint.opacity(0.2)).frame(width: size * 1.3, height: size * 1.3) }
            else if active {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    let time = context.date.timeIntervalSinceReferenceDate / 1.8
                    ZStack { ForEach(0..<3) { ring in
                        let phase = (time + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
                        Circle().fill(tint.opacity((1 - phase) * 0.28))
                            .frame(width: size, height: size).scaleEffect(1 + phase * (0.35 + level * 0.75))
                    } }
                }.transition(.opacity)
            }
        }.frame(width: size, height: size).accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// Partner picture with the battery drawn as a ring around it.
struct BatteryRingAvatar: View {
    let name: String
    let level: Int?
    var charging = false
    var size: CGFloat = 60
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var tint: Color { charging ? .green : (level ?? 100) <= 10 ? .red : (level ?? 100) <= 20 ? .orange : .green }
    var body: some View {
        PartnerAvatar(name: name, size: size - 10)
            .frame(width: size, height: size)
            .overlay {
                if level != nil {
                    Circle().stroke(.primary.opacity(0.12), lineWidth: 3)
                    Circle().trim(from: 0, to: shown).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }
            }
            .onAppear { update() }.onChange(of: level) { _, _ in update() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name + (level.map { ", Akku \($0) Prozent" } ?? ""))
    }
    private func update() { withAnimation(reduceMotion ? nil : .smooth(duration: 0.9)) { shown = Double(level ?? 0) / 100 } }
}

