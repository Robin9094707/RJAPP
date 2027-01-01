import SwiftUI

/// Lying down for a while. Knows the naps of both, and asks after waking up whether it is over.
@MainActor @Observable final class NapCenter {
    static let shared = NapCenter()
    @ObservationIgnored weak var app: AppState? { didSet { if app !== oldValue { turn += 1 } } }
    private(set) var asking = false
    /// Moves on when a nap runs out, so that nobody looks asleep for longer.
    private var turn = 0
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// "Not yet" counts while RJ Love stays open, and is asked again after a while of using it.
    @ObservationIgnored private var refused: Date?
    @ObservationIgnored private var keyboard = false
    static let longest = 240.0

    private init() {
        for (name, open) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardWillHideNotification, false)] { NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { NapCenter.shared.keyboard = open } } }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { let center = NapCenter.shared; if center.refused.map({ Date.now.timeIntervalSince($0) > 180 }) ?? false { center.refused = nil } } }
    }
    /// Servers before 13.16.0 know no naps.
    var enabled: Bool { app?.features?.napEnabled == true || Self.preview }
    static var preview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--preview")
        #else
        false
        #endif
    }
    var mine: PresencePayload.Nap? { _ = turn; return app?.myStatus?.napping }
    var theirs: PresencePayload.Nap? { _ = turn; return app?.partner?.presence?.napping }

    /// Something changed, or the app was opened.
    func look() {
        ending?.cancel()
        if let next = [mine?.end, theirs?.end].compactMap({ $0 }).min() { ending = Task { try? await Task.sleep(for: .seconds(max(0.5, next.timeIntervalSinceNow + 0.5))); guard !Task.isCancelled else { return }; withAnimation(.smooth(duration: 0.5)) { turn += 1 }; look() } }
        if mine == nil { refused = nil; if asking { withAnimation(.smooth(duration: 0.3)) { asking = false } }; return }
        guard waiting == nil else { return }
        waiting = Task {
            defer { waiting = nil }
            var calm = 0
            // Only whoever stays for a moment is asked, never in the middle of writing, a call or a recording.
            while !Task.isCancelled, let nap = mine, !asking {
                try? await Task.sleep(for: .seconds(1))
                guard UIApplication.shared.applicationState == .active else { return }
                calm = free && Date.now.timeIntervalSince(nap.start) > 150 && refused.map({ Date.now.timeIntervalSince($0) > 600 }) ?? true ? calm + 1 : 0
                if calm >= 4 { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { asking = true }; Haptics.impact(.soft) }
            }
        }
    }
    private var free: Bool {
        guard let app, app.phase == .authenticated, !keyboard, !SurpriseStage.shared.busy, SurpriseStage.shared.playing == nil, CelebrationStage.shared.show == nil else { return false }
        return ChatStore.shared.uncovered && !ChatStore.shared.playing
    }
    func notYet() { refused = .now; withAnimation(.smooth(duration: 0.3)) { asking = false }; look() }

    func start(kind: String, minutes: Double, quiet: Bool, note: Bool) async throws {
        var body: [String: Any] = ["kind": kind, "until": Date.now.addingTimeInterval(min(Self.longest, minutes) * 60).rjISO8601, "quiet": quiet]
        if note { body["note"] = kind == "rest" ? "🛋️ Ich ruhe mich gerade ein bisschen aus" : "😴 Ich schlafe gerade und melde mich, wenn ich wach bin" }
        try await send("start", body)
    }
    func longer(_ minutes: Double) async throws {
        guard let nap = mine else { return }
        try await send("move", ["until": min(nap.end.addingTimeInterval(minutes * 60), .now.addingTimeInterval(Self.longest * 60)).rjISO8601])
    }
    func awake() async throws { try await send("end", [:]); withAnimation(.smooth(duration: 0.3)) { asking = false } }
    func watch(_ on: Bool) async throws { try await send("auto", ["on": on]) }

    private struct Answer: Decodable { let mine: PresencePayload.Nap?; let auto: Bool? }
    private func send(_ what: String, _ body: [String: Any]) async throws {
        guard let app else { return }
        #if DEBUG
        if Self.preview {
            var mine = app.myStatus ?? PresencePayload()
            switch what {
            case "start": mine.nap = .init(kind: body["kind"] as? String ?? "nap", since: Date.now.rjISO8601, until: body["until"] as? String ?? "", quiet: true, source: "hand")
            case "move": mine.nap?.until = body["until"] as? String ?? ""
            case "end": mine.nap = nil
            default: mine.napAuto = body["on"] as? Bool
            }
            withAnimation(.smooth(duration: 0.45)) { app.myStatus = mine }; look(); return
        }
        #endif
        let answer = try await app.api.chatPost("/nap/" + what, body, as: Answer.self)
        // Shown at once; quiet time and the rest follow with the next comparison.
        var mine = app.myStatus ?? PresencePayload(); mine.nap = answer.mine; mine.napAuto = answer.auto
        withAnimation(.smooth(duration: 0.45)) { app.myStatus = mine }
        look(); Task { _ = await app.syncNow(showErrors: false) }
    }
    #if DEBUG
    func preview(_ app: AppState, theirs: Bool, minutes: Double = 50, kind: String = "nap") {
        self.app = app
        let nap = PresencePayload.Nap(kind: kind, since: Date.now.addingTimeInterval(-minutes * 60).rjISO8601, until: Date.now.addingTimeInterval(75 * 60).rjISO8601, quiet: true, source: kind == "sleep" ? "watch" : "hand")
        if theirs { app.pretend(nap) } else { var mine = app.myStatus ?? PresencePayload(); mine.nap = nap; app.myStatus = mine }
        look()
    }
    #endif
}

