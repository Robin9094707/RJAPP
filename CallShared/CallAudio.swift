import AVFoundation
import os

/// Microphone and loudspeaker of a call: one engine with the echo cancellation of iOS. Starts only after the system handed over the sound.
final class CallAudio: @unchecked Sendable {
    enum Tone { case none, ringback, busy }
    private var engine: AVAudioEngine?
    private let heard = CallRing(size: 48_000), spoken = CallRing(size: 48_000)
    private let queue = DispatchQueue(label: "rjlove.call-audio", qos: .userInteractive)
    private let lock = OSAllocatedUnfairLock()
    private var timer: DispatchSourceTimer?
    private var jitter = CallJitter()
    private var letters: [Data] = []
    private var number: UInt32 = 0
    private var encoder: AVAudioConverter?, decoder: AVAudioConverter?, resampler: AVAudioConverter?
    private var microphoneRate = 48_000.0
    private var tone = Tone.none, toneAt = 0, silent = false
    private var mine = 0.0, theirs = 0.0
    private var observers: [NSObjectProtocol] = []
    private var wanted = false
    private(set) var arrived = 0

    var muted: Bool { get { lock.withLockUnchecked { silent } } set { lock.withLockUnchecked { silent = newValue; if newValue { letters = [] } } } }
    /// How loud both are right now, 0 to 1, for the picture on the screen.
    var levels: (mine: Double, theirs: Double) { lock.withLockUnchecked { (mine, theirs) } }
    func play(_ value: Tone) { lock.withLockUnchecked { if tone != value { tone = value; toneAt = 0 } } }

