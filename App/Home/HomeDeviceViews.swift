import SwiftUI

struct HomePresenceDot: View {
    @State private var center = HomeShareCenter.shared
    var body: some View {
        HStack(spacing: 5) { Circle().fill(center.theirsPresent ? Color.green : Color.secondary.opacity(0.6)).frame(width: 7, height: 7); Text(center.theirsPresent ? "Zu Hause" : "Nicht zu Hause") }
            .font(.caption).foregroundStyle(.secondary).accessibilityElement(children: .combine)
    }
}
struct HomePresenceLine: View {
    @State private var center = HomeShareCenter.shared
    var body: some View {
        HStack(spacing: 12) {
            PartnerAvatar(name: center.name, size: 40)
            VStack(alignment: .leading, spacing: 2) { Text("Bei \(center.name)").font(.headline); Text(center.theirsPresent ? "Zu Hause, du kannst freigegebene Geräte steuern." : "Gerade nicht zu Hause. Du kannst nur schauen.").font(.subheadline).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.loveCard()
    }
}

/// Tiles as in Apple Home: a tap switches, everything else is in the sheet.
struct HomeDeviceGrid: View {
    let devices: [HomeDevice]
    @State private var open: HomeDevice?
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(devices) { device in HomeDeviceTile(device: device) { open = device }.id(ObjectIdentifier(device)) }
        }
        .sheet(item: $open) { HomeDeviceSheet(device: $0) }
    }
}
private struct HomeDeviceTile: View {
    let device: HomeDevice
    let open: () -> Void
    @State private var center = HomeShareCenter.shared
    private var flips: Bool { device.toggle?.writable == true && center.may(device) && device.reachable }
    private var more: Bool { device.controls.contains { $0.style != .toggle } }
    var body: some View {
        Button { if flips { device.flip() } else { open() } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: device.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(device.on ? .white : .secondary).frame(width: 34, height: 34).background(device.on ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Circle())
                    Spacer(minLength: 0)
                    if !device.busy.isEmpty { ProgressView().controlSize(.small) }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name).font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(.primary)
                    Text(device.problem ?? device.status).font(.caption).foregroundStyle(.secondary).lineLimit(device.problem == nil ? 1 : 3).contentTransition(.numericText())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(device.on ? AnyShapeStyle(Color.orange.opacity(0.14)) : AnyShapeStyle(Color.primary.opacity(0.05)), in: RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(device.reachable ? 1 : 0.55).animation(.smooth(duration: 0.25), value: device.on)
        .accessibilityLabel(device.name).accessibilityValue(device.status).accessibilityHint(flips ? "Schaltet um" : "Zeigt Einzelheiten").accessibilityIdentifier("home-device-" + device.name)
        .overlay(alignment: .topTrailing) { if flips, more { Button(action: open) { Image(systemName: "slider.horizontal.3").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).padding(3).accessibilityLabel("\(device.name) einstellen") } }
        .contextMenu {
            Button("Einstellen", systemImage: "slider.horizontal.3", action: open)
            if device.houseID == center.theirsID { Button("Bei mir ausblenden", systemImage: "eye.slash") { Task { await center.tuck(device, true) } } }
        }
        .task { device.follow() }.onDisappear { device.unfollow() }
    }
}

struct HomeDeviceSheet: View {
    let device: HomeDevice
    @State private var center = HomeShareCenter.shared
    @Environment(\.dismiss) private var dismiss
    @State private var asking: Ask?
    private struct Ask: Identifiable { let id = UUID(); let control: HomeControl, value: Double, title: String }
    private var may: Bool { center.may(device) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: device.symbol).font(.system(size: 34, weight: .semibold)).foregroundStyle(device.on ? .white : .primary).frame(width: 84, height: 84).background(device.on ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)), in: Circle())
                    VStack(spacing: 3) { Text(device.status).font(.title3.weight(.semibold)).contentTransition(.numericText()); if !device.room.isEmpty { Text(device.room).font(.subheadline).foregroundStyle(.secondary) } }
                    if !device.controls.isEmpty { VStack(spacing: 16) { ForEach(device.controls) { row($0) } }.disabled(!device.reachable).loveCard() }
                    if let problem = device.problem { Text(problem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    else if !device.reachable { Text("Das Gerät ist gerade nicht erreichbar. Vielleicht ist es aus oder ohne WLAN.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    else if !may { Text(center.refusal(device)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }.padding(20)
            }
            .background(LoveBackground()).navigationTitle(device.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { Button("Aktualisieren", systemImage: "arrow.clockwise") { device.refresh() } }
            }
            .confirmationDialog(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { ask in Button("Ja") { device.set(ask.control, ask.value) }; Button("Abbrechen", role: .cancel) {} }
        }
        .presentationDetents([.medium, .large]).task { device.follow() }.onDisappear { device.unfollow() }
    }
    @ViewBuilder private func row(_ control: HomeControl) -> some View {
        let open = may && control.writable
        switch control.style {
        case .toggle: Toggle(control.label, isOn: Binding(get: { control.on }, set: { device.set(control, $0 ? 1 : 0) })).tint(.green).disabled(!open)
        case .percent, .degrees: HomeLevel(device: device, control: control).disabled(!open)
        case .lock: pair(control, ["Verriegeln": 1, "Entriegeln": 0], order: ["Verriegeln", "Entriegeln"], open: open)
        case .door: pair(control, ["Öffnen": 0, "Schließen": 1], order: ["Schließen", "Öffnen"], open: open)
        case .alarm: LabeledContent(control.label) { Menu(control.value.flatMap { HomeDevice.alarms[Int($0)] } ?? "–") { ForEach([0, 1, 2, 3], id: \.self) { mode in Button(HomeDevice.alarms[mode] ?? "") { asking = Ask(control: control, value: Double(mode), title: "Alarmanlage auf „\(HomeDevice.alarms[mode] ?? "")“ stellen?") } } } }.disabled(!open)
        case .reading: LabeledContent(control.label, value: control.words ?? "–")
        }
    }
    private func pair(_ control: HomeControl, _ values: [String: Double], order: [String], open: Bool) -> some View {
        HStack(spacing: 10) { ForEach(order, id: \.self) { word in Button { asking = Ask(control: control, value: values[word] ?? 0, title: "\(device.name) wirklich \(word.lowercased())?") } label: { Text(word).frame(maxWidth: .infinity).frame(height: 30) }.buttonStyle(.glass).disabled(!open || control.value == values[word]) } }
    }
}
/// Sends once the finger lets go, not for every step in between.
private struct HomeLevel: View {
    let device: HomeDevice, control: HomeControl
    @State private var moving: Double?
    private var value: Double { min(control.range.upperBound, max(control.range.lowerBound, moving ?? control.value ?? control.range.lowerBound)) }
    private var words: String { if control.value == nil, moving == nil { return "–" }; return control.style == .degrees ? value.formatted(.number.precision(.fractionLength(0...1))) + " °C" : "\(Int(value.rounded())) %" }
    var body: some View {
        VStack(spacing: 6) {
            LabeledContent(control.label) { Text(words).monospacedDigit() }
            Slider(value: Binding(get: { value }, set: { moving = $0 }), in: control.range, step: control.step) { editing in if !editing, let wanted = moving { device.set(control, wanted); moving = nil } }.tint(.orange).accessibilityLabel(control.label)
        }
    }
}
