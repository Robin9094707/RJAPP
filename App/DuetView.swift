import SwiftUI

/// What each of the two gave. The words of the other one only arrive once both are there.
struct DuetState: Codable, Equatable {
    var mine: String?
    var waiting = false
    var theirs: String?
    var since: String?
    var seen = false
    var complete: Bool { mine != nil && theirs != nil }
}

@MainActor @Observable final class DuetCenter {
    static let shared = DuetCenter()
    private(set) var state: DuetState?
    private(set) var shown = false
    /// Opened by hand from the profile, so nothing has to be new.
    private(set) var again = false
    var words = ""
    var problem: String?
    @ObservationIgnored private var looking: Task<Void, Never>?
    private static let laterKey = "rjlove.duet-later"
    private var app: AppState? { CareCenter.shared.app }
    var enabled: Bool { app?.features?.duetEnabled == true && app?.partner != nil && state != nil }
    var partner: String { app?.partner?.displayName ?? "Schatzi" }
    /// The way back stays hidden until it was met once.
    var met: Bool { enabled && (state?.mine != nil || UserDefaults.standard.object(forKey: Self.laterKey) != nil) }

    /// It comes by itself at most like this: once to begin, once more when the other one waits, and once when both are there.
    private var due: Bool {
        guard enabled, !shown, let state else { return false }
        if state.complete { return !state.seen }
        guard state.mine == nil else { return false }
        let later = UserDefaults.standard.string(forKey: Self.laterKey)
        return later == nil || (state.waiting && later != "waiting")
    }
    func adopt(_ value: DuetState) { if state != value { withAnimation(.smooth(duration: 0.4)) { state = value } }; look() }
    func look() {
        guard looking == nil, due else { return }
        looking = Task {
            defer { looking = nil }
            while !Task.isCancelled, due {
                try? await Task.sleep(for: .seconds(2.5))
                if UIApplication.shared.applicationState == .background { return }
                guard UIApplication.shared.applicationState == .active else { continue }
                // Never into the middle of something, and never on top of another great moment.
                guard SurpriseStage.shared.free, CelebrationStage.shared.show == nil else { continue }
                try? await Task.sleep(for: .milliseconds(700))
                guard due, UIApplication.shared.applicationState == .active, SurpriseStage.shared.free, CelebrationStage.shared.show == nil else { continue }
                open(by: false)
            }
        }
    }
    func open(by hand: Bool = true) { problem = nil; again = hand; withAnimation(.easeOut(duration: 0.45)) { shown = true } }
    func close() {
        if let state, state.mine == nil { UserDefaults.standard.set(state.waiting ? "waiting" : "first", forKey: Self.laterKey) }
        if state?.complete == true, state?.seen != true { state?.seen = true; Task { await send("seen", [:]) } }
        withAnimation(.easeInOut(duration: 0.4)) { shown = false }
    }
    func seal() async -> Bool {
        let text = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return false }
        problem = nil
        guard await send("seal", ["words": text]) else { problem = "Gerade keine Verbindung. Halte gleich noch einmal, dein Satz bleibt stehen."; return false }
        words = ""; return true
    }
    @discardableResult private func send(_ what: String, _ body: [String: Any]) async -> Bool {
        #if DEBUG
        if rehearsal { if let text = body["words"] as? String { state?.mine = text; if state?.waiting == true { state?.theirs = "Dass du mich immer zum Lachen bringst, auch montags." } }; return true }
        #endif
        guard let api = app?.api, let data = try? JSONSerialization.data(withJSONObject: body), let request = try? api.request(path: "/v1/duet/" + what, method: "POST", body: data),
              let value = try? await api.execute(request, as: DuetState.self) else { return false }
        withAnimation(.smooth(duration: 0.4)) { state = value }
        return true
    }
    func reset() { looking?.cancel(); looking = nil; state = nil; shown = false; words = ""; problem = nil }
    #if DEBUG
    @ObservationIgnored private var rehearsal = false
    func rehearse(_ name: String) {
        rehearsal = true
        state = name == "reveal" ? DuetState(mine: "Dein Lächeln, wenn du mich siehst.", waiting: true, theirs: "Dass du mich immer zum Lachen bringst, auch montags.") : name == "sealed" ? DuetState(mine: "Dein Lächeln.") : DuetState(waiting: name == "waiting")
        if name == "write" || name == "waiting" { words = "Dein Lächeln, wenn du mich siehst." }
        withAnimation { shown = true }
    }
    #endif
}

/// One half of a heart. The seam runs in a soft wave, so both halves fit into each other.
private struct HeartHalf: Shape {
    let left: Bool
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path(); path.move(to: at(0.5, 0.25))
        if left {
            path.addCurve(to: at(0.02, 0.32), control1: at(0.42, -0.02), control2: at(0.06, -0.03))
            path.addCurve(to: at(0.5, 0.97), control1: at(-0.03, 0.62), control2: at(0.33, 0.80))
        } else {
            path.addCurve(to: at(0.98, 0.32), control1: at(0.58, -0.02), control2: at(0.94, -0.03))
            path.addCurve(to: at(0.5, 0.97), control1: at(1.03, 0.62), control2: at(0.67, 0.80))
        }
        path.addCurve(to: at(0.5, 0.61), control1: at(0.43, 0.86), control2: at(0.57, 0.73))
        path.addCurve(to: at(0.5, 0.25), control1: at(0.43, 0.49), control2: at(0.57, 0.37))
        path.closeSubpath()
        return path
    }
}

