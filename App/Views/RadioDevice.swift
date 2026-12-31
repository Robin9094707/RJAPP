import Network
import SwiftUI

/// Housing colours of the walkie-talkie.
enum RadioCase: String, CaseIterable, Identifiable {
    case graphite, rose, ocean, cream
    var id: String { rawValue }
    var title: String { switch self { case .graphite: "Graphit"; case .rose: "Rosé"; case .ocean: "Ozean"; case .cream: "Creme" } }
    var light: Color { rgb(self == .graphite ? 0x4A4C55 : self == .rose ? 0xE58AA0 : self == .ocean ? 0x3F8792 : 0xF1E6D6) }
    var dark: Color { rgb(self == .graphite ? 0x1E1F25 : self == .rose ? 0xA94562 : self == .ocean ? 0x164A55 : 0xCDBBA3) }
    /// Print on the housing.
    var ink: Color { self == .cream ? rgb(0x4B3B2C) : .white }
    private func rgb(_ hex: UInt32) -> Color { Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// Antenna, volume knob and housing. The content sits on the front panel.
struct RadioBody<Content: View>: View {
    let style: RadioCase
    let sending: Bool
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom) {
                antenna
                Spacer()
                knob
            }.padding(.horizontal, 34).zIndex(0)
            content
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { housing }
                .zIndex(1)
        }
    }
    private var metal: LinearGradient { LinearGradient(colors: [Color(white: 0.16), Color(white: 0.42), Color(white: 0.12)], startPoint: .leading, endPoint: .trailing) }
    private var antenna: some View {
        VStack(spacing: 0) {
            Capsule().fill(metal).frame(width: 13, height: 54)
                .overlay(alignment: .top) { Circle().fill(sending ? LovePalette.pink : .clear).frame(width: 7).blur(radius: sending ? 2 : 0).padding(.top, 5) }
            UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).fill(metal).frame(width: 26, height: 16)
        }.accessibilityHidden(true)
    }
    private var knob: some View {
        UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7).fill(metal).frame(width: 46, height: 20)
            .overlay { HStack(spacing: 4) { ForEach(0..<7) { _ in Rectangle().fill(.black.opacity(0.35)).frame(width: 1.5) } }.padding(.vertical, 3) }
            .accessibilityHidden(true)
    }
    private var housing: some View {
        RoundedRectangle(cornerRadius: 44, style: .continuous)
            .fill(LinearGradient(colors: [style.light, style.dark], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.04), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom), lineWidth: 2) }
            .overlay { RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(.black.opacity(0.16), lineWidth: 1).padding(8) }
            .shadow(color: .black.opacity(0.35), radius: 22, y: 14)
    }
}

/// How good the reception is, in the three steps iOS tells apps. The bars of the status bar are not available.
enum Reception: String {
    case minimal, moderate, good
    init?(_ path: NWPath) {
        guard path.status == .satisfied, path.usesInterfaceType(.wifi) || path.usesInterfaceType(.cellular) else { return nil }
        switch path.linkQuality { case .minimal: self = .minimal; case .moderate: self = .moderate; case .good: self = .good; default: return nil }
    }
    init?(_ presence: PresencePayload?) {
        guard let presence, ["wifi", "cellular"].contains(presence.networkType), let value = presence.linkQuality.flatMap(Self.init(rawValue:)) else { return nil }
        self = value
    }
    var fill: Double { switch self { case .minimal: 0.25; case .moderate: 0.6; case .good: 1 } }
    var title: String { switch self { case .minimal: "schwach"; case .moderate: "mittel"; case .good: "gut" } }
}
/// Wi-Fi waves or mobile bars, filled as far as the reception reaches. Without a judgement from iOS the plain symbol stays.
struct ReceptionIcon: View {
    let type: String?, reception: Reception?
    var body: some View {
        if let reception { Image(systemName: type == "cellular" ? "cellularbars" : "wifi", variableValue: reception.fill) }
        else { Image(systemName: ConnectionLabel.symbol(type)) }
    }
}

