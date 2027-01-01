import SwiftUI

/// What the workshop opens with: something new, or one that is already kept.
struct EffectDraft: Identifiable { var id: String?; var look = CustomEffect(); var painting = false }

/// The workshop for one's own effects. Everything that is changed plays on right away, with the message it will belong to.
struct EffectEditor: View {
    let draft: EffectDraft
    let theme: ChatTheme
    let text: String
    /// The look, and its name on the server if it was kept there.
    let done: (CustomEffect, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var look: CustomEffect
    @State private var tab: Tab
    @State private var round = UUID()
    @State private var line: [Int] = []
    @State private var pen = Color(chatRGB: 0xFF5A8A)
    @State private var width = 30.0
    @State private var word = ""
    @State private var saving = false
    @State private var leaving = false
    @State private var problem: String?
    @FocusState private var writing: Bool
    private enum Tab: String, CaseIterable, Identifiable {
        case signs, paint, colors, motion, message
        var id: String { rawValue }
        var title: String { switch self { case .signs: "Zeichen"; case .paint: "Malen"; case .colors: "Farben"; case .motion: "Bewegung"; case .message: "Nachricht" } }
        var symbol: String { switch self { case .signs: "face.smiling"; case .paint: "paintbrush.pointed.fill"; case .colors: "paintpalette.fill"; case .motion: "wind"; case .message: "bubble.fill" } }
    }
    private static let signs = ["💗", "😘", "🥰", "🤗", "🐷", "🥓", "🧸", "🐻", "🐱", "🐰", "🐥", "🦋", "🌹", "🌸", "🍀", "⭐️", "🌙", "☁️", "🔥", "✨", "🎉", "🍩", "🍫", "🍓", "☕️", "💋", "👑", "💍", "😂", "🤪", "👻", "🚀"]
    private static let most = (signs: 6, lines: 40, points: 1100)
    init(draft: EffectDraft, theme: ChatTheme, text: String, done: @escaping (CustomEffect, String?) -> Void) {
        self.draft = draft; self.theme = theme; self.text = text; self.done = done
        _look = State(initialValue: draft.look); _tab = State(initialValue: draft.painting ? .paint : .signs); if let first = draft.look.paints.first { _pen = State(initialValue: first) }
    }
    private var ready: Bool { !look.signs.isEmpty || look.lines?.isEmpty == false }

    var body: some View {
        ZStack {
            ChatBackdrop(theme: theme).ignoresSafeArea()
            if tab == .paint { board } else if ready { ChatScreenEffect(effect: .custom, custom: look, quiet: true, message: "editor") { round = UUID() }.id(round) }
            VStack(spacing: 12) {
                header
                if tab != .paint {
                    Spacer(minLength: 0)
                    HStack { Spacer(minLength: 60); Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Deine Nachricht 💗" : text).lineLimit(4).foregroundStyle(theme.ink).padding(.horizontal, 13).padding(.vertical, 8).background { BubbleShape(mine: true).fill(theme.gradient) }.modifier(EffectDance(id: "editor", active: true)) }.padding(.horizontal, 22)
                } else { Spacer(minLength: 0).allowsHitTesting(false) }
                panel
            }.padding(.vertical, 8)
        }
        .onChange(of: look.light) { round = UUID() }.onChange(of: look.seconds) { round = UUID() }.onChange(of: look.motion) { round = UUID() }
        .interactiveDismissDisabled()
        .alert("Änderungen verwerfen?", isPresented: $leaving) { Button("Verwerfen", role: .destructive) { dismiss() }; Button("Weiter bearbeiten", role: .cancel) {} }
        .alert("Das hat nicht geklappt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
    }
    private var header: some View {
        HStack(spacing: 10) {
            Button("Schließen", systemImage: "xmark") { if look == draft.look { dismiss() } else { leaving = true } }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            TextField("Name", text: $look.name).focused($writing).font(.headline).multilineTextAlignment(.center).submitLabel(.done).padding(.horizontal, 14).frame(height: 44).glassEffect(.regular.interactive(), in: Capsule())
                .onChange(of: look.name) { _, value in if value.count > 30 { look.name = String(value.prefix(30)) } }.accessibilityIdentifier("effect-name")
            if tab == .paint {
                Button("Strich zurück", systemImage: "arrow.uturn.backward") { Haptics.selection(); look.lines?.removeLast(); if look.lines?.isEmpty == true { look.lines = nil } }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large).disabled(look.lines == nil).accessibilityIdentifier("effect-undo")
            } else {
                Button("Noch einmal abspielen", systemImage: "play.fill") { round = UUID() }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            }
        }.padding(.horizontal)
    }
    private var panel: some View {
        VStack(spacing: 14) {
            HStack(spacing: 0) { ForEach(Tab.allCases) { item in
                Button { Haptics.selection(); writing = false; withAnimation(.smooth(duration: 0.25)) { tab = item }; round = UUID() } label: {
                    VStack(spacing: 3) { Image(systemName: item.symbol).font(.system(size: 17, weight: .semibold)).frame(height: 22); Text(item.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8) }.foregroundStyle(tab == item ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.primary)).frame(maxWidth: .infinity).frame(height: 48).background { if tab == item { RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.gradient) } }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(tab == item ? .isSelected : []).accessibilityIdentifier("editor-" + item.id)
            } }
            switch tab { case .signs: signs; case .paint: brushes; case .colors: colors; case .motion: motion; case .message: message }
            HStack(spacing: 10) {
                if draft.id == nil { Button("Nur diesmal") { finish(nil) }.buttonStyle(.glass).accessibilityIdentifier("effect-once") }
                Button { Task { await save() } } label: { Group { if saving { ProgressView() } else { Text("Speichern").foregroundStyle(theme.ink) } }.frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(theme.tint).accessibilityIdentifier("effect-save")
            }.font(.headline).controlSize(.large).disabled(!ready || saving)
        }.padding(16).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous)).padding(.horizontal, 12)
    }

