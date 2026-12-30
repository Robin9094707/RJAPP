import AVFoundation
import Foundation

/// Voice for live radio: 24 kHz mono AAC, sent as length-prefixed packets (UInt16 big endian + data).
enum RadioCodec {
    static let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false)!
    static let aac: AVAudioFormat = {
        var description = AudioStreamBasicDescription(mSampleRate: 24_000, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
                                                      mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &description)!
    }()

    static func packets(in data: Data) -> [Data] {
        var result: [Data] = []; var index = data.startIndex
        while index + 2 <= data.endIndex {
            let size = Int(data[index]) << 8 | Int(data[index + 1]); index += 2
            guard size > 0, index + size <= data.endIndex else { break }
            result.append(data.subdata(in: index..<index + size)); index += size
        }
        return result
    }
    static func resample(_ buffer: AVAudioPCMBuffer, with resampler: AVAudioConverter) -> AVAudioPCMBuffer? {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * pcm.sampleRate / buffer.format.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: capacity) else { return nil }
        var delivered = false
        resampler.convert(to: output, error: nil) { _, status in
            if delivered { status.pointee = .noDataNow; return nil }
            delivered = true; status.pointee = .haveData; return buffer
        }
        return output.frameLength > 0 ? output : nil
    }
    static func encode(_ pcm: AVAudioPCMBuffer, with encoder: AVAudioConverter, last: Bool = false) -> Data {
        var encoded = Data(), consumed = false
        while true {
            let output = AVAudioCompressedBuffer(format: aac, packetCapacity: 8, maximumPacketSize: encoder.maximumOutputPacketSize)
            let status = encoder.convert(to: output, error: nil) { _, state in
                if consumed { state.pointee = last ? .endOfStream : .noDataNow; return nil }
                consumed = true; state.pointee = .haveData; return pcm
            }
            if let descriptions = output.packetDescriptions {
                for index in 0..<Int(output.packetCount) {
                    let packet = descriptions[index], size = Int(packet.mDataByteSize)
                    encoded.append(UInt8(size >> 8)); encoded.append(UInt8(size & 0xff))
                    encoded.append(Data(bytes: output.data + Int(packet.mStartOffset), count: size))
                }
            }
            if status != .haveData || output.packetCount == 0 { break }
        }
        return encoded
    }
    /// A finished sound as uploads of a few seconds each, for sending it over the radio without speaking.
    static func pieces(of sound: AVAudioPCMBuffer) -> [Data] {
        guard let encoder = AVAudioConverter(from: pcm, to: aac) else { return [] }
        encoder.bitRate = 48_000
        var result: [Data] = [], current = Data()
        for packet in packets(in: encode(sound, with: encoder, last: true)) {
            current.append(UInt8(packet.count >> 8)); current.append(UInt8(packet.count & 0xff)); current.append(packet)
            if current.count > 24_000 { result.append(current); current = Data() }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

/// Microphone → AAC packets for the live stream, plus a local recording for the history.
final class RadioCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let tone = AVAudioPlayerNode()
    private var listening = false
    private let lock = NSLock()
    private var pending = Data()
    private var peak: Float = 0
    private var frames: AVAudioFramePosition = 0
    private var file: AVAudioFile?
    private(set) var url: URL?
    var duration: Double { lock.withLock { Double(frames) / RadioCodec.pcm.sampleRate } }
    var level: Double { lock.withLock { let value = Double(peak); peak *= 0.6; return min(1, value * 1.6) } }

    private var observer: NSObjectProtocol?
    private var encoder: AVAudioConverter?
    private var resampler: AVAudioConverter?
    func start() throws {
        guard let encoder = AVAudioConverter(from: RadioCodec.pcm, to: RadioCodec.aac) else { throw MediaError.unreadable }
        encoder.bitRate = 32_000; self.encoder = encoder
        try checkMicrophone()
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("radio-" + UUID().uuidString + ".m4a")
        file = try AVAudioFile(forWriting: target, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000])
        url = target
        engine.attach(tone); engine.connect(tone, to: engine.mainMixerNode, format: RadioCodec.pcm)
        do { try openMicrophone() } catch { file = nil; try? FileManager.default.removeItem(at: target); url = nil; throw error }
        // iOS stops an engine when the route changes, for example to a headset or right after the channel opened.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, listening else { return }
            resume()
        }
    }
    /// The microphone counts as ready only when the engine and the hardware agree. Right after switching between
    /// listening and speaking they do not, and opening it then would end the app.
    private func checkMicrophone() throws {
        let session = AVAudioSession.sharedInstance()
        guard session.isInputAvailable, session.sampleRate > 0 else { throw MediaError.unreadable }
        var usable = false
        let problem = RJCatching {
            let hardware = engine.inputNode.inputFormat(forBus: 0), source = engine.inputNode.outputFormat(forBus: 0)
            usable = hardware.sampleRate > 0 && hardware.channelCount > 0 && source.sampleRate == hardware.sampleRate && source.channelCount > 0
        }
        if let problem { throw problem }
        guard usable else { throw MediaError.unreadable }
    }
    private func openMicrophone() throws {
        try checkMicrophone()
        var failure: Error?
        let problem = RJCatching {
            let input = engine.inputNode
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in self?.consume(buffer) }
            engine.prepare()
            do { try engine.start() } catch { failure = error }
        }
        if let error = problem ?? failure {
            _ = RJCatching { engine.inputNode.removeTap(onBus: 0); engine.stop() }
            throw error
        }
        listening = true
    }
    /// Opens the microphone again after iOS changed the route or briefly took the sound back.
    func resume(attempt: Int = 0) {
        guard !stopped else { return }
        listening = true
        do { try openMicrophone() } catch {
            guard attempt < 15 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, listening, !engine.isRunning else { return }
                resume(attempt: attempt + 1)
            }
        }
    }
    var running: Bool { engine.isRunning }
    private var stopped = false
    /// A short sound for the person speaking, through the session the system already opened.
    func play(_ buffer: AVAudioPCMBuffer?, volume: Float) {
        guard let buffer, engine.isRunning else { return }
        _ = RJCatching { tone.volume = volume; tone.scheduleBuffer(buffer); tone.play() }
    }
    /// The microphone is closed first, so the closing tone is not part of the message.
    func closeMicrophone() {
        guard listening else { return }
        listening = false; _ = RJCatching { engine.inputNode.removeTap(onBus: 0) }
    }

    private func consume(_ buffer: AVAudioPCMBuffer) {
        guard let encoder else { return }
        // The hardware may change between two buffers (headset, end of listening), so follow what really arrives.
        if resampler?.inputFormat != buffer.format { resampler = AVAudioConverter(from: buffer.format, to: RadioCodec.pcm) }
        guard let resampler, let pcm = RadioCodec.resample(buffer, with: resampler), let samples = pcm.floatChannelData?[0] else { return }
        try? file?.write(from: pcm)
        var loudest: Float = 0
        for index in 0..<Int(pcm.frameLength) { loudest = max(loudest, abs(samples[index])) }
        let encoded = RadioCodec.encode(pcm, with: encoder)
        lock.withLock { pending.append(encoded); peak = max(peak, loudest); frames += AVAudioFramePosition(pcm.frameLength) }
    }

    /// Everything encoded since the last call. While an upload is running, packets simply collect.
    /// At most `limit` bytes, always cut between two packets.
    func take(limit: Int = 48_000) -> Data {
        lock.withLock {
            var end = pending.startIndex
            while end + 2 <= pending.endIndex {
                let next = end + 2 + (Int(pending[end]) << 8 | Int(pending[end + 1]))
                if next > pending.endIndex || next - pending.startIndex > limit { break }
                end = next
            }
            let value = Data(pending[pending.startIndex..<end]); pending = Data(pending[end...]); return value
        }
    }

    func stop() {
        closeMicrophone(); stopped = true; _ = RJCatching { tone.stop(); engine.stop() }
        if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil
        file = nil  // closes the recording
    }
}