enum NapLook {
    static let night = LinearGradient(colors: [Color(red: 0.16, green: 0.17, blue: 0.42), Color(red: 0.42, green: 0.30, blue: 0.68)], startPoint: .top, endPoint: .bottom)
    static func length(_ minutes: Double) -> String {
        let all = Int(minutes.rounded())
        return all < 60 ? "\(all) Min." : all % 60 == 0 ? "\(all / 60) Std." : "\(all / 60) Std. \(all % 60) Min."
    }
}

/// Over the picture of somebody who sleeps: night falls on it.
struct NapVeil: View {
    let size: CGFloat
    let nap: PresencePayload.Nap
    /// Off where the picture is cut round: the signs around it are then laid on top from outside.
    var signs = true
    var body: some View {
        ZStack {
            Circle().fill(NapLook.night).opacity(size < 40 ? 0.6 : 0.42)
            Circle().strokeBorder(LinearGradient(colors: [Color(red: 0.72, green: 0.68, blue: 1), Color(red: 0.45, green: 0.42, blue: 0.9)], startPoint: .top, endPoint: .bottom), lineWidth: max(1, size * 0.035))
            // Small pictures carry one sign in the middle, larger ones keep the face free.
            if size < 40 { Image(systemName: NapSigns.symbol(nap)).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white).shadow(color: .black.opacity(0.3), radius: 1) }
            else if signs { NapSigns(size: size, nap: nap) }
        }
        .frame(width: size, height: size).allowsHitTesting(false).accessibilityHidden(true).transition(.opacity)
    }
}
/// A small moon at the edge of the picture, and three z that rise.
struct NapSigns: View {
    let size: CGFloat
    let nap: PresencePayload.Nap
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.resting) private var resting
    @State private var rising = false
    private static func sleeping(_ nap: PresencePayload.Nap) -> Bool { nap.kind != "rest" || nap.asleep == true }
    static func symbol(_ nap: PresencePayload.Nap) -> String { sleeping(nap) ? "moon.fill" : "cup.and.saucer.fill" }
    var body: some View {
        ZStack {
            Image(systemName: Self.symbol(nap)).font(.system(size: size * 0.18, weight: .bold)).foregroundStyle(.white).frame(width: size * 0.36, height: size * 0.36).background(NapLook.night, in: Circle()).overlay { Circle().strokeBorder(.white, lineWidth: max(1, size * 0.025)) }.offset(x: -size * 0.36, y: size * 0.36)
            if Self.sleeping(nap) {
                ForEach(0..<3, id: \.self) { index in
                    Text("z").font(.system(size: size * (0.19 + 0.06 * Double(index)), weight: .heavy, design: .rounded)).foregroundStyle(Color(red: 0.55, green: 0.48, blue: 0.98)).shadow(color: .white, radius: 0.8).shadow(color: .white.opacity(0.8), radius: 1)
                        .offset(x: size * (0.22 + 0.11 * Double(index)), y: size * (-0.24 - 0.14 * Double(index)) + (rising ? -size * 0.05 : size * 0.03))
                        .opacity(calm || rising ? 1 : 0.35)
                        .animation(calm || resting ? nil : .easeInOut(duration: 1.9).repeatForever(autoreverses: true).delay(Double(index) * 0.38), value: rising)
                }
            }
        }
        .frame(width: size, height: size).allowsHitTesting(false).accessibilityHidden(true).transition(.opacity).onAppear { rising = true }
    }
}

