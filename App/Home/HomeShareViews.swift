import SwiftUI

/// Which home is mine and where it lies. Used by the first question and by the settings.
private struct HomeChoice: View {
    @State private var center = HomeShareCenter.shared
    @Environment(AppState.self) private var app
    @Binding var house: String
    @Binding var place: String
    var leaving: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Welches Zuhause ist deins?").font(.headline)
                ForEach(center.houses) { item in
                    choice(item.name, "\(item.devices.filter(\.useful).count) Geräte", "house.fill", house == item.id) { house = item.id }.accessibilityIdentifier("home-mine-" + item.name)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Wo liegt es?").font(.headline)
                Text("Dieser gespeicherte Ort sagt, ob du zu Hause bist.").font(.subheadline).foregroundStyle(.secondary)
                ForEach(center.state.places.filter { $0.home || $0.id == place || $0.id == center.state.suggested }) { item in choice(item.name, nil, "mappin.circle.fill", place == item.id) { place = item.id } }
                let others = center.state.places.filter { !$0.home && $0.id != place && $0.id != center.state.suggested }
                if !others.isEmpty { Menu("Anderer Ort") { ForEach(others) { item in Button(item.name) { place = item.id } } }.font(.subheadline.weight(.semibold)) }
                if center.state.places.isEmpty { Button { leaving(); app.open(.places) } label: { Label("Zuhause als Ort speichern", systemImage: "plus") }.buttonStyle(.glass) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func choice(_ title: String, _ detail: String?, _ symbol: String, _ on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); pick() } label: {
            HStack(spacing: 13) {
                LoveIcon(symbol: symbol, tint: on ? LovePalette.pink : .secondary, size: 30)
                VStack(alignment: .leading, spacing: 1) { Text(title).font(.body.weight(.medium)).foregroundStyle(.primary); if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) } }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? AnyShapeStyle(LovePalette.pink) : AnyShapeStyle(.tertiary))
            }.padding(.horizontal, 14).padding(.vertical, 11).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Asked once: first what it is for, then iOS, then whose home is whose.
