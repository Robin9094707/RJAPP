import SwiftUI

/// The four steps iOS knows for the temperature of an iPhone.
enum Warmth: String, CaseIterable {
    case nominal, fair, serious, critical
    static var now: Self { switch ProcessInfo.processInfo.thermalState { case .fair: .fair; case .serious: .serious; case .critical: .critical; default: .nominal } }
    init?(_ presence: PresencePayload?) { guard let value = presence?.thermal.flatMap(Self.init(rawValue:)) else { return nil }; self = value }
    var step: Int { Self.allCases.firstIndex(of: self)! + 1 }
    var title: String { switch self { case .nominal: "Normal"; case .fair: "Leicht warm"; case .serious: "Heiß"; case .critical: "Viel zu heiß" } }
    var symbol: String { switch self { case .nominal: "thermometer.low"; case .fair: "thermometer.medium"; case .serious: "thermometer.high"; case .critical: "flame.fill" } }
    var tint: Color { switch self { case .nominal: .green; case .fair: .yellow; case .serious: .orange; case .critical: .red } }
}

/// iOS version and temperature of both, next to each other.
struct PhoneCompareCard: View {
    @Environment(AppState.self) private var app
    var body: some View {
        if app.partner?.presence?.iosVersion != nil || Warmth(app.partner?.presence) != nil {
            VStack(alignment: .leading, spacing: 14) {
                Label("Eure iPhones", systemImage: "iphone.gen3").font(.headline)
                line(app.partner?.displayName ?? "Schatzi", app.partner?.presence?.iosVersion, Warmth(app.partner?.presence))
                Divider()
                line("Du", UIDevice.current.systemVersion, Warmth.now)
            }.frame(maxWidth: .infinity, alignment: .leading).loveCard().accessibilityIdentifier("phone-compare")
        }
    }
    private func line(_ name: String, _ version: String?, _ warmth: Warmth?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.subheadline.weight(.semibold)).lineLimit(1); Text(version.map { "iOS " + $0 } ?? "iOS unbekannt").font(.footnote).foregroundStyle(.secondary).monospacedDigit() }
            Spacer(minLength: 0)
            if let warmth {
                VStack(alignment: .trailing, spacing: 6) {
                    Label(warmth.title, systemImage: warmth.symbol).font(.subheadline.weight(.medium)).labelIconToTitleSpacing(5)
                    HStack(spacing: 3) { ForEach(Warmth.allCases, id: \.self) { step in Capsule().fill(step.step <= warmth.step ? AnyShapeStyle(warmth.tint) : AnyShapeStyle(.quaternary)).frame(width: 22, height: 5) } }
                }.accessibilityElement(children: .ignore).accessibilityLabel("Temperatur \(warmth.title), Stufe \(warmth.step) von 4")
            }
        }
    }
}