/// "Are you awake again?" Comes up when somebody uses RJ Love during a nap.
struct NapQuestion: View {
    @State private var center = NapCenter.shared
    @Environment(AppState.self) private var app
    @State private var busy = false
    var body: some View {
        ZStack {
            if center.asking, let nap = center.mine {
                Color.black.opacity(0.28).ignoresSafeArea().contentShape(Rectangle()).transition(.opacity).accessibilityHidden(true)
                VStack(spacing: 18) {
                    PartnerAvatar(name: app.me?.displayName ?? "Du", size: 84, mine: true)
                    VStack(spacing: 5) {
                        Text("Bist du wieder wach?").font(.title2.weight(.bold)).multilineTextAlignment(.center)
                        TimelineView(.everyMinute) { now in Text("Du ruhst seit \(NapLook.length(max(1, now.date.timeIntervalSince(nap.start) / 60)))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                    }
                    VStack(spacing: 10) {
                        Button { wake() } label: { Label("Ja, ich bin wach", systemImage: "sun.max.fill").font(.headline).frame(maxWidth: .infinity).frame(height: 36) }.buttonStyle(.glassProminent).tint(.orange).accessibilityIdentifier("nap-yes")
                        Button { Haptics.selection(); center.notYet() } label: { Text("Nein, noch nicht").font(.headline).frame(maxWidth: .infinity).frame(height: 36) }.buttonStyle(.glass).accessibilityIdentifier("nap-no")
                    }.disabled(busy)
                }
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 22).frame(maxWidth: 380)
                .background(Color(uiColor: .systemBackground).opacity(0.62), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous)).shadow(color: .black.opacity(0.16), radius: 30, y: 12)
                .padding(.horizontal, 28).transition(.scale(scale: 0.9).combined(with: .opacity)).accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityIdentifier("nap-question")
            }
        }
    }
    private func wake() {
        busy = true
        Task { do { try await center.awake(); Haptics.success() } catch { app.alert = AppAlert(title: "Nicht beendet", message: error.localizedDescription) }; busy = false }
    }
}

/// Who or what began this nap, and when the sleep itself was noticed.
struct NapTraceLines: View {
    let nap: PresencePayload.Nap
    var body: some View {
        if let by = nap.startedBy {
            VStack(alignment: .leading, spacing: 5) {
                line(SleepBy.symbol(by), SleepBy.began(by), nap.start)
                if nap.asleepBy != nil, by == "hand" || by == "wrist", let at = nap.asleepAt?.rjDate { line(SleepBy.symbol(nap.asleepBy), SleepBy.asleep(nap.asleepBy), at) }
            }.accessibilityIdentifier("nap-trace")
        }
    }
    private func line(_ symbol: String, _ words: String, _ at: Date) -> some View {
        HStack(spacing: 7) { Image(systemName: symbol).frame(width: 18); Text(words).lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 4); Text(CalmText.clock(at)).monospacedDigit() }.font(.footnote.weight(.medium)).foregroundStyle(.secondary).accessibilityElement(children: .combine)
    }
}

