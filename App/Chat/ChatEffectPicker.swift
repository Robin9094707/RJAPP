import SwiftUI

/// Everything the held send button can add. All of it goes together, and nothing of it has to be chosen.
struct ChatSendWish: Equatable { var effect: ChatEffect?; var custom: CustomEffect?; var color: String?; var silent = false; var time: ChatPlanTime? }

/// "Mit Effekt senden": every effect can be tried before it goes out.
struct ChatEffectPicker: View {
    let text: String
    let theme: ChatTheme
    let attachment: ChatDraft?
    let send: (ChatSendWish) -> Void
    let surprise: (ChatSendWish) -> Void
    /// Only colour and effect are chosen, nothing is sent.
    let choosing: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var silent: Bool
    @State private var time: ChatPlanTime?
    @State private var planning = false
    @State private var choice: ChatEffect?
    @State private var color: String?
    @State private var own = Color(chatRGB: 0xFF5A8A)
    @State private var group: String
    @State private var custom: CustomEffect?
    /// Which of the kept ones is chosen, as it is called on the server.
    @State private var key: String?
    @State private var editing: EffectDraft?
    @State private var deleting: OwnEffect?
    @State private var problem: String?
    @State private var arrival = 1
    @State private var playing: UUID?
    private let paints = ChatStore.shared.colors
    private var center: EffectCenter { .shared }
    private func picks(_ effects: [ChatEffect]) -> [EffectPick] { effects.filter { (ChatStore.shared.topics || !ChatEffect.fresh.contains($0)) && (center.enabled || !ChatEffect.since1314.contains($0)) }.map { EffectPick(effect: $0) } }
    private var tabs: [(id: String, title: String, symbol: String)] {
        (paints ? [("color", "Farbe", "paintpalette.fill")] : []) + (center.enabled ? [("loved", "Favoriten", "star.fill"), ("own", "Eigene", "wand.and.sparkles")] : []) + ChatEffect.groups.filter { !picks($0.effects).isEmpty }.map { ($0.id, $0.title, $0.symbol) }
    }
    private var shown: [EffectPick] {
        switch group { case "loved": center.shelf.loved; case "own": center.shelf.mine; default: picks(ChatEffect.groups.first { $0.id == group }?.effects ?? []) }
    }
    init(text: String, theme: ChatTheme, attachment: ChatDraft?, wantsEffect: Bool, start: ChatSendWish = ChatSendWish(), choosing: Bool = false, send: @escaping (ChatSendWish) -> Void, surprise: @escaping (ChatSendWish) -> Void = { _ in }) {
        self.text = text; self.theme = theme; self.attachment = attachment; self.send = send; self.surprise = surprise; self.choosing = choosing
        let effects = wantsEffect || !ChatStore.shared.colors, known = start.effect, first = EffectCenter.shared.enabled && !EffectCenter.shared.shelf.loved.isEmpty ? "loved" : "love"
        _group = State(initialValue: known.map { effect in effect == .custom ? "own" : ChatEffect.groups.first { $0.effects.contains(effect) }?.id ?? first } ?? (effects ? first : "color"))
        _choice = State(initialValue: known); _custom = State(initialValue: start.custom); _key = State(initialValue: known.flatMap { $0 == .custom ? nil : $0.rawValue })
        _color = State(initialValue: start.color); _silent = State(initialValue: start.silent); _time = State(initialValue: start.time)
    }
    private var wish: ChatSendWish { ChatSendWish(effect: choice, custom: choice == .custom ? custom : nil, color: color, silent: silent, time: time) }
    private var final: String {
        if choosing { return "Übernehmen" }
        if let time { return (time.rhythm == .none ? "Für " + ChatPlanTime.when(time.date ?? .now) : "Regelmäßig") + (silent ? " still planen" : " planen") }
        if silent { return choice == nil && color == nil ? "Still senden" : "Still " + words.prefix(1).lowercased() + words.dropFirst() }
        return words
    }
    /// The small row on top: quietly, later, or as a surprise.
    @ViewBuilder private var extras: some View {
        let features = ChatStore.shared.features
        if !choosing, features?.silentEnabled == true || features?.scheduledEnabled == true || features?.surprisesEnabled == true {
            GlassEffectContainer(spacing: 10) { HStack(spacing: 10) {
                if features?.silentEnabled == true { extra("Still", silent ? "bell.slash.fill" : "bell.slash", silent) { silent.toggle() } }
                if features?.scheduledEnabled == true { extra(time.map { $0.rhythm == .none ? ChatPlanTime.when($0.date ?? .now).localizedCapitalizedFirst : "Regelmäßig" } ?? "Planen", "calendar.badge.clock", time != nil) { planning = true } }
                if features?.surprisesEnabled == true { extra("Überraschung", "gift.fill", false) { surprise(wish) } }
            } }.padding(.horizontal)
        }
    }
    private func extra(_ title: String, _ symbol: String, _ on: Bool, act: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25), act) } label: {
            VStack(spacing: 5) { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(height: 24); Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).contentTransition(.opacity) }
                .foregroundStyle(on ? AnyShapeStyle(look.ink) : AnyShapeStyle(.primary)).frame(maxWidth: .infinity).padding(.horizontal, 6).frame(height: 62).contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
            .buttonStyle(.plain).glassEffect(on ? .regular.tint(look.tint).interactive() : .regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous)).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("send-" + symbol)
    }
    private var look: ChatTheme { theme.painted(color) ?? theme }
    private var words: String {
        let paint = ChatTheme.paints.first { $0.color == color }?.name
        switch (choice, color) {
        case (nil, nil): return "Normal senden"
        case (let effect?, nil): return "Mit \(effect == .custom ? custom?.name ?? effect.title : effect.title) senden"
        case (nil, _): return paint.map { "In \($0) senden" } ?? "In deiner Farbe senden"
        case (let effect?, _): return "\(paint ?? "Farbig") mit \(effect == .custom ? custom?.name ?? effect.title : effect.title) senden"
        }
    }
    var body: some View {
        ZStack {
            ChatBackdrop(theme: theme).ignoresSafeArea()
            if let playing, let choice, choice.fullScreen { ChatScreenEffect(effect: choice, custom: choice == .custom ? custom : nil, text: text, tint: look.tint, message: "picker") { self.playing = nil }.id(playing) }
            VStack(spacing: 18) {
                ZStack { Text(paints ? "Farbe und Effekt" : "Mit Effekt senden").font(.headline); HStack { Button("Schließen", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large); Spacer() } }.padding(.horizontal)
                extras
                Spacer()
                HStack { Spacer(minLength: 60); preview.modifier(ChatArrival(effect: choice, trigger: arrival, mine: true)).modifier(EffectDance(id: "picker", active: true)).id(choice) }.padding(.horizontal, 22)
                VStack(spacing: 14) {
                    chips
                    if group == "color" { colors } else { effects }
                    Button { send(wish) } label: { Label(final, systemImage: choosing ? "checkmark" : time != nil ? "calendar.badge.clock" : "arrow.up").font(.headline).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(look.ink).frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(look.tint).controlSize(.large).accessibilityIdentifier("chat-effect-send")
                }.padding(18).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous)).padding(.horizontal, 12)
            }.padding(.vertical, 8)
        }
        .onAppear { if choice != nil { play() } }
        .fullScreenCover(item: $editing) { draft in EffectEditor(draft: draft, theme: theme, text: text) { look, kept in editing = nil; choose(EffectPick(effect: .custom, own: OwnEffect(id: kept ?? "", look: look)), again: true); if kept == nil { key = nil } else { group = "own" } } }
        .alert("Effekt löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { effect in
            Button("Löschen", role: .destructive) { if key == effect.key { choice = nil; custom = nil; key = nil }; attempt { try await center.delete(effect) } }; Button("Abbrechen", role: .cancel) {}
        } message: { Text("„\($0.look.name)“ verschwindet aus deiner Auswahl. Schon gesendete Nachrichten behalten ihn.") }
        .alert("Das hat nicht geklappt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
        .sheet(isPresented: $planning) { PlanTimeSheet(time: time) { value in withAnimation(.smooth(duration: 0.25)) { time = value } } }
    }
    /// All groups in one row, however many there are.
    private var chips: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 7) { ForEach(tabs, id: \.id) { tab in
                    Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { group = tab.id; reader.scrollTo(tab.id, anchor: .center) } } label: {
                        Label(tab.title, systemImage: tab.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(group == tab.id ? AnyShapeStyle(look.ink) : AnyShapeStyle(.primary)).padding(.horizontal, 13).frame(height: 36).background(group == tab.id ? AnyShapeStyle(look.gradient) : AnyShapeStyle(.quaternary), in: Capsule())
                    }.buttonStyle(.lovePress).id(tab.id).accessibilityAddTraits(group == tab.id ? .isSelected : []).accessibilityIdentifier("effects-" + tab.id)
                } }
            }.scrollIndicators(.hidden).onAppear { reader.scrollTo(group, anchor: .center) }
        }.padding(.horizontal, -6)
    }
    private var effects: some View {
        VStack(spacing: 10) {
            let list = shown, rows = list.count > 6 && group != "own" ? 2 : 1
            if list.isEmpty, group == "loved" {
                Label("Wähle einen Effekt und tippe auf den Stern. Er erscheint dann auch auf deiner Apple Watch.", systemImage: "star").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 84)
            } else {
                ScrollView(.horizontal) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(84), spacing: 8), count: rows), spacing: 8) {
                        if group == "own" {
                            make("Neu", "plus") { editing = EffectDraft() }
                            make("Malen", "paintbrush.pointed.fill") { var look = CustomEffect(); look.name = "Gemalt"; look.signs = []; editing = EffectDraft(look: look, painting: true) }
                        }
                        ForEach(list) { tile($0) }
                    }
                }.scrollIndicators(.hidden).frame(height: rows == 2 ? 176 : 84).id(group)
            }
            if let choice { chosen(choice) }
        }
    }
    private func make(_ title: String, _ symbol: String, act: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); act() } label: { VStack(spacing: 6) { Image(systemName: symbol).font(.title2.weight(.semibold)).foregroundStyle(theme.tint).frame(width: 58, height: 58).background { Circle().strokeBorder(theme.tint.opacity(0.5), style: StrokeStyle(lineWidth: 1.6, dash: [5, 4])) }; Text(title).font(.caption2.weight(.medium)) }.frame(width: 76) }.buttonStyle(.lovePress).accessibilityIdentifier("effect-" + symbol)
    }
    private func tile(_ pick: EffectPick) -> some View {
        let on = key == pick.id
        return Button { choose(pick) } label: {
            VStack(spacing: 6) {
                EffectIcon(effect: pick.effect, look: pick.own?.look).frame(width: 58, height: 58).background { Circle().fill(on ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(.quaternary)) }.overlay { if on { Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1.5) } }
                    .overlay(alignment: .topTrailing) { if center.loves(pick.id), group != "loved" { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(.yellow).padding(3).background(.regularMaterial, in: Circle()) } }
                Text(pick.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(width: 76)
        }.buttonStyle(.lovePress).accessibilityLabel(pick.title).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("effect-" + pick.id)
            .contextMenu { if center.enabled { menu(pick) } }
    }
    @ViewBuilder private func menu(_ pick: EffectPick) -> some View {
        let loved = center.loves(pick.id)
        Button(loved ? "Aus Favoriten entfernen" : "Zu Favoriten", systemImage: loved ? "star.slash" : "star") { star(pick.id) }
        if let own = pick.own {
            Button("Bearbeiten", systemImage: "pencil") { editing = EffectDraft(id: own.id, look: own.look) }
            Button("Duplizieren", systemImage: "plus.square.on.square") { var look = own.look; look.name = String((look.name + " 2").prefix(30)); attempt { try await center.save(OwnEffect(id: UUID().uuidString, look: look)) } }
            Button("Löschen", systemImage: "trash", role: .destructive) { deleting = own }
        }
    }
    /// What is chosen, with everything that can be done with it.
    private func chosen(_ effect: ChatEffect) -> some View {
        HStack(spacing: 4) {
            Text(effect == .custom ? custom?.name ?? effect.title : effect.title).font(.subheadline.weight(.semibold)).lineLimit(1); Spacer()
            if effect == .custom, let custom {
                let own = center.shelf.own.first { $0.key == key }
                tool(own == nil ? "Anpassen" : "Bearbeiten", "pencil") { editing = EffectDraft(id: own?.id, look: custom) }
                if let own { tool("Löschen", "trash") { deleting = own } }
            }
            tool("Noch einmal abspielen", "arrow.counterclockwise") { play() }
            if center.enabled, let key { let loved = center.loves(key); tool(loved ? "Aus Favoriten entfernen" : "Zu Favoriten", loved ? "star.fill" : "star", loved ? .yellow : nil) { star(key) } }
        }.padding(.leading, 6).frame(height: 36)
    }
    private func tool(_ title: String, _ symbol: String, _ color: Color? = nil, act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).contentTransition(.symbolEffect(.replace)).foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary)).frame(width: 42, height: 36).contentShape(Rectangle()) }.buttonStyle(.lovePress).accessibilityLabel(title).accessibilityIdentifier("effect-tool-" + symbol)
    }
    private func star(_ key: String) { Haptics.selection(); let on = !center.loves(key); attempt { try await center.love(key, on) } }
    private func attempt(_ work: @escaping () async throws -> Void) { Task { do { try await work() } catch { Haptics.warning(); problem = error.localizedDescription } } }
    private func choose(_ pick: EffectPick, again: Bool = false) {
        let same = key == pick.id && !again
        withAnimation(.smooth(duration: 0.2)) { if same { choice = nil; custom = nil; key = nil } else { choice = pick.effect; custom = pick.own?.look; key = pick.id } }
        play()
    }
    private var colors: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                paint("Normal", nil)
                VStack(spacing: 7) {
                    ColorPicker("Eigene Farbe", selection: $own, supportsOpacity: false).labelsHidden().scaleEffect(1.45).frame(width: 50, height: 50)
                    Text("Eigene").font(.caption2.weight(.medium))
                }.frame(width: 66).onChange(of: own) { _, value in withAnimation(.smooth(duration: 0.25)) { color = value.chatHex } }
                ForEach(ChatTheme.paints, id: \.color) { paint($0.name, $0.color) }
            }.padding(.vertical, 4)
        }.scrollIndicators(.hidden)
    }
    private func paint(_ name: String, _ value: String?) -> some View {
        Button { Haptics.selection(); withAnimation(.smooth(duration: 0.25)) { color = value } } label: {
            VStack(spacing: 7) {
                Circle().fill((theme.painted(value) ?? theme).gradient).frame(width: 42, height: 42).overlay { Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 0.7) }
                    .padding(4).overlay { if color == value { Circle().strokeBorder(.primary, lineWidth: 2.5) } }
                Text(name).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(width: 66)
        }.buttonStyle(.lovePress).accessibilityLabel("Farbe " + name).accessibilityAddTraits(color == value ? .isSelected : [])
    }
    @ViewBuilder private var preview: some View {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .trailing, spacing: 4) {
            if let image = attachment?.thumb.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 190, maxHeight: 200).clipShape(BubbleShape(mine: true, tail: words.isEmpty)).modifier(ChatInk(active: choice == .ink, dust: .white)) }
            if attachment?.kind == .audio { Label("Sprachnachricht", systemImage: "waveform").font(.subheadline.weight(.semibold)).foregroundStyle(look.ink).padding(.horizontal, 14).padding(.vertical, 11).background { BubbleShape(mine: true, tail: words.isEmpty).fill(look.gradient) } }
            if !words.isEmpty || attachment == nil { Text(words.isEmpty ? "💗" : words).lineLimit(6).foregroundStyle(look.ink).padding(.horizontal, 13).padding(.vertical, 8).modifier(ChatInk(active: choice == .ink, dust: look.ink)).background { BubbleShape(mine: true).fill(look.gradient) } }
        }
    }
    private func play() { Haptics.selection(); arrival += 1; playing = choice?.fullScreen == true ? UUID() : nil }
}
