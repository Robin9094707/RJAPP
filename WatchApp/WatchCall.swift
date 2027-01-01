import AVFoundation
import SwiftUI
import UserNotifications
import WatchKit

/// Voice calls on the wrist, also without the iPhone. The voice takes the same way as on the iPhone.
/// The iPhone always rings first. The watch only rings on its own when the iPhone is not there or does not answer.
/// It rings with ordinary notifications and this screen, on purpose without CallKit: on a real watch that took the whole clock down with it.
@MainActor @Observable final class WatchCall {
    static let shared = WatchCall()
    enum Phase: Equatable { case idle, starting, ringing, incoming, joining, active, over(String) }
    private(set) var phase = Phase.idle
    private(set) var id: String?
    private(set) var mine = true
    private(set) var begun: Date?
    private(set) var length = 0.0
    private(set) var muted = false
    private(set) var partnerMuted = false
    private(set) var burst: (effect: CallEffect, start: Date)?
    /// The other one has quiet time: only whoever really means it rings anyway.
    var quiet: String?
    var busy: Bool { switch phase { case .idle, .over: false; default: true } }

    @ObservationIgnored let audio = CallAudio()
    @ObservationIgnored private var line: CallLine?
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var version = -1
    @ObservationIgnored private var effects = 0
    @ObservationIgnored private var closed: [String] = []
    @ObservationIgnored private var told: String?
    @ObservationIgnored private var bell: Task<Void, Never>?
    private var name: String { WatchModel.shared.name }

    /// Tells the server that calls reach this watch. Servers before 13.10.1 would wake it the old way: the empty token makes them stop.
    func attach() {
        guard WatchModel.shared.features?.callsEnabled == true, let account = WatchModel.shared.account, let api = WatchAPI(account), told != account.token else { return }
        told = account.token
        Task { do { try await api.post("/v1/call/token", ["token": String(repeating: "0", count: 64), "environment": "production"]) } catch { told = nil } }
    }
    @discardableResult private func ask(_ what: String, _ body: [String: Any]) async throws -> CallWire {
        guard let api = WatchAPI() else { throw ChatSendError.signedOut }
        return try await api.post("/v1/call/" + what, body, as: CallWire.self)
    }

    // MARK: Calling and being called

    func call(force: Bool = false) {
        guard !busy else { return }
        quiet = nil
        Task {
            guard await AVAudioApplication.requestRecordPermission() else { WatchModel.shared.notice = "Zum Telefonieren braucht RJ Love das Mikrofon. Du kannst es in den Einstellungen der Uhr unter Datenschutz erlauben."; return }
            guard !busy else { return }
            let call = UUID().uuidString; reset(); id = call; mine = true; phase = .starting
            do {
                let wire = try await ask("start", ["id": call, "force": force])
                guard id == call else { _ = try? await ask("end", ["id": call]); return }
                follow(wire)
                take()
            } catch let ChatSendError.refused(status, words) {
                guard id == call else { return }
                if status == 409, words.hasPrefix("Gerade ist Ruhezeit") { clear(); quiet = words } else { fail(call, words) }
            } catch { if id == call { fail(call, "Keine Verbindung zu eurem Server.") } }
        }
    }
    private func fail(_ call: String, _ words: String) { finish("failed"); clear(); WatchModel.shared.notice = words }