/// How somebody is connected, as far as iOS tells: Wi-Fi or the mobile generation.
struct ConnectionLabel: View {
    let type: String?, detail: String?
    var reception: Reception? = nil
    static func text(_ presence: PresencePayload?) -> String { text(presence?.networkType, presence?.networkDetail) + (Reception(presence).map { " · " + $0.title } ?? "") }
    static func text(_ type: String?, _ detail: String?) -> String {
        switch type { case "wifi": "WLAN"; case "cellular": detail ?? "Mobil"; case "ethernet": "LAN"; case "offline": "Offline"; default: "–" }
    }
    static func symbol(_ type: String?) -> String {
        switch type { case "wifi": "wifi"; case "cellular": "antenna.radiowaves.left.and.right"; case "ethernet": "cable.connector"; default: "wifi.slash" }
    }
    var body: some View {
        HStack(spacing: 4) { ReceptionIcon(type: type, reception: reception); Text(Self.text(type, detail)) }
            .accessibilityElement(children: .ignore).accessibilityLabel("Verbindung: " + Self.text(type, detail) + (reception.map { ", Empfang " + $0.title } ?? ""))
    }
}

/// Backlit display.
struct RadioDisplay: View {
    let partner: String, state: String, detail: String?
    let presence: PresencePayload?
    let ownType: String, ownDetail: String?
    let active: Bool, sending: Bool, lit: Bool
    let level: Double, seconds: Double
    private static let ink = Color(red: 0.09, green: 0.15, blue: 0.11)
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 10) {
                Text("DU")
                ConnectionLabel(type: ownType, detail: ownDetail, reception: DeviceStatusService.shared.reception)
                Spacer()
                Text("KANAL 1")
                Image(systemName: lit ? "lock.open.fill" : "powersleep").accessibilityHidden(true)
            }.font(.system(.caption2, design: .monospaced, weight: .bold))
            Rectangle().fill(Self.ink.opacity(0.25)).frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text(partner).font(.system(.title2, design: .monospaced, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                Spacer()
                if active { Text(String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)).font(.system(.title3, design: .monospaced, weight: .bold)).contentTransition(.numericText()) }
            }
            Text(state).font(.system(.footnote, design: .monospaced, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8).contentTransition(.opacity)
            if active { meter } else {
                HStack(spacing: 12) {
                    if let type = presence?.networkType { ConnectionLabel(type: type, detail: presence?.networkDetail, reception: Reception(presence)) }
                    if let audio = presence?.audio, audio.worn {
                        HStack(spacing: 4) { Image(systemName: audio.symbol); if let volume = audio.volume { Text("\(Int((volume * 100).rounded())) %") } }
                            .accessibilityElement(children: .ignore).accessibilityLabel("Hört über " + audio.title)
                    }
                    if let battery = presence?.batteryLevel {
                        HStack(spacing: 4) { Image(systemName: presence?.batteryState == "charging" ? "bolt.fill" : battery <= 20 ? "battery.25percent" : "battery.75percent"); Text("\(battery) %") }
                            .accessibilityElement(children: .ignore).accessibilityLabel("Akku \(battery) Prozent")
                    }
                    Spacer()
                    if let detail { Text(detail).lineLimit(1).minimumScaleFactor(0.7) }
                }.font(.system(.caption, design: .monospaced, weight: .bold)).frame(height: 18)
            }
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 15).padding(.vertical, 13)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: sending ? [Color(red: 1, green: 0.80, blue: 0.62), Color(red: 0.98, green: 0.63, blue: 0.55)] : lit ? [Color(red: 0.80, green: 0.93, blue: 0.76), Color(red: 0.62, green: 0.82, blue: 0.64)] : [Color(red: 0.66, green: 0.71, blue: 0.64), Color(red: 0.55, green: 0.60, blue: 0.54)], startPoint: .top, endPoint: .bottom))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.black.opacity(0.55), lineWidth: 3) }
                .shadow(color: lit ? Color(red: 0.6, green: 0.9, blue: 0.6).opacity(0.25) : .clear, radius: 12)
        }
        .animation(LoveMotion.gentle, value: sending).animation(LoveMotion.gentle, value: lit)
    }
    private var meter: some View {
        HStack(spacing: 3) {
            ForEach(0..<22, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1.5).fill(Self.ink.opacity(Double(index) / 22 < max(0.05, level) ? 0.95 : 0.16)).frame(height: 18)
            }
        }.animation(.linear(duration: 0.12), value: level).accessibilityHidden(true)
    }
}

/// Speaker holes that light up with the voice.
struct RadioGrille: View {
    let level: Double, tint: Color
    var body: some View {
        Canvas { context, size in
            let gap: CGFloat = 13, columns = Int(size.width / gap), rows = Int(size.height / gap)
            guard columns > 1, rows > 0 else { return }
            let left = (size.width - CGFloat(columns - 1) * gap) / 2, top = (size.height - CGFloat(rows - 1) * gap) / 2
            for row in 0..<rows { for column in 0..<columns {
                let x = left + CGFloat(column) * gap, y = top + CGFloat(row) * gap
                let distance = hypot((x - size.width / 2) / size.width * 2, (y - size.height / 2) / max(size.height, 1) * 1.4)
                let glow = max(0, min(1, level * 1.7 - distance))
                let hole = Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                context.fill(hole, with: .color(.black.opacity(0.42)))
                if glow > 0.02 { context.fill(hole, with: .color(tint.opacity(glow))) }
            } }
        }
        .animation(.linear(duration: 0.12), value: level).accessibilityHidden(true)
    }
}

