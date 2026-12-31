import AVFoundation
import CallKit
import Intents
import PushKit
import SwiftUI
import UIKit

/// Voice calls between the two. iOS shows them like any other call: on the lock screen, in the car, on the headset, in the list of calls.
/// This class keeps the call, CallKit owns the sound, `CallLine` carries the voice.
@MainActor @Observable final class CallCenter: NSObject {
    static let shared = CallCenter()
    enum Phase: Equatable { case idle, starting, ringing, incoming, joining, active, over(String) }
    struct Burst: Equatable { let number: Int, effect: CallEffect, mine: Bool }

    private(set) var phase: Phase = .idle
    private(set) var id: String?
    private(set) var name = "Schatzi"
    private(set) var mine = true
    private(set) var begun: Date?
    private(set) var muted = false
    private(set) var speaker = false
    private(set) var route = ""
    private(set) var partnerMuted = false
    private(set) var partnerRinging = false
    private(set) var partnerOnWatch = false
    private(set) var burst: Burst?
    /// How long it took, for the last look at the screen.
    private(set) var length = 0.0
    private(set) var delay = 0.0
    /// The screen of the call lies above everything. Smaller, it is a pill at the top.
    var shown = false
    /// The other one has quiet time: only whoever really means it rings anyway.
    var quiet: String?
    var problem: String?

    /// A call exists, from the first ring to the last word.
    var busy: Bool { switch phase { case .idle, .over: false; default: true } }
    /// The microphone belongs to the call.
    var usesSound: Bool { busy && phase != .incoming }

