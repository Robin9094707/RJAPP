import SwiftUI

/// Small signs of an iPhone, like the status bar at the top of your own.
struct PhoneStatusStrip: View {
    let presence: PresencePayload
    private struct Sign: Identifiable { let id: String, symbol: String, tint: Color }
    private var signs: [Sign] {
        var list: [Sign] = []
        if presence.networkType != nil { list.append(.init(id: ConnectionLabel.text(presence.networkType, presence.networkDetail), symbol: ConnectionLabel.symbol(presence.networkType), tint: presence.networkType == "offline" ? .orange : LovePalette.blue)) }
        if presence.lowPowerMode == true { list.append(.init(id: "Stromsparen", symbol: "leaf.fill", tint: .orange)) }
        if presence.batteryState == "charging" { list.append(.init(id: "Lädt", symbol: "bolt.fill", tint: .green)) }
        if presence.focused == true { list.append(.init(id: "Fokus an", symbol: "moon.fill", tint: LovePalette.violet)) }
        if presence.isQuiet { list.append(.init(id: "Ruhe", symbol: "bell.slash.fill", tint: LovePalette.violet)) }
        if presence.radioPause != nil { list.append(.init(id: "Funkpause", symbol: "pause.fill", tint: LovePalette.coral)) }
        if let motion = presence.motion, !["Unbekannt", "Stationär"].contains(motion) { list.append(.init(id: motion == "Auto" ? "Im Auto" : motion, symbol: MotionPresentation.symbol(motion), tint: LovePalette.cyan)) }
        return list
    }
    var body: some View {
        if !signs.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(signs) { sign in
                        HStack(spacing: 5) { Image(systemName: sign.symbol).foregroundStyle(sign.tint); Text(sign.id) }
                            .font(.caption.weight(.semibold)).padding(.horizontal, 11).padding(.vertical, 7)
                            .background(.primary.opacity(0.07), in: Capsule()).accessibilityElement(children: .combine)
                    }
                }
            }.scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
}

/// Both iPhones next to each other, held together by a heart.
struct PhonePair: View {
    let mine: PresencePayload?, partner: PresencePayload?
    let partnerName: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var beating = false
    var body: some View {
        HStack(spacing: 0) {
            PhoneMock(name: "Du", presence: mine)
            VStack(spacing: 6) {
                Image(systemName: "heart.fill").font(.title2).foregroundStyle(LovePalette.heart).scaleEffect(beating ? 1.18 : 0.94)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.85).repeatForever(autoreverses: true), value: beating)
                HStack(spacing: 3) { ForEach(0..<3) { _ in Circle().fill(LovePalette.pink.opacity(0.5)).frame(width: 4, height: 4) } }
            }.frame(width: 52).accessibilityHidden(true)
            PhoneMock(name: partnerName, presence: partner)
        }.onAppear { beating = !reduceMotion }
    }
}
private struct PhoneMock: View {
    let name: String
    let presence: PresencePayload?
    private var level: Int? { presence?.batteryLevel }
    private var tint: Color { presence?.batteryState == "charging" ? .green : presence?.lowPowerMode == true ? .yellow : (level ?? 100) <= 20 ? .red : .green }
    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 4) {
                Text(ConnectionLabel.text(presence?.networkType, presence?.networkDetail)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                if presence?.focused == true { Image(systemName: "moon.fill") }
                if presence?.isQuiet == true { Image(systemName: "bell.slash.fill") }
                Image(systemName: ConnectionLabel.symbol(presence?.networkType))
            }.font(.system(size: 11, weight: .bold, design: .rounded)).padding(.top, 14)
            PartnerAvatar(name: name, size: 50)
            Text(name).font(.system(.subheadline, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            VStack(spacing: 5) {
                GeometryReader { size in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.1))
                        Capsule().fill(tint.gradient).frame(width: max(8, size.size.width * Double(level ?? 0) / 100))
                    }
                }.frame(height: 9)
                HStack(spacing: 4) {
                    if presence?.batteryState == "charging" { Image(systemName: "bolt.fill").foregroundStyle(.green) } else if presence?.lowPowerMode == true { Image(systemName: "leaf.fill").foregroundStyle(.orange) }
                    Text(level.map { "\($0) %" } ?? "–").monospacedDigit().contentTransition(.numericText())
                }.font(.system(.footnote, design: .rounded, weight: .bold))
            }
            Label(MotionPresentation.title(presence?.motion ?? "Unbekannt") == "Noch keine Bewegung erkannt" ? "–" : MotionPresentation.title(presence?.motion ?? ""), systemImage: MotionPresentation.symbol(presence?.motion ?? "")).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14).padding(.bottom, 16).frame(maxWidth: .infinity)
        .background(LoveSurface.card, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.primary.opacity(0.16), lineWidth: 3) }
        .overlay(alignment: .top) { Capsule().fill(.primary.opacity(0.75)).frame(width: 34, height: 9).padding(.top, 8) }
        .accessibilityElement(children: .combine)
    }
}