    private func ring(_ call: String) {
        guard !busy, !closed.contains(call) else { return }
        reset(); id = call; mine = false; phase = .incoming; follow(nil)
        bell?.cancel(); bell = Task { [weak self] in
            while !Task.isCancelled, let self, self.phase == .incoming, self.id == call { WKInterfaceDevice.current().play(.notification); try? await Task.sleep(for: .seconds(2)) }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lab-answer") { Task { try? await Task.sleep(for: .seconds(2)); answer() } }
        #endif
    }
    /// RJ Love is open on the watch while it rings. With the iPhone beside it, that one rings first.
    func hint(_ hint: CallHint?) {
        guard let hint, hint.state == "ringing", hint.callerID != WatchModel.shared.account?.userID, !busy, !closed.contains(hint.id), waiting != hint.id else { return }
        waiting = hint.id
        Task {
            if WatchNet.shared.near { try? await Task.sleep(for: .seconds(6)) }
            defer { if waiting == hint.id { waiting = nil } }
            guard waiting == hint.id, WatchModel.shared.ringing == hint.id else { return }
            ring(hint.id)
        }
    }
    @ObservationIgnored private var waiting: String?
    /// The ringing notification: tapped, answered there, or it came while RJ Love is open.
    func open(_ text: String, answering: Bool = false) {
        guard let call = UUID(uuidString: text)?.uuidString else { return }
        Self.tidy()
        if closed.contains(call) { WatchModel.shared.notice = "Der Anruf ist schon vorbei."; return }
        ring(call); if answering, id == call { answer() }
    }
    /// Declined on the notification, without opening anything.
    func decline(_ text: String) async {
        guard let call = UUID(uuidString: text)?.uuidString else { return }
        Self.tidy(); if id == call, busy { leave(); return }
        closed = (closed + [call]).suffix(20)
        for _ in 0..<3 { do { try await ask("end", ["id": call]); return } catch ChatSendError.refused { return } catch { try? await Task.sleep(for: .seconds(1)) } }
    }
    /// A notification about a call that no longer rings only confuses.
    static func tidy() {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { all in
            let old = all.filter { $0.request.content.categoryIdentifier == "RJ_CALL" }.map(\.request.identifier)
            if !old.isEmpty { center.removeDeliveredNotifications(withIdentifiers: old) }
        }
    }
    func answer() {
        guard phase == .incoming, let call = id else { return }
        phase = .joining
        Task {
            // Never asked before: now is the moment, otherwise nobody would hear this side.
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard id == call, phase == .joining else { return }
            if !allowed { WatchModel.shared.notice = "RJ Love darf das Mikrofon der Uhr nicht benutzen, du bist deshalb nicht zu hören." }
            join(); take()
        }
    }
    private func join() {
        guard let call = id else { return }
        Task {
            for attempt in 0..<4 {
                do { let wire = try await ask("answer", ["id": call]); if id == call { adopt(wire) }; return }
                catch let ChatSendError.refused(status, _) where [404, 409, 410].contains(status) { if id == call { end(status == 409 ? "elsewhere" : "cancelled") }; return }
                catch { if id != call { return }; try? await Task.sleep(for: .milliseconds(400 * (attempt + 1))) }
            }
            if id == call { _ = try? await ask("end", ["id": call]); end("lost") }
        }
    }

    // MARK: During the call

    func hangUp() { if busy { leave() } }
    private func leave() {
        guard let call = id else { return }
        finish(phase == .active ? "ended" : mine ? "cancelled" : "declined")
        Task { for _ in 0..<3 { do { try await ask("end", ["id": call]); break } catch ChatSendError.refused { break } catch { try? await Task.sleep(for: .seconds(1)) } } }
    }
    func toggleMute() { if busy { mute(!muted) } }
    private func mute(_ value: Bool) { muted = value; audio.muted = value; guard let id else { return }; Task { _ = try? await ask("signal", ["id": id, "muted": value]) } }
    func send(_ effect: CallEffect) {
        guard phase == .active, let id else { return }
        show(effect); WKInterfaceDevice.current().play(.click)
        Task { _ = try? await ask("signal", ["id": id, "effect": effect.rawValue]) }
    }
    private func show(_ effect: CallEffect) {
        let start = Date.now; burst = (effect, start)
        Task { try? await Task.sleep(for: .seconds(4.6)); if burst?.start == start { burst = nil } }
    }

    private func follow(_ wire: CallWire?) {
        if let wire { adopt(wire) }
        guard let call = id else { return }
        follower?.cancel()
        follower = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.id == call, self.busy, let api = WatchAPI() else { return }
                do {
                    let wire = try await api.get("/v1/call/state", ["id": call, "version": String(self.version), "effect": String(self.effects), "wait": "8"], as: CallWire.self); failures = 0
                    guard !Task.isCancelled, self.id == call else { return }
                    self.adopt(wire)
                } catch ChatSendError.refused(let status, _) where status == 404 || status == 410 { if self.id == call { self.end(self.phase == .active ? "lost" : "cancelled") }; return }
                catch { failures += 1; if failures > 14 { if self.id == call { self.end("lost") }; return }; try? await Task.sleep(for: .seconds(failures > 3 ? 2 : 0.6)) }
            }
        }
    }
    private func adopt(_ wire: CallWire) {
        guard wire.id == id, wire.version >= version, busy else { return }
        version = wire.version; partnerMuted = wire.partnerMuted
        for item in wire.effects where item.number > effects { effects = item.number; if let effect = CallEffect(rawValue: item.effect) { show(effect); WKInterfaceDevice.current().play(.notification) } }
        switch wire.state {
        case "ringing": if mine { if phase == .starting { phase = .ringing }; audio.play(.ringback) }
        case "active":
            if !mine, let device = wire.device, device != "watch" { end("elsewhere"); return }
            guard phase != .active, let key = wire.key, let account = ChatAccess.load(), let url = URL(string: (account.base.hasSuffix("/") ? String(account.base.dropLast()) : account.base) + "/v1/call/audio") else { return }
            audio.play(.none); begun = Date.now.addingTimeInterval(-wire.seconds); phase = .active; WKInterfaceDevice.current().play(.start)
            var base = URLRequest(url: url); base.setValue(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, forHTTPHeaderField: "X-RJ-App-Version"); base.setValue("5", forHTTPHeaderField: "X-RJ-Protocol"); base.setValue("watch", forHTTPHeaderField: "X-RJ-Device")
            line?.close(); line = CallLine(audio: audio, base: base, call: wire.id, key: key); line?.open()
        default: end(wire.reason)
        }
    }
    /// Over without a tap here.
    private func end(_ words: String) { finish(words) }
    private func finish(_ words: String) {
        guard busy else { return }
        if let id { closed = (closed + [id]).suffix(20) }
        bell?.cancel(); bell = nil; follower?.cancel(); follower = nil; line?.close(); line = nil; Self.tidy()
        // The session may only be given back once the engine stands still.
        audio.stop { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        length = begun.map { Date.now.timeIntervalSince($0) } ?? 0; phase = .over(words); WKInterfaceDevice.current().play(.stop)
        closing?.cancel(); closing = Task { [weak self] in try? await Task.sleep(for: .seconds(words == "elsewhere" ? 0.6 : 1.8)); if !Task.isCancelled { self?.clear() } }
    }
    private func clear() { closing?.cancel(); audio.stop(); phase = .idle; id = nil; begun = nil; burst = nil }
    private func reset() { closing?.cancel(); audio.stop(); version = -1; effects = 0; muted = false; partnerMuted = false; burst = nil; begun = nil; length = 0 }

    // MARK: Sound

    /// Waking the sound takes a watch up to a second. Nothing of that may hold up the screen, and right after a tap on the notification it can need a second try.
    private func take() {
        WatchPlayer.shared.stop(); if WatchRecorder.shared.recording { WatchRecorder.shared.cancel() }
        guard let call = id else { return }
        Task {
            for attempt in 0..<12 {
                let ready = await Task.detached { () -> Bool in
                    let session = AVAudioSession.sharedInstance()
                    do { try session.setCategory(.playAndRecord, mode: .voiceChat); try session.setActive(true); return true } catch { return false }
                }.value
                guard busy, id == call else { if ready, !busy { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }; return }
                if ready { audio.muted = muted; audio.start(); if mine, phase == .ringing || phase == .starting { audio.play(.ringback) }; return }
                try? await Task.sleep(for: .milliseconds(200 + attempt * 50))
            }
            if id == call, busy { WatchModel.shared.notice = "Der Ton der Uhr ist gerade nicht frei. Läuft noch etwas anderes?"; leave() }
        }
    }
    #if DEBUG
    func pretend(_ what: String) {
        id = "PREVIEW"; mine = what != "incoming"; phase = what == "incoming" ? .incoming : what == "ringing" ? .ringing : .active; begun = .now.addingTimeInterval(-83)
        if what == "effect" { Task { try? await Task.sleep(for: .seconds(1)); show(.heart) } }
    }
    #endif
}