struct DuetOverlay: View {
    @State private var center = DuetCenter.shared
    var body: some View { ZStack { if center.shown { DuetStage().transition(.opacity.combined(with: .scale(scale: 1.04))) } } }
}

private struct DuetStage: View {
    @State private var center = DuetCenter.shared
    @State private var pressed: Date?
    @State private var beat: Task<Void, Never>?
    @State private var sending = false
    @State private var joined = false
    @State private var speaking = 0
    @State private var bursts = 0
    @State private var pulse = false
    @FocusState private var writing: Bool
    @Environment(\.accessibilityReduceMotion) private var calm
    static let hold = 2.4
    private var state: DuetState { center.state ?? DuetState() }
    private var ready: Bool { !center.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ZStack {
            backdrop
            GeometryReader { room in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)
                        headline.padding(.horizontal, 30)
                        heart(min(room.size.width * 0.52, room.size.height * (writing ? 0.24 : 0.30))).padding(.vertical, writing ? 18 : 34)
                        Group { if state.complete { answers } else if state.mine == nil { composer } }.padding(.horizontal, 20)
                        if let problem = center.problem { Text(problem).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center).padding(.horizontal, 30).padding(.top, 14) }
                        Spacer(minLength: 24)
                        footer.padding(.bottom, 14)
                    }.frame(maxWidth: 560).frame(maxWidth: .infinity, minHeight: room.size.height)
                }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
            }
        }
        .animation(calm ? nil : .smooth(duration: 0.35), value: writing)
        .task(id: state.complete) { if state.complete { await reveal() } }
        .onDisappear { release() }
        .accessibilityAddTraits(.isModal).accessibilityIdentifier("duet")
    }

    private var backdrop: some View {
        Rectangle().fill(.regularMaterial).overlay {
            LinearGradient(colors: [LovePalette.pink.opacity(0.20), LovePalette.violet.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom)
        }.ignoresSafeArea().contentShape(Rectangle()).onTapGesture { writing = false }.accessibilityHidden(true)
    }

    private var headline: some View {
        VStack(spacing: 9) {
            Text(title).font(.loveDisplay(28, weight: .bold)).multilineTextAlignment(.center)
            Text(detail).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.contentTransition(.opacity).animation(.smooth(duration: 0.4), value: state).accessibilityElement(children: .combine)
    }
    private var title: String {
        if state.complete { return "Zusammen ein Ganzes" }
        if state.mine != nil { return "Deine Hälfte ist da" }
        return state.waiting ? "\(center.partner) wartet auf dich" : "Nur für euch zwei"
    }
    private var detail: String {
        if state.complete { return "Das liebt ihr gerade aneinander." }
        if state.mine != nil { return "Jetzt fehlt nur noch die von \(center.partner). Dann seht ihr beide, was der andere geschrieben hat." }
        return "Was liebst du gerade an \(center.partner)? Schreib einen Satz und halte dann deine Hälfte gedrückt."
    }

    // MARK: Heart

    private func heart(_ size: CGFloat) -> some View {
        let apart: CGFloat = state.complete ? (joined ? 0 : size * 0.62) : size * 0.045
        return TimelineView(.animation(minimumInterval: 1 / 60, paused: pressed == nil)) { line in
            let progress = pressed.map { min(1, max(0, line.date.timeIntervalSince($0) / Self.hold)) } ?? (state.mine != nil ? 1 : 0)
            ZStack {
                half(left: true, fill: progress, size: size).offset(x: -apart)
                half(left: false, fill: state.waiting || state.complete ? 1 : 0, size: size).offset(x: apart)
            }.scaleEffect(1 + (pressed == nil ? 0 : 0.05 * progress))
        }
        .frame(width: size, height: size)
        .scaleEffect(pulse ? 1.09 : 1)
        .overlay { LoveHeartBurst(trigger: bursts) }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in press() }.onEnded { _ in release() }, isEnabled: state.mine == nil && !sending)
        .accessibilityElement(children: .ignore).accessibilityLabel(state.complete ? "Ein ganzes Herz" : "Deine Hälfte des Herzens").accessibilityHint(state.mine == nil ? "Doppeltippen, um deinen Satz abzugeben" : "")
        .accessibilityAddTraits(state.mine == nil ? .isButton : .isImage).accessibilityAction { if ready { finish() } else { writing = true } }.accessibilityIdentifier("duet-heart")
    }
    private func half(left: Bool, fill: Double, size: CGFloat) -> some View {
        let shape = HeartHalf(left: left), colors = left ? [LovePalette.blush, LovePalette.pink] : [LovePalette.pink, LovePalette.violet]
        return ZStack {
            shape.fill(.ultraThinMaterial)
            // Fills like a glass, from below.
            shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)).mask(alignment: .bottom) { Rectangle().frame(height: size * fill) }
            shape.stroke(LovePalette.pink.opacity(fill >= 1 ? 0 : 0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: left ? [] : [5, 6]))
        }.frame(width: size, height: size).shadow(color: LovePalette.pink.opacity(0.35 * fill), radius: 16, y: 8)
    }

    // MARK: Holding

    private func press() {
        guard pressed == nil, !sending, state.mine == nil else { return }
        guard ready else { if !writing { Haptics.warning(); writing = true }; return }
        writing = false; pressed = .now
        beat = Task {
            // A heartbeat that grows firmer.
            for step in 0..<4 {
                Haptics.impact(step < 2 ? .soft : .medium); try? await Task.sleep(for: .milliseconds(150)); if Task.isCancelled { return }
                Haptics.impact(step < 2 ? .soft : .medium); try? await Task.sleep(for: .seconds(Self.hold / 4 - 0.15)); if Task.isCancelled { return }
            }
            finish()
        }
    }
    private func release() { beat?.cancel(); beat = nil; if !sending { pressed = nil } }
    private func finish() {
        guard !sending else { return }
        sending = true; beat = nil; writing = false
        Task {
            let done = await center.seal()
            sending = false; pressed = nil
            if done { Haptics.success(); if !state.complete { bursts += 1 } } else { Haptics.warning() }
        }
    }
    private func reveal() async {
        guard !joined else { return }
        try? await Task.sleep(for: .milliseconds(calm ? 100 : 750))
        withAnimation(calm ? nil : .spring(duration: 0.85, bounce: 0.38)) { joined = true }
        try? await Task.sleep(for: .milliseconds(calm ? 100 : 430)); Haptics.impact(.heavy); bursts += 1
        for _ in 0..<2 where !calm {
            withAnimation(.easeOut(duration: 0.13)) { pulse = true }; try? await Task.sleep(for: .milliseconds(140)); Haptics.impact(.soft)
            withAnimation(.easeIn(duration: 0.22)) { pulse = false }; try? await Task.sleep(for: .milliseconds(300))
        }
        for step in 1...3 { withAnimation(.spring(duration: 0.5, bounce: 0.3)) { speaking = step }; Haptics.impact(.light); try? await Task.sleep(for: .milliseconds(650)) }
    }

    // MARK: Words

    private var composer: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField("Dein Satz", text: $center.words, axis: .vertical).lineLimit(1...4).focused($writing).submitLabel(.done)
                .padding(.horizontal, 18).padding(.vertical, 14).glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous)).accessibilityIdentifier("duet-words")
                .onChange(of: center.words) { _, value in
                    // Return ends the sentence instead of beginning a second line.
                    if value.contains("\n") { center.words = value.replacingOccurrences(of: "\n", with: ""); writing = false }
                    if center.words.count > 140 { center.words = String(center.words.prefix(140)) }
                }
            if center.words.count > 100 { Text("\(140 - center.words.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(.trailing, 14) }
        }
    }
    private var answers: some View {
        VStack(spacing: 10) {
            if speaking >= 1 { bubble(state.theirs ?? "", mine: false).transition(.scale(scale: 0.5, anchor: .bottomLeading).combined(with: .opacity)) }
            if speaking >= 2 { bubble(state.mine ?? "", mine: true).transition(.scale(scale: 0.5, anchor: .bottomTrailing).combined(with: .opacity)) }
        }.frame(minHeight: 130, alignment: .top)
    }
    private func bubble(_ text: String, mine: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if mine { Spacer(minLength: 44) } else { PartnerAvatar(name: center.partner, size: 30) }
            Text(text).font(.body).foregroundStyle(mine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary)).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(mine ? AnyShapeStyle(LovePalette.blue) : AnyShapeStyle(Color(uiColor: .systemGray5)), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            if !mine { Spacer(minLength: 24) }
        }.accessibilityElement(children: .ignore).accessibilityLabel((mine ? "Du: " : center.partner + ": ") + text)
    }

    @ViewBuilder private var footer: some View {
        if state.complete || state.mine != nil {
            if !state.complete || speaking >= 3 || calm { Button { center.close() } label: { Text(state.complete ? "Für immer" : "Fertig").font(.headline).padding(.horizontal, 26).padding(.vertical, 6) }.buttonStyle(.glassProminent).tint(LovePalette.pink).transition(.opacity).accessibilityIdentifier("duet-close") }
        } else if !writing {
            VStack(spacing: 12) {
                Text(sending ? "Einen Moment …" : ready ? "Halte deine Hälfte gedrückt" : "\(center.partner) sieht deinen Satz erst, wenn beide Hälften da sind.").font(.footnote.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 40)
                Button("Später") { center.close() }.buttonStyle(.glass).disabled(sending).accessibilityIdentifier("duet-later")
            }
        }
    }
}