    @ObservationIgnored let audio = CallAudio()
    @ObservationIgnored private var line: CallLine?
    @ObservationIgnored private var follower: Task<Void, Never>?
    @ObservationIgnored private var version = -1
    @ObservationIgnored private var effects = 0
    @ObservationIgnored private var sounding = false
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var told: String?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var closed: [String] = []
    @ObservationIgnored private var registry: PKPushRegistry?
    @ObservationIgnored private let controller = CXCallController()
    @ObservationIgnored private var routes: NSObjectProtocol?
    @ObservationIgnored weak var app: AppState?
    #if targetEnvironment(simulator)
    // The simulator has neither a call screen nor call pushes. RJ Love then shows its own.
    static let system = false
    #else
    static let system = true
    #endif
    @ObservationIgnored private lazy var provider: CXProvider = {
        let setup = CXProviderConfiguration()
        setup.supportsVideo = false; setup.maximumCallGroups = 1; setup.maximumCallsPerCallGroup = 1; setup.supportedHandleTypes = [.generic]; setup.includesCallsInRecents = true
        setup.iconTemplateImageData = UIImage(systemName: "heart.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .semibold))?.pngData()
        let value = CXProvider(configuration: setup); value.setDelegate(self, queue: .main); return value
    }()

    /// Right at the start of the app, also when iOS only starts it because it rings.
    func begin() {
        guard Self.system, registry == nil else { return }
        _ = provider
        let registry = PKPushRegistry(queue: .main); registry.delegate = self; registry.desiredPushTypes = [.voIP]; self.registry = registry
        if let saved = registry.pushToken(for: .voIP) { token = saved.map { String(format: "%02x", $0) }.joined() }
    }
    /// The server may ring here from now on. Told once per start and whenever Apple changes the address.
    func attach(_ app: AppState) {
        self.app = app; if !busy { name = app.partner?.displayName ?? name }
        #if DEBUG
        let words = ProcessInfo.processInfo.arguments
        if let list = words.first(where: { $0.hasPrefix("--lab-guard-send=") })?.dropFirst(17).split(separator: "|"), !labbed, app.features?.guardedEnabled == true {
            labbed = true
            Task { for entry in list { let parts = entry.split(separator: ":", maxSplits: 1).map(String.init), file = URL(fileURLWithPath: parts[1]), film = file.pathExtension != "jpg"
                let draft = film ? await ChatDrafts.video(file) : ChatDrafts.image(file); var note = ChatPayload(); note.guarded = ChatGuarded(mode: parts[0], kind: film ? "video" : "image", duration: film ? draft.duration : nil); ChatStore.shared.send(note, drafts: [draft]) } }
        }
        if words.contains("--lab-call"), labbed == false, app.features?.callsEnabled == true { labbed = true; Task { try? await Task.sleep(for: .seconds(2)); call(force: true); if let time = words.first(where: { $0.hasPrefix("--lab-hang=") }).flatMap({ Double($0.dropFirst(11)) }) { try? await Task.sleep(for: .seconds(time)); hangUp() } } }
        #endif
        guard app.features?.callsEnabled == true, let me = app.me?.id else { return }
        let state = me + (token ?? ""); guard told != state else { return }
        told = state
        Task { do { try await tell("token", ["token": token ?? "", "environment": SigningProfile.current.pushEnvironment]) } catch { told = nil } }
    }
    private func api() -> APIClient? { app?.api.sessionCopy() ?? APIClient.saved() }
    @discardableResult private func ask(_ what: String, _ body: [String: any Sendable]) async throws -> CallWire {
        guard let api = api() else { throw APIClientError.invalidServerURL }
        var request = try api.request(path: "/v1/call/" + what, method: "POST", body: JSONSerialization.data(withJSONObject: body)); request.timeoutInterval = 12
        return try await api.execute(request, as: CallWire.self)
    }
    private func tell(_ what: String, _ body: [String: any Sendable]) async throws {
        guard let api = api() else { throw APIClientError.invalidServerURL }
        _ = try await api.execute(try api.request(path: "/v1/call/" + what, method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: EmptyResponse.self)
    }

    // MARK: Calling

    func call(force: Bool = false) {
        guard !busy else { shown = true; return }
        guard app?.features?.callsEnabled == true || app == nil else { problem = "Anrufe klappen, sobald euer Server auf 13.10.0 aktualisiert ist."; return }
        problem = nil; quiet = nil; name = app?.partner?.displayName ?? name
        Task {
            guard await AVAudioApplication.requestRecordPermission() else { problem = "Zum Telefonieren braucht RJ Love das Mikrofon. Du kannst es in den iPhone-Einstellungen unter RJ Love erlauben."; return }
            guard !busy else { return }
            let call = UUID().uuidString
            reset(); id = call; mine = true; phase = .starting; shown = true
            do {
                let wire = try await ask("start", ["id": call, "force": force])
                guard id == call else { _ = try? await ask("end", ["id": call]); return }
                follow(wire)
                guard Self.system else { take(); return }
                let action = CXStartCallAction(call: UUID(uuidString: call)!, handle: CXHandle(type: .generic, value: name)); action.contactIdentifier = nil
                do { try await controller.request(CXTransaction(action: action)) }
                catch { _ = try? await ask("end", ["id": call]); fail("iOS lässt gerade keinen Anruf zu. Läuft schon ein anderer?") }
            } catch let APIClientError.server(status, message) {
                guard id == call else { return }
                let words = message
                if status == 409, words.hasPrefix("Gerade ist Ruhezeit") { clear(); quiet = words }
                else if status == 409, words.hasPrefix("Du wirst gerade") { clear(); await catchUp() }
                else { fail(words) }
            } catch { guard id == call else { return }; fail("Keine Verbindung zu eurem Server.") }
        }
    }
    private func fail(_ words: String) { let call = id; finish("failed", tell: false); if let call, Self.system, let uuid = UUID(uuidString: call) { provider.reportCall(with: uuid, endedAt: .now, reason: .failed) }; clear(); problem = words }

    // MARK: Being called

    /// Every wake-up has to become a call for iOS at once, even when it is long over.
    private func ring(_ call: String, _ from: String?, done: (() -> Void)? = nil) {
        guard let uuid = UUID(uuidString: call) else { done?(); return }
        let known = id == call, over = closed.contains(call), other = busy && !known
        if !known, !over, !other { reset(); id = call; mine = false; name = from ?? app?.partner?.displayName ?? name; phase = .incoming; if !Self.system { shown = true } }
        if Self.system {
            let update = CXCallUpdate(); update.remoteHandle = CXHandle(type: .generic, value: from ?? name); update.localizedCallerName = from ?? name
            update.supportsHolding = false; update.supportsGrouping = false; update.supportsUngrouping = false; update.supportsDTMF = false; update.hasVideo = false
            provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
                done?()
                Task { @MainActor in
                    guard let self else { return }
                    if over || other { self.provider.reportCall(with: uuid, endedAt: .now, reason: other ? .unanswered : .remoteEnded); return }
                    // iOS did not show it, for example because of a focus. The other one hears it ringing on and may leave a message.
                    if let error = error as? CXErrorCodeIncomingCallError, error.code != .callUUIDAlreadyExists, self.phase == .incoming, self.id == call { self.finish("missed", tell: false); self.clear() }
                }
            }
        } else { done?() }
        if !known, !over, !other { follow(nil) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--lab-answer") { Task { try? await Task.sleep(for: .seconds(2)); answer() } }
        #endif
    }
    /// Without a push, the open chat knows about the call as well.
    func hint(_ hint: CallHint?) {
        guard let hint, hint.state == "ringing", hint.callerID != app?.me?.id, !busy, !closed.contains(hint.id) else { return }
        Task { if Self.system { try? await Task.sleep(for: .seconds(2)) }; guard !busy, !closed.contains(hint.id) else { return }; ring(hint.id, app?.partner?.displayName) }
    }
    private func catchUp() async { await ChatStore.shared.refresh() }
    /// In the simulator and on the own screen; on the iPhone the system asks through `CXAnswerCallAction`.
    func answer() {
        guard phase == .incoming, let id, let uuid = UUID(uuidString: id) else { return }
        guard Self.system else { join(); take(); return }
        controller.request(CXTransaction(action: CXAnswerCallAction(call: uuid))) { _ in }
    }
    private func join() {
        guard let call = id else { return }
        phase = .joining; shown = true; prepareSound()
        Task {
            for attempt in 0..<4 {
                do { let wire = try await ask("answer", ["id": call]); if id == call { adopt(wire) }; return }
                catch let APIClientError.server(status, _) where [404, 409, 410].contains(status) { if id == call { end(status == 409 ? .answeredElsewhere : .remoteEnded, status == 409 ? "elsewhere" : "cancelled") }; return }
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
        let words = phase == .active ? "ended" : mine ? "cancelled" : "declined", time = UIApplication.shared.beginBackgroundTask(withName: "Anruf beenden")
        finish(words, tell: false)
        Task {
            for _ in 0..<3 { do { try await ask("end", ["id": call]); break } catch APIClientError.server { break } catch { try? await Task.sleep(for: .seconds(1)) } }
            UIApplication.shared.endBackgroundTask(time)
        }
    }
    func toggleMute() {
        guard busy, let id, let uuid = UUID(uuidString: id) else { return }
        guard Self.system else { mute(!muted); return }
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: !muted))) { _ in }
    }
    private func mute(_ value: Bool) { muted = value; audio.muted = value; guard let id else { return }; Task { _ = try? await ask("signal", ["id": id, "muted": value]) } }
    func toggleSpeaker() {
        guard busy else { return }
        let session = AVAudioSession.sharedInstance(); try? session.overrideOutputAudioPort(speaker ? .none : .speaker); readRoute()
    }
    func send(_ effect: CallEffect) {
        guard phase == .active, let id else { return }
        burst = Burst(number: (burst?.number ?? 0) + 1, effect: effect, mine: true); Haptics.impact(.soft)
        Task { _ = try? await ask("signal", ["id": id, "effect": effect.rawValue]) }
    }
    private func readRoute() {
        let output = AVAudioSession.sharedInstance().currentRoute.outputs.first
        speaker = output?.portType == .builtInSpeaker
        route = speaker ? "Lautsprecher" : output?.portType == .builtInReceiver || output == nil ? "iPhone" : output!.portName
    }

    /// Follows the call on the server: ringing, answered, muted, small effects, over.
    private func follow(_ wire: CallWire?) {
        if let wire { adopt(wire) }
        guard let call = id else { return }
        follower?.cancel()
        follower = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, self.id == call, self.busy, let api = self.api() else { return }
                do {
                    var request = try api.request(path: "/v1/call/state", method: "GET")
                    request.url?.append(queryItems: [.init(name: "id", value: call), .init(name: "version", value: String(self.version)), .init(name: "effect", value: String(self.effects)), .init(name: "wait", value: "8")]); request.timeoutInterval = 14
                    let wire = try await api.execute(request, as: CallWire.self); failures = 0
                    guard !Task.isCancelled, self.id == call else { return }
                    self.adopt(wire)
                } catch APIClientError.server(let status, _) where status == 404 || status == 410 { if self.id == call { self.end(.remoteEnded, self.phase == .active ? "lost" : "cancelled") }; return }
                catch { failures += 1; if failures > 14 { if self.id == call { self.end(.failed, "lost") }; return }; try? await Task.sleep(for: .seconds(failures > 3 ? 2 : 0.6)) }
            }
        }
    }
    private func adopt(_ wire: CallWire) {
        guard wire.id == id, wire.version >= version, busy else { return }
        version = wire.version; partnerMuted = wire.partnerMuted; partnerRinging = wire.partnerRinging; partnerOnWatch = wire.partnerDevice == "watch"
        for item in wire.effects where item.number > effects { effects = item.number; if let effect = CallEffect(rawValue: item.effect) { burst = Burst(number: (burst?.number ?? 0) + 1, effect: effect, mine: false) } }
        delay = line?.roundTrip ?? 0
        switch wire.state {
        case "ringing":
            if mine { if phase == .starting { phase = .ringing }; audio.play(.ringback) }
        case "active":
            if !mine, let device = wire.device, device != "phone" { end(.answeredElsewhere, "elsewhere"); return }
            guard phase != .active else { return }
            guard let key = wire.key else { return }
            audio.play(.none); begun = Date.now.addingTimeInterval(-wire.seconds); phase = .active
            if Self.system, mine, let uuid = UUID(uuidString: wire.id) { provider.reportOutgoingCall(with: uuid, connectedAt: .now) }
            if let api = api(), let base = try? api.request(path: "/v1/call/audio", method: "POST", authenticated: false) { line?.close(); line = CallLine(audio: audio, base: base, call: wire.id, key: key); line?.open() }
        default:
            let reason: CXCallEndedReason = switch wire.reason { case "missed": .unanswered; case "declined": mine ? .remoteEnded : .declinedElsewhere; case "lost": .failed; default: .remoteEnded }
            end(reason, wire.reason)
        }
    }
    /// Over without a tap here.
    private func end(_ reason: CXCallEndedReason, _ words: String) {
        guard busy, let id, let uuid = UUID(uuidString: id) else { return }
        if Self.system { provider.reportCall(with: uuid, endedAt: .now, reason: reason) }
        finish(words, tell: true)
    }
    private func finish(_ words: String, tell: Bool) {
        guard busy else { return }
        if let id { closed = (closed + [id]).suffix(20) }
        follower?.cancel(); follower = nil; line?.close(); line = nil
        let ringingOut = mine && [.ringing, .starting].contains(phase) && tell
        length = begun.map { Date.now.timeIntervalSince($0) } ?? 0
        phase = .over(words); closing?.cancel()
        if ringingOut, sounding { audio.play(.busy) } else { audio.stop() }
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(words == "elsewhere" || !tell ? 0.7 : 2.4)); guard !Task.isCancelled, let self else { return }
            self.clear(); await ChatStore.shared.refresh()
        }
        if !Self.system { drop() }
    }
    private func clear() { closing?.cancel(); audio.stop(); shown = false; phase = .idle; id = nil; begun = nil; burst = nil; sounding = false; AudioSessionGate.release() }
    private func reset() { closing?.cancel(); audio.stop(); version = -1; effects = 0; muted = false; partnerMuted = false; partnerRinging = false; partnerOnWatch = false; burst = nil; begun = nil; delay = 0 }

    // MARK: Sound

    private func prepareSound() {
        AudioSessionGate.settle(); WalkieService.shared.stopPlayback(clearQueue: true); EveningPlaylistService.shared.stop()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP]); try? session.setPreferredIOBufferDuration(0.01); try? session.setPreferredSampleRate(48_000)
        if routes == nil {
            routes = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.busy else { return }
                    // Something else in the app played a sound and changed the session: the microphone comes back at once.
                    if self.sounding, AVAudioSession.sharedInstance().category != .playAndRecord { try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP]) }
                    self.readRoute()
                }
            }
        }
    }
    /// Without CallKit nobody hands over the sound, so RJ Love takes it.
    private func take() { prepareSound(); try? AVAudioSession.sharedInstance().setActive(true); sound() }
    private func drop() { sounding = false }
    private func sound() { guard usesSound else { return }; sounding = true; audio.muted = muted; audio.start(); if mine, phase == .ringing || phase == .starting { audio.play(.ringback) }; readRoute() }
    #if DEBUG
    @ObservationIgnored private var labbed = false
    func pretend(_ what: String) {
        name = app?.partner?.displayName ?? "Sonne"; id = "PREVIEW"; mine = what != "incoming"; shown = true
        phase = what == "incoming" ? .incoming : what == "ringing" ? .ringing : .active; partnerRinging = true; begun = .now.addingTimeInterval(-83); route = "iPhone"
        if what == "effect" { Task { try? await Task.sleep(for: .seconds(1.6)); burst = Burst(number: 1, effect: .heart, mine: false) } }
    }
    #endif
}