struct RadioKey: View {
    let title: String, symbol: String, style: RadioCase
    var badge = 0, on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(on ? LovePalette.pink : .white).frame(height: 20).contentTransition(.symbolEffect(.replace))
                Text(title).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.25), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
                    .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14)) }
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            }
            .overlay(alignment: .topTrailing) {
                if badge > 0 { Text("\(badge)").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(LovePalette.pink, in: Capsule()).offset(x: 4, y: -5) }
            }
        }.buttonStyle(.lovePress).accessibilityLabel(badge > 0 ? "\(title), \(badge) neu" : title)
    }
}

/// Choose, record or import a sound for each moment, plus the housing colour.
struct RadioStyleView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tones = RadioTones.shared
    @State private var radio = RadioService.shared
    @State private var importing: RadioTones.Slot?
    @AppStorage("rjlove.radio-case") private var style = RadioCase.graphite
    @AppStorage("rjlove.radio-activity") private var activity = true
    var body: some View {
        NavigationStack {
            Form {
                Section("Gehäuse") {
                    HStack(spacing: 12) {
                        ForEach(RadioCase.allCases) { option in
                            Button { style = option; Haptics.selection() } label: {
                                VStack(spacing: 7) {
                                    Circle().fill(LinearGradient(colors: [option.light, option.dark], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 44, height: 44)
                                        .overlay { Circle().strokeBorder(style == option ? LovePalette.pink : .primary.opacity(0.15), lineWidth: style == option ? 3 : 1).padding(-4) }
                                    Text(option.title).font(.caption)
                                }.frame(maxWidth: .infinity)
                            }.buttonStyle(.plain).accessibilityAddTraits(style == option ? .isSelected : [])
                        }
                    }.padding(.vertical, 6)
                }
                Section {
                    Toggle("Funktöne", isOn: $tones.enabled)
                    if let error = tones.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                } footer: { Text("Beim Sprechen über die Funk-Anzeige von iOS spielt das System zusätzlich seinen eigenen kurzen Ton. Den kann keine App abschalten.") }
                if tones.enabled { ForEach(RadioTones.Slot.allCases) { slot in section(slot) } }
                Section {
                    Toggle("Live-Aktivität beim Funken", isOn: $activity)
                    Toggle("RJ Love immer mit Funk öffnen", isOn: $radio.alwaysOpen)
                } header: { Text("Anzeige") } footer: { Text("Nach einem Funkspruch erscheint es von selbst wieder. Es läuft immer nur eine Live-Aktivität für euch.") }
            }
            .lovePage().navigationTitle("Funkgerät anpassen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }), allowedContentTypes: [.audio]) { [importing] result in
                if let importing, case .success(let url) = result { tones.adopt(url, for: importing) }
            }
            .onDisappear { tones.finishRecording() }
        }
    }
    private func section(_ slot: RadioTones.Slot) -> some View {
        Section {
            Picker(selection: Binding(get: { tones.tone(slot) }, set: { tones.choose($0, for: slot); tones.preview($0, slot: slot) })) {
                ForEach(RadioTones.Tone.allCases.filter { $0 != .custom || tones.hasCustom(slot) }) { Text($0.title).tag($0) }
            } label: { Label(slot.title, systemImage: slot.symbol) }
            HStack {
                Button("Anhören", systemImage: "play.fill") { tones.preview(tones.tone(slot), slot: slot) }
                Spacer()
                Button(tones.recording == slot ? "Stopp" : "Aufnehmen", systemImage: tones.recording == slot ? "stop.fill" : "mic.fill") {
                    if tones.recording == slot { tones.finishRecording() } else { Task { await tones.startRecording(slot) } }
                }.tint(tones.recording == slot ? .red : LovePalette.pink).disabled(tones.recording != nil && tones.recording != slot)
                Spacer()
                Button("Datei", systemImage: "folder") { importing = slot }
            }.buttonStyle(.borderless).font(.subheadline)
        } footer: { Text(slot.detail + ". Eigene Töne sind höchstens 2 Sekunden lang.") }
    }
}