struct HomeIntroSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var center = HomeShareCenter.shared
    @State private var home = HomeKitDashboard.shared
    @State private var choosing = false
    @State private var house = ""
    @State private var place = ""
    @State private var waited = false
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: "house.fill").font(.system(size: 40, weight: .semibold)).foregroundStyle(.white).frame(width: 92, height: 92).background(Color.orange.gradient, in: Circle()).accessibilityHidden(true)
                if choosing { chooser } else { explanation }
            }.padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20).frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).background(LoveBackground())
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button { next() } label: { Group { if center.busy { ProgressView() } else { Text(choosing ? "Fertig" : "Weiter") } }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).disabled(center.busy || choosing && house.isEmpty).accessibilityIdentifier("home-intro-go")
                Button(choosing ? "Später zuordnen" : "Nicht jetzt") { center.answered(); dismiss() }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.vertical, 8).accessibilityIdentifier("home-intro-no")
                Text("Später findest du alles unter Zuhause & Seitenleiste.").font(.caption2).foregroundStyle(.secondary)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 8).background(.bar)
        }
        .interactiveDismissDisabled()
        .onChange(of: center.houses.count, initial: true) { _, _ in suggest() }
        .task(id: choosing) { if choosing { try? await Task.sleep(for: .seconds(6)); waited = true } }
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("--home-choose") { choosing = true } }
        #endif
    }
    private var explanation: some View {
        Group {
            VStack(spacing: 8) { Text("Euer Zuhause, ganz nah").font(.loveDisplay(28, weight: .bold)).multilineTextAlignment(.center); Text("RJ Love braucht dafür einmal Zugriff auf Apple Home.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            VStack(alignment: .leading, spacing: 18) {
                line("sidebar.right", .orange, "Ein kleiner Strich am Rand", "Ist \(center.name) zu Hause, öffnet er Kamera und Geräte.")
                line("hand.raised.fill", LovePalette.pink, "Jeder bestimmt selbst", "Du legst fest, was \(center.name) bei dir sieht und steuert. Schlösser, Tore und Alarmanlagen sind erst aus.")
                line("lock.fill", LovePalette.blue, "Bleibt bei Apple Home", "Bild und Ton gehen nie über euren Server.")
            }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
        }
    }
    @ViewBuilder private var chooser: some View {
        VStack(spacing: 8) { Text("Kurz zuordnen").font(.loveDisplay(28, weight: .bold)); Text("Nur einmal. Du kannst es später ändern.").font(.body).foregroundStyle(.secondary) }
        if !center.houses.isEmpty { HomeChoice(house: $house, place: $place) { center.answered(); dismiss() } }
        else if let message = home.message {
            VStack(spacing: 12) { Text(message).multilineTextAlignment(.center); if home.denied { Button("iOS-Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }.buttonStyle(.glass) } }.font(.subheadline).loveCard()
        }
        else if waited { Text("In Apple Home ist noch kein Zuhause zu sehen. Du kannst es später zuordnen.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        else { ProgressView("Apple Home wird geladen …") }
        if let problem = center.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
    }
    private func suggest() {
        if house.isEmpty || center.house(house) == nil { house = center.suggestedMine }
        if place.isEmpty { place = center.state.mine.placeID ?? center.state.suggested ?? "" }
    }
    private func next() {
        if !choosing { withAnimation(.smooth(duration: 0.35)) { choosing = true }; if !HomeShareCenter.preview { home.activate() }; return }
        Task { if await center.setUp(house, place: place.isEmpty ? nil : place) { Haptics.success(); dismiss() } }
    }
    private func line(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 13) { LoveIcon(symbol: symbol, tint: tint, size: 32); VStack(alignment: .leading, spacing: 2) { Text(title).font(.subheadline.weight(.semibold)); Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
    }
}

/// „Zuhause & Seitenleiste“: the bar, whose home is whose, and what the other one may do.
struct HomeSettingsPage: View {
    @State private var center = HomeShareCenter.shared
    @State private var home = HomeKitDashboard.shared
    @Environment(AppState.self) private var app
    @State private var choosing = false
    @State private var ending = false
    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { center.stripOn }, set: { center.showStrip($0) })) { SettingsLine(title: "Seitenleiste anzeigen", symbol: "sidebar.right", tint: .orange, arrow: false) }.tint(.green).accessibilityIdentifier("home-strip-toggle")
                if center.stripOn {
                    Picker("Seite", selection: Binding(get: { center.left }, set: { center.put(left: $0) })) { Text("Links").tag(true); Text("Rechts").tag(false) }.pickerStyle(.segmented)
                    HStack(spacing: 14) {
                        Slider(value: Binding(get: { center.height }, set: { center.put(height: $0, done: false) }), in: 0...1) { Text("Höhe") } minimumValueLabel: { Text("Oben") } maximumValueLabel: { Text("Unten") } onEditingChanged: { editing in if !editing { center.put(height: center.height, done: true) } }.font(.footnote).foregroundStyle(.secondary).tint(.orange)
                        HomeEdgePicture(left: center.left, height: center.height)
                    }
                }
            } header: { Text("Seitenleiste") } footer: { Text("Der kleine Strich erscheint nur im Chat und nur, wenn \(center.name) zu Hause ist. Gilt nur für dich. Kamera und Geräte findest du immer unter Unser Zuhause.") }
            if !center.enabled {
                Section { Label("Freigaben füreinander gehen, sobald euer Server auf 13.19.0 aktualisiert ist.", systemImage: "server.rack").font(.footnote).foregroundStyle(.secondary) }
            } else if !center.connected {
                Section { Button { app.showingHomeIntro = true } label: { SettingsLine(title: "Mit Apple Home verbinden", symbol: "house.fill", tint: .orange) } }
            } else { assignment; if center.state.mine.ready { permissions } }
            Section { Button { app.open(.homeKit) } label: { SettingsLine(title: "Unser Zuhause öffnen", symbol: "house.fill", tint: .orange) } }
            if let problem = center.problem ?? home.message { Section { Text(problem).font(.footnote).foregroundStyle(.secondary) } }
        }
        .scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Zuhause & Seitenleiste").navigationBarTitleDisplayMode(.inline)
        .task { if home.enabled { home.activate() }; await center.refresh() }
        .sheet(isPresented: $choosing) { HomeChoiceSheet() }
        .confirmationDialog("Freigabe beenden?", isPresented: $ending, titleVisibility: .visible) { Button("Freigabe beenden", role: .destructive) { Task { await center.leave() } }; Button("Abbrechen", role: .cancel) {} } message: { Text("\(center.name) bekommt dann keine Seitenleiste mehr und deine Auswahl je Gerät wird gelöscht.") }
    }
    @ViewBuilder private var assignment: some View {
        Section {
            Button { choosing = true } label: { LabeledContent("Mein Zuhause") { Text(center.mine?.name ?? "Auswählen") }.contentShape(Rectangle()) }.foregroundStyle(.primary).accessibilityIdentifier("home-choose")
            if center.state.mine.ready { LabeledContent("Gespeicherter Ort", value: center.state.mine.place ?? "Fehlt noch") }
            if center.houses.count > 1 {
                Picker("Zuhause von \(center.name)", selection: Binding(get: { center.chosenTheirs }, set: { center.chooseTheirs($0) })) {
                    Text(center.chosenTheirs.isEmpty && center.theirs != nil ? "Automatisch: \(center.theirs?.name ?? "")" : "Automatisch").tag("")
                    ForEach(center.houses.filter { $0.id != center.mineID }) { Text($0.name).tag($0.id) }
                }
            }
        } header: { Text("Zuordnung") } footer: {
            if center.state.mine.ready, center.state.mine.place == nil { Text("Ohne gespeicherten Ort weiß \(center.name) nicht, wann du zu Hause bist.") }
            else if center.state.theirs?.ready != true { Text("\(center.name) hat das eigene Zuhause noch nicht zugeordnet. Bis dahin gibt es keinen Strich.") }
        }
    }
    @ViewBuilder private var permissions: some View {
        let known = Dictionary((center.mine?.devices ?? []).filter(\.useful).map { ($0.print.key, $0) }, uniquingKeysWith: { a, _ in a })
        let list = center.state.mine.devices.compactMap { entry in known[entry.key].map { (entry: entry, device: $0) } }
        Section {
            if list.isEmpty { Text("Deine Geräte erscheinen gleich.").foregroundStyle(.secondary) }
            ForEach(list, id: \.entry.key) { item in HomeShareRow(entry: item.entry, device: item.device) }
        } header: { Text("Was \(center.name) bei dir darf") } footer: {
            Text("Steuern geht nur, solange du zu Hause bist. Schlösser, Tore und Alarmanlagen musst du bewusst freigeben. Ein normaler Schalter, der ein Tor bedient, sieht für Apple wie jeder andere aus: Stell ihn selbst auf „Unsichtbar“.\n\nDas gilt in RJ Love. Was \(center.name) in Apples Home-App darf, bestimmst du dort unter Zuhause-Einstellungen.")
        }
        Section { Button("Freigabe beenden", role: .destructive) { ending = true } }
    }
}
private struct HomeShareRow: View {
    let entry: HomeShareState.Device, device: HomeDevice
    @State private var center = HomeShareCenter.shared
    @State private var asking: HomeMode?
    var body: some View {
        HStack(spacing: 12) {
            LoveIcon(symbol: device.symbol, tint: entry.mode == .hidden ? .secondary : .orange, size: 30)
            VStack(alignment: .leading, spacing: 1) { Text(device.name).lineLimit(1); if !device.room.isEmpty { Text(device.room).font(.caption).foregroundStyle(.secondary) } }
            Spacer(minLength: 4)
            Menu {
                ForEach([HomeMode.control, .view, .hidden], id: \.self) { mode in Button { if entry.secure, mode > entry.mode { asking = mode } else { change(mode) } } label: { Label(mode.title(device.camera), systemImage: entry.mode == mode ? "checkmark" : mode.symbol) } }
            } label: { HStack(spacing: 4) { Text(entry.mode.title(device.camera)); Image(systemName: "chevron.up.chevron.down").font(.caption2) }.font(.subheadline).foregroundStyle(entry.mode == .hidden ? AnyShapeStyle(.secondary) : AnyShapeStyle(LovePalette.pink)) }
                .accessibilityLabel("\(device.name): \(entry.mode.title(device.camera))").accessibilityIdentifier("home-mode-" + device.name)
        }
        .confirmationDialog("\(device.name) für \(center.name) freigeben?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { mode in Button(mode == .control ? "Steuern erlauben" : "Ansehen erlauben") { change(mode) }; Button("Abbrechen", role: .cancel) {} } message: { mode in Text(mode == .control ? "\(center.name) kann es dann bedienen, solange du zu Hause bist." : "\(center.name) sieht dann den Zustand, auch wenn du unterwegs bist.") }
    }
    private func change(_ mode: HomeMode) { Haptics.selection(); Task { await center.set(entry, mode) } }
}
extension HomeMode {
    func title(_ camera: Bool) -> String { switch self { case .hidden: "Unsichtbar"; case .view: "Nur ansehen"; case .control: camera ? "Ansehen & sprechen" : "Steuern" } }
    var symbol: String { switch self { case .hidden: "eye.slash"; case .view: "eye"; case .control: "hand.tap" } }
}
private struct HomeChoiceSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var center = HomeShareCenter.shared
    @State private var house = ""
    @State private var place = ""
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 16) { HomeChoice(house: $house, place: $place) { dismiss() }; if center.state.mine.ready, !center.mineID.isEmpty, house != center.mineID { Text("Die Freigaben beginnen dann für dieses Zuhause von vorn.").font(.footnote).foregroundStyle(.secondary) }; if let problem = center.problem { Text(problem).font(.footnote).foregroundStyle(.secondary) } }.padding(20) }
                .background(LoveBackground()).navigationTitle("Mein Zuhause").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Sichern") { Task { if await center.setUp(house, place: place.isEmpty ? nil : place) { dismiss() } } }.disabled(house.isEmpty || center.busy) }
                }
        }.onAppear { house = center.suggestedMine; place = center.state.mine.placeID ?? center.state.suggested ?? "" }
    }
}
private struct HomeEdgePicture: View {
    let left: Bool, height: Double
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.secondary.opacity(0.5), lineWidth: 1.5).frame(width: 38, height: 66)
            .overlay(alignment: left ? .topLeading : .topTrailing) { Capsule().fill(Color.orange).frame(width: 3.5, height: 15).padding(.horizontal, 4).offset(y: 8 + 35 * height) }.accessibilityHidden(true)
    }
}
