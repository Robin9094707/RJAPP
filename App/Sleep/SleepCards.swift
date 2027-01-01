import Charts
import SwiftUI

extension SleepStage {
    /// Night colours from deep to light; being awake stands out.
    var glow: Color { switch self {
    case .deep: Color(light: 0x4B3BB8, dark: 0x7A68F0); case .core: Color(light: 0x3E7BE0, dark: 0x4B93F0); case .rem: Color(light: 0x1E9AA3, dark: 0x35B8BF); case .awake: Color(light: 0xE8703A, dark: 0xF08650); default: LovePalette.violet
    } }
    /// Short names for narrow places.
    var brief: String { switch self { case .deep: "Tief"; case .core: "Kern"; case .rem: "REM"; case .awake: "Wach"; default: "Schlaf" } }
}
private extension Color {
    init(light: Int, dark: Int) { self.init(uiColor: UIColor { let v = $0.userInterfaceStyle == .dark ? dark : light; return UIColor(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, alpha: 1) }) }
}

/// The index as a ring.
struct SleepRing: View {
    let score: Int?
    var size: CGFloat = 92
    /// On a coloured bubble the ring takes the colour of the words.
    var ink: Color? = nil
    private var fill: AnyShapeStyle { if let ink { AnyShapeStyle(ink) } else { AnyShapeStyle(LinearGradient(colors: [Color(red: 0.62, green: 0.56, blue: 1), LovePalette.violet], startPoint: .top, endPoint: .bottom)) } }
    var body: some View {
        ZStack {
            Circle().stroke((ink ?? LovePalette.violet).opacity(0.18), lineWidth: size * 0.095)
            Circle().trim(from: 0, to: Double(score ?? 0) / 100).stroke(fill, style: .init(lineWidth: size * 0.095, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(score.map(String.init) ?? "–").font(.system(size: size * 0.34, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
        }.padding(size * 0.05).frame(width: size, height: size).animation(.smooth(duration: 0.6), value: score)
            .accessibilityElement().accessibilityLabel(score.map { "Schlafindex \($0) von 100, \(SleepLevel($0).title)" } ?? "Kein Schlafindex")
    }
}

/// The phases of a night as one bar, each with its name and length.
struct SleepMix: View {
    let night: SleepBrief
    var ink: Color? = nil
    private var parts: [(SleepStage, Int)] { [(SleepStage.deep, night.deepMinutes), (.core, night.coreMinutes), (.rem, night.remMinutes), (.awake, night.awakeMinutes)].compactMap { stage, minutes in minutes.flatMap { $0 > 0 ? (stage, $0) : nil } } }
    var body: some View {
        if night.deepMinutes != nil || night.remMinutes != nil {
            let whole = CGFloat(max(1, parts.map(\.1).reduce(0, +)))
            VStack(alignment: .leading, spacing: 7) {
                GeometryReader { space in
                    HStack(spacing: 2) { ForEach(parts, id: \.0) { stage, minutes in 
                        let room: CGFloat = space.size.width - CGFloat(parts.count - 1) * 2, width: CGFloat = max(4, room * CGFloat(minutes) / whole)
                        let paint: AnyShapeStyle = if let ink { AnyShapeStyle(ink.opacity(shade(stage))) } else { AnyShapeStyle(stage.glow) }
                        RoundedRectangle(cornerRadius: 3).fill(paint).frame(width: width)
                    } }
                }.frame(height: 10).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) { HStack(spacing: 10) { names }; LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) { names } }
            }
        }
    }
    private func shade(_ stage: SleepStage) -> Double { switch stage { case .deep: 1; case .core: 0.7; case .rem: 0.45; default: 0.22 } }
    @ViewBuilder private var names: some View {
        ForEach(parts, id: \.0) { stage, minutes in
            HStack(spacing: 4) { Circle().fill(ink.map { $0.opacity(shade(stage)) } ?? stage.glow).frame(width: 7, height: 7); Text("\(stage.brief) \(SleepText.short(minutes))").font(.caption2.weight(.medium)).monospacedDigit().foregroundStyle(ink?.opacity(0.85) ?? Color.secondary).fixedSize() }.accessibilityElement(children: .combine)
        }
    }
}

/// "Good morning" between the messages: how the night was.
struct ChatSleepCard: View {
    let event: ChatEvent, mine: Bool, theme: ChatTheme, partner: String
    let open: () -> Void
    var body: some View {
        let ink: Color = mine ? theme.ink : .primary
        Button(action: open) {
            VStack(alignment: .leading, spacing: 11) {
                Text(event.title(mine: mine, partner: partner)).font(.headline)
                if let night = event.details.night {
                    HStack(spacing: 13) {
                        SleepRing(score: night.score, size: 62, ink: mine ? ink : nil)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(night.length).font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                            Text(night.clock).font(.footnote).monospacedDigit().opacity(0.75)
                            if let level = night.level { Text("Schlafindex: " + level.title).font(.footnote.weight(.medium)).opacity(0.75) }
                        }
                    }
                    SleepMix(night: night, ink: mine ? ink : nil)
                    if night.estimated == true { Text("Geschätzt, ohne Apple Watch").font(.caption).opacity(0.7) }
                }
            }
            .multilineTextAlignment(.leading).foregroundStyle(ink).padding(.horizontal, 15).padding(.vertical, 12).frame(maxWidth: 290, alignment: .leading)
            .background { BubbleFill(mine: mine, theme: theme) }.contentShape(RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityHint("Öffnet die Schlafseite").accessibilityIdentifier("chat-sleep")
    }
}

/// Sleep in the profile of the other one.
struct PartnerSleep: View {
    @Environment(AppState.self) private var app
    @State private var center = SleepCenter.shared
    var body: some View {
        if center.enabled {
            LoveGroup("Schlaf") {
                Button { app.open(.sleep) } label: {
                    VStack(alignment: .leading, spacing: 15) {
                        HStack(spacing: 15) {
                            if let night = center.state.theirs.night {
                                SleepRing(score: night.score, size: 74)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(night.length).font(.title3.weight(.bold)).foregroundStyle(.primary)
                                    Text(night.clock + (night.level.map { " · " + $0.title } ?? "")).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                    Text(center.now(.theirs)).font(.subheadline.weight(.medium)).foregroundStyle(LovePalette.violet)
                                }
                            } else {
                                LoveIcon(symbol: "moon.zzz.fill", tint: LovePalette.violet, size: 44)
                                VStack(alignment: .leading, spacing: 2) { Text(center.nap(.theirs) != nil ? center.now(.theirs) : center.state.theirs.shared ? "Noch keine Nacht" : "Schlaf wird gerade nicht geteilt").font(.headline).foregroundStyle(.primary); Text("Hier seht ihr, wie ihr geschlafen habt").font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Spacer(minLength: 0); Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }.multilineTextAlignment(.leading)
                        if let nights = center.history(.theirs, days: 30)?.nights, nights.count > 1 { strip(nights) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("partner-sleep")
            }.task(id: center.state.theirs.night?.id) { if center.state.theirs.shared { await center.load(.theirs, days: 30) } }
        }
    }
    /// The last thirty nights, newest on the right.
    private func strip(_ nights: [SleepBrief]) -> some View {
        let scores = nights.compactMap(\.score), average = scores.isEmpty ? nil : scores.reduce(0, +) / scores.count
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(nights.reversed()) { night in Capsule().fill(LovePalette.violet.opacity(night.id == nights[0].id ? 1 : 0.38)).frame(maxWidth: 8).frame(height: max(5, 44 * CGFloat(max(0, (night.score ?? 40) - 30)) / 70)) }
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .bottom).accessibilityHidden(true)
            Text("Letzte 30 Tage" + (average.map { " · Index im Schnitt \($0)" } ?? "")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Shown once on every device: what is new about sleep, and that it can be turned off.
struct SleepIntroSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "moon.zzz.fill").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white).frame(width: 92, height: 92).background(NapLook.night, in: Circle()).accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text("Guten Morgen, ihr zwei").font(.loveDisplay(28, weight: .bold)).multilineTextAlignment(.center)
                    Text("RJ Love merkt jetzt von selbst, wenn einer von euch schläft oder aufwacht.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 18) {
                    line("applewatch", LovePalette.pink, "Mit Apple Watch", "Die Uhr erkennt Schlaf und Aufwachen an Puls und Ruhe. Öffne RJ Love dort einmal und erlaube das Lesen.")
                    line("iphone.gen3", LovePalette.blue, "Ohne Uhr", "Liegt dein iPhone nachts lange still und gesperrt, schätzt RJ Love, dass du schläfst.")
                    line("sun.max.fill", .orange, "Morgens", "\(name) sieht, wie du geschlafen hast: Schlafindex, Phasen und Wachzeiten. Und du siehst die Nacht von \(name).")
                    line("clock.arrow.circlepath", LovePalette.violet, "Eure Nächte bleiben", "Auch frühere Nächte aus Health, bis zu zwei Jahre, kommen auf euren Server.")
                }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
            }.padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).background(LoveBackground())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { go(true) } label: { Group { if busy { ProgressView() } else { Text("Weiter") } }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glassProminent).tint(LovePalette.violet).controlSize(.large).accessibilityIdentifier("sleep-intro-yes")
                Button("Für mich ausschalten") { go(false) }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.vertical, 8).accessibilityIdentifier("sleep-intro-no")
                Text("Auf der Schlafseite kannst du es jederzeit ändern.").font(.caption2).foregroundStyle(.secondary)
            }.disabled(busy).padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8).background(.bar)
        }
        .interactiveDismissDisabled()
    }
    private func line(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 13) { LoveIcon(symbol: symbol, tint: tint, size: 32); VStack(alignment: .leading, spacing: 2) { Text(title).font(.subheadline.weight(.semibold)); Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
    }
    private func go(_ yes: Bool) { busy = true; Task { await SleepCenter.shared.answer(yes); busy = false; dismiss() } }
}