extension CallCenter: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
        let text = credentials.token.map { String(format: "%02x", $0) }.joined()
        MainActor.assumeIsolated { token = text; if let app { attach(app) } }
    }
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) { MainActor.assumeIsolated { token = nil } }
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
        let call = payload.dictionaryPayload["rj_call"] as? String, from = payload.dictionaryPayload["rj_name"] as? String
        MainActor.assumeIsolated { ring(call.flatMap { UUID(uuidString: $0)?.uuidString } ?? UUID().uuidString, from, done: completion) }
    }
}

extension CallCenter: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) { MainActor.assumeIsolated { if busy { leave() } } }
    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        MainActor.assumeIsolated {
            guard id == action.callUUID.uuidString else { action.fail(); return }
            prepareSound(); action.fulfill(); provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: .now)
            let update = CXCallUpdate(); update.localizedCallerName = name; update.supportsHolding = false; update.supportsGrouping = false; update.supportsUngrouping = false; update.supportsDTMF = false; update.hasVideo = false
            provider.reportCall(with: action.callUUID, updated: update)
        }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        MainActor.assumeIsolated { guard id == action.callUUID.uuidString, phase == .incoming else { action.fail(); return }; join(); action.fulfill() }
    }
    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) { MainActor.assumeIsolated { if id == action.callUUID.uuidString, busy { leave() }; action.fulfill() } }
    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) { MainActor.assumeIsolated { mute(action.isMuted); action.fulfill() } }
    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) { MainActor.assumeIsolated { sound() } }
    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) { MainActor.assumeIsolated { sounding = false; if !busy { audio.stop() } } }
}

/// Tapping an entry in the list of calls of the iPhone, or asking for a call.
enum CallRequests {
    static let types = ["INStartCallIntent", "INStartAudioCallIntent"]
    @MainActor static func handle(_ activity: NSUserActivity) { CallCenter.shared.call() }
}