    func start() {
        queue.async { [self] in
            guard !wanted else { return }
            wanted = true; jitter = CallJitter(); heard.clear(); spoken.clear()
            encoder = AVAudioConverter(from: CallCodec.pcm, to: CallCodec.opus); encoder?.bitRate = 32_000
            decoder = AVAudioConverter(from: CallCodec.opus, to: CallCodec.pcm)
            open()
            let clock = DispatchSource.makeTimerSource(flags: .strict, queue: queue); clock.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(1)); clock.setEventHandler { [weak self] in self?.tick() }; clock.resume(); timer = clock
            let center = NotificationCenter.default
            observers = [center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { [weak self] note in self?.queue.async { guard let self, self.wanted, note.object as? AVAudioEngine === self.engine else { return }; self.open() } },
                         center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: nil) { [weak self] _ in self?.queue.async { if self?.wanted == true { self?.open() } } }]
        }
    }
    /// Never waits for the sound hardware: on a watch that can take a second, and the screen would stand still for it.
    func stop(_ then: (@Sendable () -> Void)? = nil) {
        lock.withLockUnchecked { letters = []; tone = .none; mine = 0; theirs = 0; silent = false }
        queue.async { [self] in
            wanted = false; timer?.cancel(); timer = nil; observers.forEach { NotificationCenter.default.removeObserver($0) }; observers = []
            close(); then?()
        }
    }
    private func close() { guard let old = engine else { return }; engine = nil; attempt { old.stop() } }
    @discardableResult private func attempt(_ work: () -> Void) -> Bool {
        RJCatching(work) == nil
    }
    /// Built anew each time: after another headset or a pause the old one keeps formats that no longer exist.
    private func open(_ tries: Int = 0) {
        guard wanted else { return }
        close(); let fresh = AVAudioEngine(); var running = false
        let fine = attempt {
            #if !targetEnvironment(simulator)
            // If the echo cancellation does not come up, a call without it is better than none.
            if tries < 4 { try? fresh.inputNode.setVoiceProcessingEnabled(true) }
            #endif
            let input = fresh.inputNode, format = input.outputFormat(forBus: 0)
            let speaker = AVAudioSourceNode(format: CallCodec.pcm) { [weak self] _, _, frames, list -> OSStatus in self?.render(Int(frames), list); return noErr }
            fresh.attach(speaker); fresh.connect(speaker, to: fresh.mainMixerNode, format: CallCodec.pcm)
            if format.sampleRate > 0, format.channelCount > 0 {
                microphoneRate = format.sampleRate
                let ear = AVAudioSinkNode { [weak self] _, frames, list -> OSStatus in
                    #if DEBUG
                    if Self.lab { return noErr }
                    #endif
                    if let self, let first = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list)).first, let data = first.mData {
                        self.spoken.write(data.assumingMemoryBound(to: Float.self), min(Int(frames), Int(first.mDataByteSize) / 4))
                    }
                    return noErr
                }
                fresh.attach(ear); fresh.connect(input, to: ear, format: AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: format.channelCount, interleaved: false))
            }
            fresh.prepare()
            do { try fresh.start(); running = true } catch { running = false }
        }
        if fine, running { engine = fresh; resampler = microphoneRate == CallCodec.rate ? nil : AVAudioConverter(from: AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: microphoneRate, channels: 1, interleaved: false)!, to: CallCodec.pcm); collected = [] }
        else if tries < 20 { queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in guard let self, self.engine == nil else { return }; self.open(tries + 1) } }
    }

    private var collected: [Float] = []
    private var buffer = [Float](repeating: 0, count: 9_600)
    private func tick() {
        listen()
        // Two pieces lie ready for the loudspeaker, the rest waits in order.
        while heard.count < CallCodec.frame * 2 {
            switch jitter.step() {
            case .wait: return
            case .play(let data):
                guard let decoder, let sound = CallCodec.decode(data, decoder), let samples = sound.floatChannelData?[0] else { continue }
                heard.write(samples, Int(sound.frameLength)); last = Array(UnsafeBufferPointer(start: samples, count: Int(sound.frameLength)))
            case .gap:
                // One lost piece is bridged with the fading piece before it.
                last = last.map { $0 * 0.45 }; if last.isEmpty { last = Array(repeating: 0, count: CallCodec.frame) }
                last.withUnsafeBufferPointer { heard.write($0.baseAddress!, $0.count) }
            }
        }
    }
    private var last: [Float] = []
    #if DEBUG
    /// A short tone at every full second instead of the microphone, and on the other side how late it is heard.
    static let lab = ProcessInfo.processInfo.arguments.contains("--lab-call-tone")
    private var labUntil = Date.now, labHeard = 0.0
    private func labTone() {
        let now = Date.now; while labUntil < now { let on = labUntil.timeIntervalSince1970.truncatingRemainder(dividingBy: 1) < 0.1; let piece = (0..<960).map { on ? Float(sin(Double($0) * 0.0575959)) * 0.5 : 0 }; piece.withUnsafeBufferPointer { spoken.write($0.baseAddress!, 960) }; labUntil.addTimeInterval(0.02) }
    }
    #endif
    private func listen() {
        #if DEBUG
        if Self.lab { while spoken.count > 0 { spoken.clear() }; labTone(); microphoneRate = CallCodec.rate; resampler = nil }
        #endif
        let amount = buffer.withUnsafeMutableBufferPointer { spoken.read($0.baseAddress!, $0.count) }
        guard amount > 0 else { return }
        if let resampler {
            guard let source = AVAudioPCMBuffer(pcmFormat: resampler.inputFormat, frameCapacity: AVAudioFrameCount(amount)), let target = AVAudioPCMBuffer(pcmFormat: CallCodec.pcm, frameCapacity: AVAudioFrameCount(Double(amount) * CallCodec.rate / microphoneRate) + 64) else { return }
            source.frameLength = AVAudioFrameCount(amount); buffer.withUnsafeBufferPointer { source.floatChannelData![0].update(from: $0.baseAddress!, count: amount) }
            var used = false
            resampler.convert(to: target, error: nil) { _, state in if used { state.pointee = .noDataNow; return nil }; used = true; state.pointee = .haveData; return source }
            collected.append(contentsOf: UnsafeBufferPointer(start: target.floatChannelData![0], count: Int(target.frameLength)))
        } else { collected.append(contentsOf: buffer[0..<amount]) }
        while collected.count >= CallCodec.frame {
            guard let piece = AVAudioPCMBuffer(pcmFormat: CallCodec.pcm, frameCapacity: AVAudioFrameCount(CallCodec.frame)) else { return }
            piece.frameLength = AVAudioFrameCount(CallCodec.frame); collected.withUnsafeBufferPointer { piece.floatChannelData![0].update(from: $0.baseAddress!, count: CallCodec.frame) }
            let loud = collected[0..<CallCodec.frame].reduce(Float(0)) { max($0, abs($1)) }; collected.removeFirst(CallCodec.frame)
            number &+= 1
            let data = encoder.flatMap { CallCodec.encode(piece, $0) }
            lock.withLockUnchecked {
                mine = silent ? 0 : max(Double(min(1, loud * 1.8)), mine * 0.8)
                // Nobody fetches it: the net is stuck. Words from a second ago would only delay the new ones.
                if let data, !silent { letters.append(CallCodec.pack(number, data)); if letters.count > 60 { letters.removeFirst(letters.count - 60) } }
            }
        }
    }
    private func render(_ frames: Int, _ list: UnsafeMutablePointer<AudioBufferList>) {
        guard let data = UnsafeMutableAudioBufferListPointer(list).first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        let ready = heard.read(data, frames); for index in ready..<max(ready, frames) { data[index] = 0 }
        var loud: Float = 0; for index in 0..<ready { loud = max(loud, abs(data[index])) }
        #if DEBUG
        if Self.lab, loud > 0.2 { let now = Date.now.timeIntervalSince1970; if now - labHeard > 0.5 { let late = now.truncatingRemainder(dividingBy: 1); let count = arrived, goal = jitter.goal; DispatchQueue.global().async { NSLog("RJCALL late %.0f ms, arrived %d, goal %d", late * 1000, count, goal) } }; labHeard = now }
        #endif
        lock.withLockUnchecked {
            theirs = max(Double(min(1, loud * 1.6)), theirs * 0.86)
            guard tone != .none else { return }
            // The tones everybody knows from the telephone here: 425 Hz, one second of five while it rings, short ones when busy.
            for index in 0..<frames {
                let at = Double(toneAt) / CallCodec.rate, place = tone == .ringback ? at.truncatingRemainder(dividingBy: 5) : at.truncatingRemainder(dividingBy: 0.96), length = tone == .ringback ? 1.0 : 0.48
                if place < length, tone == .ringback || at < 2.9 { data[index] += Float(sin(at * 425 * 2 * .pi) * 0.12 * min(1, place * 80, (length - place) * 80)) }
                toneAt += 1
            }
        }
    }

    /// Everything said since the last question.
    func take() -> Data { lock.withLockUnchecked { let all = letters.reduce(into: Data()) { $0.append($1) }; letters = []; return all } }
    func add(_ data: Data) { let pieces = CallCodec.unpack(data); queue.async { [self] in arrived += pieces.count; pieces.forEach { jitter.add($0.0, $0.1) } } }
}