/// The whole screen while talking. The voice of the other one makes the ring around the picture breathe.
struct WatchCallScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dim
    @State private var picking = false
    var body: some View {
        let call = WatchCall.shared
        ZStack {
            LinearGradient(colors: [LovePalette.pink.opacity(0.6), LovePalette.violet.opacity(0.4), .black], startPoint: .top, endPoint: .bottom).background(.black).ignoresSafeArea()
            VStack(spacing: 3) {
                Spacer(minLength: 0)
                TimelineView(.animation(minimumInterval: 1 / 20, paused: calm || !call.busy || dim || phase != .active)) { line in
                    let t = line.date.timeIntervalSinceReferenceDate, loud = call.phase == .active ? call.audio.levels.theirs : 0.25 + 0.25 * sin(t * 3)
                    WatchFace(size: 62).background { Circle().fill(.white.opacity(0.14)).scaleEffect(1.12 + 0.4 * loud); Circle().fill(.white.opacity(0.2)).scaleEffect(1.08 + 0.2 * loud) }
                }.frame(height: 76)
                Text(model.name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                TimelineView(.periodic(from: .now, by: 1)) { _ in Text(words(call)).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8) }
                Spacer(minLength: 4)
                buttons(call)
            }.padding(.horizontal, 8).padding(.bottom, 12)
            if let burst = call.burst { WatchRain(effect: Self.rain[burst.effect] ?? "hearts", start: burst.start, sign: burst.effect.emoji).id(burst.start).ignoresSafeArea() }
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).persistentSystemOverlays(.hidden)
        .sheet(isPresented: $picking) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(CallEffect.allCases) { effect in Button { picking = false; call.send(effect) } label: { Text(effect.emoji).font(.title2).frame(maxWidth: .infinity, minHeight: 46).glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 16, style: .continuous)) }.buttonStyle(.plain).accessibilityLabel(effect.title) }
                }
            }.navigationTitle("Effekte")
        }
        .onChange(of: call.phase) { if call.phase != .active { picking = false } }
    }
    private static let rain: [CallEffect: String] = [.heart: "hearts", .hug: "hearts", .kiss: "hearts", .confetti: "confetti", .fireworks: "fireworks", .stars: "stars", .laugh: "confetti"]
    private func words(_ call: WatchCall) -> String {
        switch call.phase {
        case .idle: ""
        case .starting: "Verbinden …"
        case .ringing: "Es klingelt …"
        case .incoming: "ruft dich an"
        case .joining: "Verbinden …"
        case .active: CallText.clock(Date.now.timeIntervalSince(call.begun ?? .now)) + (call.partnerMuted ? " · stumm" : "")
        case .over(let reason): call.length > 0 ? "Beendet · " + CallText.clock(call.length) : reason == "elsewhere" ? "Auf dem iPhone angenommen" : CallText.ended(reason, mine: call.mine, name: model.name)
        }
    }
    @ViewBuilder private func buttons(_ call: WatchCall) -> some View {
        HStack(spacing: 10) {
            switch call.phase {
            case .incoming:
                round("phone.down.fill", .red, "Ablehnen") { call.hangUp() }
                round("phone.fill", .green, "Annehmen") { call.answer() }
            case .over, .idle: Color.clear.frame(height: 48)
            default:
                round(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? .white : nil, call.muted ? "Mikrofon einschalten" : "Stumm") { call.toggleMute() }.foregroundStyle(call.muted ? .black : .white)
                round("phone.down.fill", .red, "Auflegen") { call.hangUp() }
                round("sparkles", nil, "Effekt senden") { picking = true }.disabled(call.phase != .active).opacity(call.phase == .active ? 1 : 0.45)
            }
        }
    }
    private func round(_ symbol: String, _ tint: Color?, _ title: String, _ work: @escaping () -> Void) -> some View {
        Button(action: work) { Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: 48, height: 48).glassEffect(tint.map { .regular.tint($0).interactive() } ?? .regular.interactive(), in: Circle()) }.buttonStyle(.plain).accessibilityLabel(title)
    }
}

/// A finished call between the messages.
struct WatchCallCard: View {
    let event: ChatEvent
    let mine: Bool
    let name: String
    var body: some View {
        let seconds = event.details.seconds ?? 0, reason = event.details.reason ?? "", missed = !mine && seconds == 0 && ["missed", "cancelled", "busy"].contains(reason)
        Button { WatchCall.shared.call() } label: {
            HStack(spacing: 8) {
                Image(systemName: mine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill").font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(missed ? .red : .green, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(seconds > 0 ? "Sprachanruf" : CallText.ended(reason, mine: mine, name: name)).font(.footnote.weight(.semibold)).foregroundStyle(missed ? .red : .white).lineLimit(2)
                    Text((seconds > 0 ? CallText.clock(Double(seconds)) + " · " : "") + event.date.formatted(date: .omitted, time: .shortened)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading)
            }.padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 7).background(.white.opacity(0.17), in: WatchBubbleShape(mine: mine, tail: true))
        }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(.vertical, 3).accessibilityHint(mine ? "Noch einmal anrufen" : "Zurückrufen")
    }
}