    // MARK: Signs

    private var signs: some View {
        VStack(spacing: 11) {
            HStack(spacing: 7) {
                if look.signs.isEmpty { Text("Was soll fliegen? Bis zu sechs Zeichen.").font(.footnote).foregroundStyle(.secondary) }
                ForEach(Array(look.signs.enumerated()), id: \.offset) { index, sign in
                    Button { Haptics.selection(); withAnimation(.smooth(duration: 0.2)) { _ = look.signs.remove(at: index) } } label: { mark(sign, 42).overlay(alignment: .topTrailing) { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).symbolRenderingMode(.palette).foregroundStyle(.white, .gray).offset(x: 3, y: -3) } }.buttonStyle(.lovePress).accessibilityLabel("\(sign) entfernen")
                }
                Spacer(minLength: 0)
            }.frame(height: 46)
            ScrollView(.horizontal) { LazyHGrid(rows: [GridItem(.fixed(44)), GridItem(.fixed(44))], spacing: 6) {
                ForEach(CustomEffect.shapes.map(\.id) + Self.signs, id: \.self) { sign in Button { add(sign) } label: { mark(sign, 44) }.buttonStyle(.lovePress).accessibilityLabel(name(sign)).accessibilityIdentifier("sign-" + sign) }
            } }.scrollIndicators(.hidden).frame(height: 96)
            HStack { TextField("Anderes Emoji oder Wort", text: $word).focused($writing).submitLabel(.done).onSubmit(own).autocorrectionDisabled(); if !word.isEmpty { Button("Hinzufügen", systemImage: "plus.circle.fill", action: own).labelStyle(.iconOnly).font(.title2).tint(theme.tint) } }.padding(.horizontal, 14).frame(height: 44).background(.quaternary, in: Capsule())
        }
    }
    private func name(_ sign: String) -> String { ["#heart": "Herz", "#star": "Stern", "#flower": "Blume", "#dot": "Punkt", "#spark": "Funkeln"][sign] ?? sign }
    private func mark(_ sign: String, _ size: Double) -> some View { var one = look; one.signs = [sign]; one.lines = nil; return EffectIcon(effect: .custom, look: one, size: size * 1.25).frame(width: size, height: size).background(.quaternary, in: Circle()) }
    private func add(_ sign: String) { guard look.signs.count < Self.most.signs else { Haptics.warning(); return }; Haptics.selection(); withAnimation(.smooth(duration: 0.2)) { look.signs.append(sign) } }
    private func own() {
        var clean = word.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        while clean.unicodeScalars.count > 16 { clean.removeLast() }   // the server counts the same way
        if !clean.isEmpty { add(clean); word = "" }
    }

    // MARK: Painting

    /// Exactly where the picture will appear later, on both phones.
    private var board: some View {
        GeometryReader { space in
            let box = EffectPainter.sheet(space.size)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.background.opacity(0.35)).overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(theme.tint.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])) }.frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                if look.lines == nil, line.isEmpty { Text("Male hier mit dem Finger.\nEs erscheint genauso im Chat.").font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary).position(x: box.midX, y: box.midY) }
                Canvas { c, _ in EffectPainter.paint(c, (look.lines ?? []) + (line.count >= 4 ? [stroke] : []), in: box) }
                Color.clear.contentShape(Rectangle()).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("board")).onChanged { value in
                        let x = Int(((value.location.x - box.minX) / box.width * 1000).rounded()), y = Int(((value.location.y - box.minY) / box.height * 1000).rounded()), at = (min(1000, max(0, x)), min(1000, max(0, y)))
                        if line.count >= 2, abs(line[line.count - 2] - at.0) + abs(line[line.count - 1] - at.1) < 9 { return }
                        line += [at.0, at.1]
                    }.onEnded { _ in finishLine() }).accessibilityLabel("Malfläche").accessibilityIdentifier("effect-board")
            }.coordinateSpace(.named("board"))
        }.ignoresSafeArea()
    }
    private var stroke: CustomEffect.Line { CustomEffect.Line(color: pen.chatHex, width: Int(width), points: line) }
    private func finishLine() {
        defer { line = [] }
        if line.count == 2 { line += [min(1000, line[0] + 1), line[1]] }   // a dot
        guard line.count >= 4 else { return }
        var all = look.lines ?? []
        guard all.count < Self.most.lines else { problem = "Mehr als \(Self.most.lines) Striche gehen nicht. Nimm einen zurück."; return }
        all.append(stroke)
        // Too long for one message: every line gives up every second point, which nobody sees.
        var tries = 0
        while all.reduce(0, { $0 + $1.points.count / 2 }) > Self.most.points, tries < 4 {
            tries += 1
            for k in all.indices where all[k].points.count > 8 { let count = all[k].points.count / 2; all[k].points = (0..<count).filter { $0 % 2 == 0 || $0 == count - 1 }.flatMap { [all[k].points[$0 * 2], all[k].points[$0 * 2 + 1]] } }
        }
        look.lines = all; Haptics.impact(.light)
    }
    private var brushes: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) { HStack(spacing: 9) {
                ColorPicker("Farbe", selection: $pen, supportsOpacity: false).labelsHidden().frame(width: 40, height: 40)
                ForEach([0xFF5A8A, 0xE0245E, 0xFF9F43, 0xFFE04D, 0x4CD17B, 0x2FD6C3, 0x4AA8FF, 0x9A7BFF, 0xFFC9B0, 0x8A5A3B, 0xFFFFFF, 0x1C1C1E] as [UInt32], id: \.self) { value in
                    let color = Color(chatRGB: value); Button { Haptics.selection(); pen = color } label: { Circle().fill(color).overlay { Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 0.8) }.frame(width: 32, height: 32).padding(4).overlay { if pen.chatHex == color.chatHex { Circle().strokeBorder(.primary, lineWidth: 2.2) } } }.buttonStyle(.lovePress).accessibilityLabel("Farbe \(color.chatHex)")
                }
            } }.scrollIndicators(.hidden)
            HStack(spacing: 12) {
                Circle().fill(pen).overlay { Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 0.8) }.frame(width: 5 + width / 3, height: 5 + width / 3).frame(width: 34)
                Slider(value: $width, in: 8...80) { Text("Strichstärke") }.tint(theme.tint)
                Button("Alles wegwischen", systemImage: "trash") { Haptics.impact(.light); look.lines = nil }.labelStyle(.iconOnly).disabled(look.lines == nil)
            }
        }
    }

    // MARK: Colours, movement, message

    private var colors: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                ForEach(look.colors.indices, id: \.self) { index in
                    VStack(spacing: 6) {
                        ColorPicker("Farbe \(index + 1)", selection: Binding(get: { index < look.colors.count ? Color(chatHex: look.colors[index]) ?? .pink : .pink }, set: { if index < look.colors.count { look.colors[index] = $0.chatHex } }), supportsOpacity: false).labelsHidden().scaleEffect(1.5).frame(width: 52, height: 52)
                        if look.colors.count > 1 { Button("Entfernen") { let at = index; withAnimation(.smooth(duration: 0.2)) { _ = look.colors.remove(at: at) } }.font(.caption2) } else { Text("Farbe").font(.caption2) }
                    }
                }
                if look.colors.count < 3 { Button { withAnimation(.smooth(duration: 0.2)) { look.colors.append(["#ffd84d", "#9a7bff", "#4aa8ff"].first { !look.colors.contains($0) } ?? "#ffffff") } } label: { VStack(spacing: 6) { Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 46, height: 46).background(.quaternary, in: Circle()).frame(height: 52); Text("Mehr").font(.caption2) } }.buttonStyle(.lovePress).accessibilityIdentifier("effect-more-color") }
                Spacer(minLength: 0)
            }
            Picker("Hintergrund", selection: $look.backdrop) { Text("Ohne").tag("none"); Text("Farbig").tag("tint"); Text("Dunkel").tag("dark") }.pickerStyle(.segmented)
        }
    }
    private var motion: some View {
        VStack(spacing: 10) {
            row(CustomEffect.motions.map { ($0.id, $0.title, $0.symbol) }, look.motion) { look.motion = $0 }
            slider("Menge", $look.amount, 0...1); slider("Größe", $look.size, 0...1); slider("Tempo", $look.speed, 0...1); slider("Dauer", $look.seconds, 2...7)
        }
    }
    private var message: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("So macht deine Nachricht mit:").font(.footnote).foregroundStyle(.secondary)
            row(EffectLight.allCases.map { ($0.rawValue, $0.title, $0.symbol) }, look.light) { look.light = $0 }
        }
    }
    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 12) { Text(title).font(.subheadline).frame(width: 58, alignment: .leading); Slider(value: value, in: range) { Text(title) }.tint(theme.tint); if range.upperBound > 1 { Text("\(Int(value.wrappedValue.rounded())) s").font(.caption.monospacedDigit()).foregroundStyle(.secondary) } }
    }
    private func row(_ items: [(String, String, String)], _ chosen: String, pick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(items, id: \.0) { item in
            Button { Haptics.selection(); withAnimation(.smooth(duration: 0.2)) { pick(item.0) } } label: { VStack(spacing: 6) { Image(systemName: item.2).font(.system(size: 19, weight: .semibold)).foregroundStyle(chosen == item.0 ? AnyShapeStyle(theme.ink) : AnyShapeStyle(theme.tint)).frame(width: 50, height: 50).background { Circle().fill(chosen == item.0 ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(.quaternary)) }; Text(item.1).font(.caption2.weight(.medium)).lineLimit(1) }.frame(width: 70) }.buttonStyle(.lovePress).accessibilityAddTraits(chosen == item.0 ? .isSelected : []).accessibilityIdentifier("pick-" + item.0)
        } } }.scrollIndicators(.hidden)
    }

    // MARK: Done

    private var clean: CustomEffect { var value = look; value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines); if value.name.isEmpty { value.name = "Eigener Effekt" }; return value }
    private func finish(_ kept: String?) { Haptics.success(); done(clean, kept) }
    private func save() async {
        saving = true; defer { saving = false }
        let id = draft.id ?? UUID().uuidString
        do { try await EffectCenter.shared.save(OwnEffect(id: id, look: clean)); finish(id) } catch { Haptics.warning(); problem = error.localizedDescription + (draft.id == nil ? "\nMit „Nur diesmal“ kannst du ihn trotzdem senden." : "") }
    }
}
