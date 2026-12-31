import AVFoundation
import CallKit
import PushKit
import SwiftUI
import WatchKit

/// Voice calls on the wrist, also without the iPhone. watchOS shows them like any other call, the voice takes the same way as on the iPhone.
/// The iPhone always rings first. The watch only rings on its own when the iPhone is not there or does not answer.
@MainActor @Observable final class WatchCall: NSObject {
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
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var told: String?
    @ObservationIgnored private var registry: PKPushRegistry?
    @ObservationIgnored private let controller = CXCallController()
    #if targetEnvironment(simulator)
    static let system = false
    #else
    static let system = true
    #endif
    @ObservationIgnored private lazy var provider: CXProvider = {
        let setup = CXProviderConfiguration(); setup.supportsVideo = false; setup.maximumCallGroups = 1; setup.maximumCallsPerCallGroup = 1; setup.supportedHandleTypes = [.generic]
        let value = CXProvider(configuration: setup); value.setDelegate(self, queue: .main); return value
    }()
    private var name: String { WatchModel.shared.name }

    /// Right at the start, also when watchOS only wakes the app because it rings.
    func begin() {
        guard Self.system, registry == nil else { return }
        _ = provider
        let registry = PKPushRegistry(queue: .main); registry.delegate = self; registry.desiredPushTypes = [.voIP]; self.registry = registry
        if let saved = registry.pushToken(for: .voIP) { token = saved.map { String(format: "%02x", $0) }.joined() }
    }
    func attach() {
        guard WatchModel.shared.features?.callsEnabled == true, let token, let account = WatchModel.shared.account, let api = WatchAPI(account), told != account.token + token else { return }
        #if DEBUG
        let place = "sandbox"
        #else
        let place = "production"
        #endif
        let state = account.token + token; told = state
        Task { do { try await api.post("/v1/call/token", ["token": token, "environment": place]) } catch { told = nil } }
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
                guard Self.system else { take(); return }
                do { try await controller.request(CXTransaction(action: CXStartCallAction(call: UUID(uuidString: call)!, handle: CXHandle(type: .generic, value: name)))) }
                catch { _ = try? await ask("end", ["id": call]); fail(call, "Die Uhr lässt gerade keinen Anruf zu. Läuft schon ein anderer?") }
            } catch let ChatSendError.refused(status, words) {
                guard id == call else { return }
                if status == 409, words.hasPrefix("Gerade ist Ruhezeit") { clear(); quiet = words } else { fail(call, words) }
            } catch { if id == call { fail(call, "Keine Verbindung zu eurem Server.") } }
        }
    }
    private func fail(_ call: String, _ words: String) { if Self.system, let uuid = UUID(uuidString: call) { provider.reportCall(with: uuid, endedAt: .now, reason: .failed) }; finish("failed"); clear(); WatchModel.shared.notice = words }

    /// Every wake-up has to become a call for watchOS at once, even when it is long over.
    private func ring(_ call: String, _ from: String?, done: (() -> Void)? = nil) {
        guard let uuid = UUID(uuidString: call) else { done?(); return }
        let known = id == call, over = closed.contains(call), other = busy && !known
        if !known, !over, !other { reset(); id = call; mine = false; phase = .incoming }
        if Self.system {
            let update = CXCallUpdate(); update.remoteHandle = CXHandle(type: .generic, value: from ?? name); update.localizedCallerName = from ?? name; plain(update)
            provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
                done?()
                Task { @MainActor in
                    guard let self else { return }
                    if over || other { self.provider.reportCall(with: uuid, endedAt: .now, reason: other ? .unanswered : .remoteEnded); return }
                    if let error = error as? CXErrorCodeIncomingCallError, error.code != .callUUIDAlreadyExists, self.phase == .incoming, self.id == call { self.finish("missed"); self.clear() }
                }
            }
        } else { done?(); WKInterfaceDevice.current().play(.notification) }
        if !known, !over, !other { follow(nil) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lab-answer") { Task { try? await Task.sleep(for: .seconds(2)); answer() } }
        #endif
    }
    private func plain(_ update: CXCallUpdate) { update.supportsHolding = false; update.supportsGrouping = false; update.supportsUngrouping = false; update.supportsDTMF = false; update.hasVideo = false }
    /// RJ Love is open on the watch while it rings. With the iPhone beside it, that one rings and watchOS shows it here anyway.
    func hint(_ hint: CallHint?) {
        guard let hint, hint.state == "ringing", hint.callerID != WatchModel.shared.account?.userID, !busy, !closed.contains(hint.id), waiting != hint.id else { return }
        waiting = hint.id
        Task {
            if Self.system { try? await Task.sleep(for: .seconds(WatchNet.shared.near ? 8 : 2)) }
            guard waiting == hint.id, WatchModel.shared.ringing == hint.id, !busy, !closed.contains(hint.id) else { return }
            ring(hint.id, name)
        }
    }
    @ObservationIgnored private var waiting: String?
    func answer() {
        guard phase == .incoming, let id, let uuid = UUID(uuidString: id) else { return }
        guard Self.system else { join(); take(); return }
        controller.request(CXTransaction(action: CXAnswerCallAction(call: uuid))) { _ in }
    }
    private func join() {
        guard let call = id else { return }
        phase = .joining; prepareSound()
        Task {
            for attempt in 0..<4 {
                do { let wire = try await ask("answer", ["id": call]); if id == call { adopt(wire) }; return }
                catch let ChatSendError.refused(status, _) where [404, 409, 410].contains(status) { if id == call { end(status == 409 ? .answeredElsewhere : .remoteEnded, status == 409 ? "elsewhere" : "cancelled") }; return }
                catch { if id != call { return }; try? await Task.sleep(for: .milliseconds(400 * (attempt + 1))) }
            }
            if id == call { _ = try? await ask("end", ["id": call]); end(.failed, "lost") }
        }
    }

    // MARK: During the call

    func hangUp() {
        guard busy, let id, let uuid = UUID(uuidString: id) else { return }
        guard Self.system, phase != .starting else { leave(); return }
        controller.request(CXTransaction(action: CXEndCallAction(call: uuid))) { error in if error != nil { Task { @MainActor in self.leave() } } }
    }
    private func leave() {
        guard let call = id else { return }
        finish(phase == .active ? "ended" : mine ? "cancelled" : "declined")
        Task { for _ in 0..<3 { do { try await ask("end", ["id": call]); break } catch ChatSendError.refused { break } catch { try? await Task.sleep(for: .seconds(1)) } } }
    }
    func toggleMute() {
        guard busy, let id, let uuid = UUID(uuidString: id) else { return }
        guard Self.system else { mute(!muted); return }
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: !muted))) { _ in }
    }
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
                } catch ChatSendError.refused(let status, _) where status == 404 || status == 410 { if self.id == call { self.end(.remoteEnded, self.phase == .active ? "lost" : "cancelled") }; return }
                catch { failures += 1; if failures > 14 { if self.id == call { self.end(.failed, "lost") }; return }; try? await Task.sleep(for: .seconds(failures > 3 ? 2 : 0.6)) }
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
            if !mine, let device = wire.device, device != "watch" { end(.answeredElsewhere, "elsewhere"); return }
            guard phase != .active, let key = wire.key, let account = ChatAccess.load(), let url = URL(string: (account.base.hasSuffix("/") ? String(account.base.dropLast()) : account.base) + "/v1/call/audio") else { return }
            audio.play(.none); begun = Date.now.addingTimeInterval(-wire.seconds); phase = .active; WKInterfaceDevice.current().play(.start)
            if Self.system, mine, let uuid = UUID(uuidString: wire.id) { provider.reportOutgoingCall(with: uuid, connectedAt: .now) }
            var base = URLRequest(url: url); base.setValue(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, forHTTPHeaderField: "X-RJ-App-Version"); base.setValue("5", forHTTPHeaderField: "X-RJ-Protocol"); base.setValue("watch", forHTTPHeaderField: "X-RJ-Device")
            line?.close(); line = CallLine(audio: audio, base: base, call: wire.id, key: key); line?.open()
        default: end(wire.reason == "missed" ? .unanswered : wire.reason == "lost" ? .failed : wire.reason == "declined" && !mine ? .declinedElsewhere : .remoteEnded, wire.reason)
        }
    }
    /// Over without a tap here.
    private func end(_ reason: CXCallEndedReason, _ words: String) {
        guard busy, let id, let uuid = UUID(uuidString: id) else { return }
        if Self.system { provider.reportCall(with: uuid, endedAt: .now, reason: reason) }
        finish(words)
    }
    private func finish(_ words: String) {
        guard busy else { return }
        if let id { closed = (closed + [id]).suffix(20) }
        follower?.cancel(); follower = nil; line?.close(); line = nil; audio.stop()
        length = begun.map { Date.now.timeIntervalSince($0) } ?? 0; phase = .over(words); WKInterfaceDevice.current().play(.stop)
        closing?.cancel(); closing = Task { [weak self] in try? await Task.sleep(for: .seconds(words == "elsewhere" ? 0.6 : 1.8)); if !Task.isCancelled { self?.clear() } }
        if !Self.system { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
    private func clear() { closing?.cancel(); audio.stop(); phase = .idle; id = nil; begun = nil; burst = nil }
    private func reset() { closing?.cancel(); audio.stop(); version = -1; effects = 0; muted = false; partnerMuted = false; burst = nil; begun = nil; length = 0 }

    // MARK: Sound

    private func prepareSound() { WatchPlayer.shared.stop(); WatchRecorder.shared.cancel(); try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat) }
    private func take() { prepareSound(); try? AVAudioSession.sharedInstance().setActive(true); sound() }
    private func sound() { guard busy, phase != .incoming else { return }; audio.muted = muted; audio.start(); if mine, phase == .ringing || phase == .starting { audio.play(.ringback) } }
    #if DEBUG
    func pretend(_ what: String) {
        id = "PREVIEW"; mine = what != "incoming"; phase = what == "incoming" ? .incoming : what == "ringing" ? .ringing : .active; begun = .now.addingTimeInterval(-83)
        if what == "effect" { Task { try? await Task.sleep(for: .seconds(1)); show(.heart) } }
    }
    #endif
}