/// Start a nap, lengthen it, wake up.
struct NapPanel: View {
    @Environment(AppState.self) private var app
    @State private var center = NapCenter.shared
    @AppStorage("rjlove.nap-kind") private var kind = "nap"
    @AppStorage("rjlove.nap-minutes") private var minutes = 90.0
    @AppStorage("rjlove.nap-quiet") private var quiet = true
    @AppStorage("rjlove.nap-note") private var note = false
    @State private var busy = false
    @State private var problem: String?
    private var name: String { app.partner?.displayName ?? "Schatzi" }
    /// The app over there is too old to show it.
    private var early: Bool { app.partner?.presence?.appVersion.map { $0.compare("13.16.0", options: .numeric) == .orderedAscending } ?? false }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let nap = center.mine { running(nap) } else { choose }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            if !center.enabled { Label("Dafür braucht euer Server das Update auf 13.16.0.", systemImage: "server.rack").font(.footnote.weight(.medium)).foregroundStyle(.secondary) }
            else {
                if early, center.mine == nil { Label("Bis \(name) das Update hat, erscheint dort nur deine Ruhezeit.", systemImage: "arrow.down.app").font(.footnote.weight(.medium)).foregroundStyle(.secondary) }
                if SleepCenter.shared.enabled || app.myStatus?.watch != nil || app.myStatus?.napAuto == true || NapCenter.preview { Divider(); watch }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).loveCard().disabled(busy).animation(.smooth(duration: 0.35), value: center.mine)
    }
    private func running(_ nap: PresencePayload.Nap) -> some View {
        TimelineView(.everyMinute) { now in
            let whole = max(60, nap.end.timeIntervalSince(nap.start)), gone = min(1, max(0, now.date.timeIntervalSince(nap.start) / whole))
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 13) {
                    LoveIcon(symbol: nap.kind == "rest" ? "cup.and.saucer.fill" : "moon.zzz.fill", tint: LovePalette.violet, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nap.by == "phone" ? "Dein iPhone vermutet: Du schläfst" : nap.byWatch ? "Deine Uhr sagt: Du schläfst" : nap.kind == "rest" ? "Du ruhst dich aus" : "Dein Nickerchen läuft").font(.headline)
                        Text("Seit \(CalmText.clock(nap.start))" + (nap.byWatch ? "" : " · \(CalmText.left(nap.end))")).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                NapTraceLines(nap: nap)
                if !nap.byWatch {
                    Capsule().fill(.quaternary).frame(height: 8).overlay(alignment: .leading) { GeometryReader { space in Capsule().fill(NapLook.night).frame(width: max(8, space.size.width * gone)) } }.accessibilityHidden(true)
                }
                Button { act { try await center.awake() } } label: { Label("Aufgewacht", systemImage: "sun.max.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glassProminent).tint(.orange).accessibilityIdentifier("nap-awake")
                if !nap.byWatch {
                    HStack(spacing: 8) {
                        ForEach([15.0, 30, 60], id: \.self) { more in Button { act { try await center.longer(more) } } label: { Text("+ " + NapLook.length(more)).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10).background(LovePalette.violet.opacity(0.12), in: Capsule()).foregroundStyle(LovePalette.violet) }.buttonStyle(.lovePress) }
                    }
                }
            }
        }
    }
    private var choose: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Was machst du?", selection: $kind) { Text("😴 Nickerchen").tag("nap"); Text("🛋️ Ausruhen").tag("rest") }.pickerStyle(.segmented).accessibilityIdentifier("nap-kind")
            VStack(spacing: 2) {
                Text(NapLook.length(minutes)).font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                TimelineView(.everyMinute) { now in Text("bis \(CalmText.clock(now.date.addingTimeInterval(minutes * 60))) Uhr").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
            Slider(value: $minutes.animation(.snappy(duration: 0.2)), in: 15...NapCenter.longest, step: 15) { Text("Dauer") }.tint(LovePalette.violet).sensoryFeedback(.selection, trigger: minutes).accessibilityValue(NapLook.length(minutes)).accessibilityIdentifier("nap-length")
            HStack(spacing: 8) {
                ForEach([30.0, 60, 120, 240], id: \.self) { value in
                    Button { Haptics.selection(); withAnimation(.snappy(duration: 0.25)) { minutes = value } } label: { Text(value < 60 ? "30 Min" : "\(Int(value / 60)) Std").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 9).foregroundStyle(minutes == value ? .white : LovePalette.violet).background(minutes == value ? AnyShapeStyle(LovePalette.violet) : AnyShapeStyle(LovePalette.violet.opacity(0.12)), in: Capsule()) }.buttonStyle(.lovePress)
                }
            }
            Toggle("Nachrichten kommen leise an", isOn: $quiet).tint(.green).font(.subheadline)
            if NoticeCenter.shared.mine == nil { Toggle("Als Notiz zeigen, wenn \(name) in den Chat kommt", isOn: $note).tint(.green).font(.subheadline) }
            Button { act { try await center.start(kind: kind, minutes: minutes, quiet: quiet, note: note && NoticeCenter.shared.mine == nil) } } label: { Label(kind == "rest" ? "Jetzt ausruhen" : "Jetzt schlafen", systemImage: kind == "rest" ? "cup.and.saucer.fill" : "moon.zzz.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5) }
                .buttonStyle(.glassProminent).tint(LovePalette.violet).disabled(!center.enabled).accessibilityIdentifier("nap-start")
        }.onAppear { minutes = min(NapCenter.longest, max(15, (minutes / 15).rounded() * 15)) }
    }
    private var watch: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { app.myStatus?.napAuto == true }, set: { on in act { try await center.watch(on) } })) { Label("Schlaf automatisch erkennen", systemImage: "moon.zzz.fill").font(.subheadline.weight(.medium)) }.tint(.green).accessibilityIdentifier("nap-watch")
            Text(app.myStatus?.napAuto == true ? "Mit der Apple Watch an Puls und Ruhe, sonst schätzt es dein iPhone in der Nacht. Öffne RJ Love einmal auf der Uhr und erlaube das Lesen." : "\(name) sieht dann von selbst, dass du schläfst und wieder wach bist.").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func act(_ work: @escaping () async throws -> Void) {
        busy = true; problem = nil
        Task { do { try await work(); Haptics.success() } catch { problem = error.localizedDescription; Haptics.warning() }; busy = false }
    }
}