/// AAC packets → speaker, with a short buffer that absorbs mobile network jitter.
final class RadioPlayback {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    /// Makes a quiet voice loud without distortion.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private let decoder = AVAudioConverter(from: RadioCodec.aac, to: RadioCodec.pcm)
    private var waiting: [AVAudioPCMBuffer] = []
    private var started = false
    private var finished = false
    private var scheduled: Double = 0
    /// Played before the first and after the last word.
    var opening: AVAudioPCMBuffer?
    var closing: AVAudioPCMBuffer?
    private(set) var level = 0.0

    init() {
        engine.attach(node); engine.attach(limiter)
        engine.connect(node, to: limiter, format: RadioCodec.pcm)
        engine.connect(limiter, to: engine.mainMixerNode, format: RadioCodec.pcm)
    }
    /// Decibels added before the limiter.
    var boost: Float = 0 { didSet { AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, min(24, max(-40, boost)), 0) } }
    func activate(volume: Float) throws {
        var failure: Error?
        let problem = RJCatching {
            engine.mainMixerNode.outputVolume = volume
            engine.prepare()
            do { try engine.start() } catch { failure = error }
        }
        if let error = problem ?? failure { throw error }
        started = true
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                guard let self, started, !engine.isRunning else { return }
                _ = RJCatching { self.engine.prepare(); try? self.engine.start(); if self.scheduled > 0, self.engine.isRunning { self.node.play() } }
            }
        }
        flushIfReady(force: finished)
    }
    private var observer: NSObjectProtocol?
    func append(_ data: Data) {
        for packet in RadioCodec.packets(in: data) {
            let input = AVAudioCompressedBuffer(format: RadioCodec.aac, packetCapacity: 1, maximumPacketSize: packet.count)
            packet.withUnsafeBytes { input.data.copyMemory(from: $0.baseAddress!, byteCount: packet.count) }
            input.byteLength = UInt32(packet.count); input.packetCount = 1
            input.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count))
            guard let output = AVAudioPCMBuffer(pcmFormat: RadioCodec.pcm, frameCapacity: 2048) else { continue }
            var used = false
            decoder?.convert(to: output, error: nil) { _, status in
                if used { status.pointee = .noDataNow; return nil }
                used = true; status.pointee = .haveData; return input
            }
            guard output.frameLength > 0, let samples = output.floatChannelData?[0] else { continue }
            var loudest: Float = 0
            for index in 0..<Int(output.frameLength) { loudest = max(loudest, abs(samples[index])) }
            level = min(1, Double(loudest) * 1.6)
            waiting.append(output)
        }
        flushIfReady(force: false)
    }
    /// Seconds that are still to be heard.
    var remaining: Double {
        guard started, let render = node.lastRenderTime, let time = node.playerTime(forNodeTime: render) else { return scheduled }
        return max(0, scheduled - Double(time.sampleTime) / time.sampleRate)
    }
    func finish() {
        guard !finished else { return }
        finished = true
        if let closing, scheduled > 0 || !waiting.isEmpty { waiting.append(closing) }
        flushIfReady(force: true)
    }
    private func flushIfReady(force: Bool) {
        let buffered = waiting.reduce(0.0) { $0 + Double($1.frameLength) / RadioCodec.pcm.sampleRate }
        guard started, !waiting.isEmpty, force || node.isPlaying || buffered >= 0.3 else { return }
        if scheduled == 0, let opening { waiting.insert(opening, at: 0) }
        for buffer in waiting { node.scheduleBuffer(buffer); scheduled += Double(buffer.frameLength) / RadioCodec.pcm.sampleRate }
        waiting.removeAll()
        if !node.isPlaying, engine.isRunning { _ = RJCatching { node.play() } }
    }
    func stop() {
        started = false; _ = RJCatching { node.stop(); engine.stop() }; waiting.removeAll()
        if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil
    }
}