extension WatchCall: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
        let text = credentials.token.map { String(format: "%02x", $0) }.joined()
        MainActor.assumeIsolated { token = text; attach() }
    }
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) { MainActor.assumeIsolated { token = nil } }
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
        let call = payload.dictionaryPayload["rj_call"] as? String, from = payload.dictionaryPayload["rj_name"] as? String
        MainActor.assumeIsolated { ring(call.flatMap { UUID(uuidString: $0)?.uuidString } ?? UUID().uuidString, from, done: completion) }
    }
}

extension WatchCall: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) { MainActor.assumeIsolated { if busy { leave() } } }
    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        MainActor.assumeIsolated {
            guard id == action.callUUID.uuidString else { action.fail(); return }
            prepareSound(); action.fulfill(); provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: .now)
            let update = CXCallUpdate(); update.localizedCallerName = name; plain(update); provider.reportCall(with: action.callUUID, updated: update)
        }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) { MainActor.assumeIsolated { guard id == action.callUUID.uuidString, phase == .incoming else { action.fail(); return }; join(); action.fulfill() } }
    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) { MainActor.assumeIsolated { if id == action.callUUID.uuidString, busy { leave() }; action.fulfill() } }
    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) { MainActor.assumeIsolated { mute(action.isMuted); action.fulfill() } }
    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) { MainActor.assumeIsolated { sound() } }
    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) { MainActor.assumeIsolated { if !busy { audio.stop() } } }
}

/// The whole screen while talking. The voice of the other one makes the ring around the picture breathe.
struct WatchCallScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var picking = false
    var body: some View {
        let call = WatchCall.shared
        ZStack {
            LinearGradient(colors: [LovePalette.pink.opacity(0.6), LovePalette.violet.opacity(0.4), .black], startPoint: .top, endPoint: .bottom).background(.black).ignoresSafeArea()
            VStack(spacing: 3) {
                Spacer(minLength: 0)
                TimelineView(.animation(minimumInterval: 1 / 20, paused: calm || !call.busy)) { line in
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
