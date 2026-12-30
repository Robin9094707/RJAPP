import SwiftUI

/// The sky above the home screen: sunrise colors in light mode, a warm night in dark mode.
/// It melts into the page instead of ending in a box, and glows once whenever a heart is sent.
struct HomeSky: View {
    var theme = "rose"
    var glow = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false
    var body: some View {
        let sky = colors
        VStack(spacing: 0) {
            sky[0].frame(height: 500)
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.45], [lifted ? 0.62 : 0.38, lifted ? 0.36 : 0.52], [1, 0.4],
                [0, 1], [0.5, 1], [1, 1]
            ], colors: [sky[0], sky[0], sky[0], sky[1], sky[2], sky[3], sky[3], sky[1], sky[2]])
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
        .accessibilityHidden(true).allowsHitTesting(false)
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 2.4)) { lifted = true } } }
        .onChange(of: glow) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.9)) { lifted.toggle() }
        }
    }
    private var colors: [Color] {
        func c(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
        switch (theme, scheme == .dark) {
        case ("ocean", false): return [0xBFE6EC, 0x9FD8E0, 0xB9D3FA, 0xD9ECD8].map(c)
        case ("ocean", true): return [0x06222B, 0x0C3D4A, 0x17596B, 0x12304F].map(c)
        case ("violet", false): return [0xDCD0FA, 0xCDBBF7, 0xF3C3E0, 0xC4CCFB].map(c)
        case ("violet", true): return [0x1A1136, 0x2E1D5C, 0x54307D, 0x1D1F52].map(c)
        case (_, false): return [0xFFDCC8, 0xFFC6B8, 0xFFB3C1, 0xDCC9FB].map(c)
        default: return [0x240B24, 0x4A1238, 0x8A2148, 0x2B1650].map(c)
        }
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