/// Carries the voice over the ordinary connection to the server, so a call gets through wherever RJ Love does.
final class CallLine: @unchecked Sendable {
    private let audio: CallAudio, session: URLSession, base: URLRequest, call: String, key: String
    private var tasks: [Task<Void, Never>] = []
    private let lock = OSAllocatedUnfairLock()
    private var flying = 0, trip = 0.0, shut = false
    /// The way there and back in seconds, smoothed.
    var roundTrip: Double { lock.withLockUnchecked { trip } }
    /// `base` carries address and version of this device.
    init(audio: CallAudio, base: URLRequest, call: String, key: String) {
        self.audio = audio; self.base = base; self.call = call; self.key = key
        let setup = URLSessionConfiguration.ephemeral
        setup.timeoutIntervalForRequest = 15; setup.httpMaximumConnectionsPerHost = 6; setup.networkServiceType = .responsiveAV; setup.waitsForConnectivity = false
        session = URLSession(configuration: setup)
    }
    private func request(_ method: String, _ query: String) -> URLRequest {
        var value = base; let url = base.url!.absoluteString
        value.url = URL(string: url + "?id=" + call + query)!; value.httpMethod = method; value.setValue(key, forHTTPHeaderField: "X-RJ-Call"); value.setValue(nil, forHTTPHeaderField: "Content-Type"); return value
    }
    func open() {
        tasks = [Task.detached(priority: .high) { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(60)); self?.send() }
        }, Task.detached(priority: .high) { [weak self] in
            var after = 0
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    let (data, answer) = try await self.session.data(for: self.request("GET", "&after=\(after)&wait=8")); let http = answer as? HTTPURLResponse
                    if http?.statusCode == 200 { after = Int(http?.value(forHTTPHeaderField: "X-RJ-Next") ?? "") ?? after; if !data.isEmpty { self.audio.add(data) } }
                    else { try await Task.sleep(for: .milliseconds(400)) }
                } catch { try? await Task.sleep(for: .milliseconds(250)) }
            }
        }]
    }
    private func send() {
        guard lock.withLockUnchecked({ if shut || flying >= 3 { return false }; flying += 1; return true }) else { return }
        let data = audio.take(); guard !data.isEmpty else { lock.withLockUnchecked { flying -= 1 }; return }
        Task.detached(priority: .high) { [self] in
            let begun = Date.now; var letter = request("POST", ""); letter.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type"); letter.timeoutInterval = 4
            let fine = (try? await session.upload(for: letter, from: data)) != nil, took = Date.now.timeIntervalSince(begun)
            lock.withLockUnchecked { flying -= 1; if fine { trip = trip == 0 ? took : trip * 0.85 + took * 0.15 } }
        }
    }
    /// The session itself only ends with this object: a piece of sound on its way must never meet a session that is already gone.
    func close() { lock.withLockUnchecked { shut = true }; tasks.forEach { $0.cancel() }; tasks = []; session.getAllTasks { $0.forEach { $0.cancel() } } }
    deinit { session.invalidateAndCancel() }
}
