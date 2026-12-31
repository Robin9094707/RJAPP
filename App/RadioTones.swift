import AVFoundation
import Foundation
import Observation

/// The sounds of the walkie-talkie: built-in tones or an own recording for every moment.
@MainActor @Observable final class RadioTones {
    static let shared = RadioTones()
    enum Slot: String, CaseIterable, Identifiable {
        case press, release, incoming, over
        var id: String { rawValue }
        var title: String { switch self { case .press: "Taste drücken"; case .release: "Taste loslassen"; case .incoming: "Funk beginnt"; case .over: "Funk endet" } }
        var detail: String {
            switch self {
            case .press: "Wenn du zu sprechen beginnst"
            case .release: "Wenn du fertig bist"
            case .incoming: "Bevor du die Stimme hörst"
            case .over: "Wenn dein Lieblingsmensch fertig ist"
            }
        }
        var symbol: String { switch self { case .press: "hand.tap.fill"; case .release: "hand.raised.fill"; case .incoming: "arrow.down.left"; case .over: "checkmark" } }
        var standard: Tone { switch self { case .press: .click; case .release: .roger; case .incoming: .chirp; case .over: .static } }
    }
    enum Tone: String, CaseIterable, Identifiable {
        case click, roger, chirp, `static`, soft, heart, space, off, custom
        var id: String { rawValue }
        var title: String {
            switch self {
            case .click: "Klick"; case .roger: "Roger-Piep"; case .chirp: "Doppelpiep"; case .static: "Rauschen"
            case .soft: "Sanft"; case .heart: "Herzschlag"; case .space: "Raumfahrt"; case .off: "Kein Ton"; case .custom: "Eigener Ton"
            }
        }
    }
    static let maximumSeconds = 2.0

    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "rjlove.walkie-roger") } }
    private var choices: [Slot: Tone] = [:]
    private(set) var revision = 0
    private(set) var recording: Slot?
    var error: String?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var recordTask: Task<Void, Never>?

    private init() {
        enabled = UserDefaults.standard.object(forKey: "rjlove.walkie-roger") as? Bool ?? true
        for slot in Slot.allCases { choices[slot] = UserDefaults.standard.string(forKey: "rjlove.radio-tone-" + slot.rawValue).flatMap(Tone.init) ?? slot.standard }
    }
    /// After the settings backup was restored.
    func reloadPreference() {
        enabled = UserDefaults.standard.object(forKey: "rjlove.walkie-roger") as? Bool ?? true
        for slot in Slot.allCases {
            let saved = UserDefaults.standard.string(forKey: "rjlove.radio-tone-" + slot.rawValue).flatMap(Tone.init) ?? slot.standard
            // An own recording stays on the iPhone where it was made. Without it the usual tone sounds.
            let tone = saved == .custom && !FileManager.default.fileExists(atPath: Self.url(slot).path) ? slot.standard : saved
            if choices[slot] != tone { choices[slot] = tone; revision += 1 }
        }
    }
    func tone(_ slot: Slot) -> Tone { choices[slot] ?? slot.standard }
    func choose(_ tone: Tone, for slot: Slot) {
        choices[slot] = tone; UserDefaults.standard.set(tone.rawValue, forKey: "rjlove.radio-tone-" + slot.rawValue); revision += 1
    }
    func hasCustom(_ slot: Slot) -> Bool { _ = revision; return FileManager.default.fileExists(atPath: Self.url(slot).path) }

    /// Ready to schedule, in the voice format. `nil` means silence.
    func buffer(_ slot: Slot) -> AVAudioPCMBuffer? { enabled ? Self.render(tone(slot), slot: slot) : nil }
    static func seconds(_ buffer: AVAudioPCMBuffer?) -> Double { buffer.map { Double($0.frameLength) / $0.format.sampleRate } ?? 0 }

    /// Plays through the current audio session, for example while the talk button is used without live radio.
    @discardableResult func play(_ slot: Slot) -> Double { enabled ? play(tone(slot), slot: slot) : 0 }
    @discardableResult func play(_ tone: Tone, slot: Slot) -> Double {
        guard let buffer = Self.render(tone, slot: slot), let data = Self.wave(buffer) else { return 0 }
        player = try? AVAudioPlayer(data: data); player?.volume = WalkieService.shared.loud ? 1 : 0.5; player?.play()
        return Self.seconds(buffer)
    }
    func preview(_ tone: Tone, slot: Slot) {
        if !RadioService.shared.audioActive {
            try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers]); AudioSessionGate.settle(); try? AVAudioSession.sharedInstance().setActive(true)
        }
        play(tone, slot: slot)
    }

    // MARK: Own tones

    nonisolated static func url(_ slot: Slot) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RadioTones", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(slot.rawValue + ".wav")
    }
    /// Keeps at most two seconds, without silence at the start and at an even loudness.
    func adopt(_ source: URL, for slot: Slot) {
        error = nil
        let access = source.startAccessingSecurityScopedResource(); defer { if access { source.stopAccessingSecurityScopedResource() } }
        do {
            guard let buffer = try Self.load(source), let data = Self.wave(buffer) else { throw MediaError.unreadable }
            try data.write(to: Self.url(slot), options: .atomic)
            choose(.custom, for: slot); preview(.custom, slot: slot)
        } catch { self.error = "Dieser Ton lässt sich nicht verwenden. Bitte eine andere Audiodatei wählen." }
    }
    func startRecording(_ slot: Slot) async {
        guard recording == nil, !RadioService.shared.audioActive, !WalkieService.shared.recording else { return }
        guard await AVAudioApplication.requestRecordPermission() else { error = "Bitte erlaube RJ Love in den iPhone-Einstellungen das Mikrofon."; return }
        error = nil; WalkieService.shared.stopPlayback(clearQueue: true)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.defaultToSpeaker]); AudioSessionGate.settle(); try AVAudioSession.sharedInstance().setActive(true)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("tone-" + UUID().uuidString + ".wav")
            let recorder = try AVAudioRecorder(url: file, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
            guard recorder.record() else { throw MediaError.unreadable }
            self.recorder = recorder; recording = slot; Haptics.impact(.medium)
            recordTask = Task { try? await Task.sleep(for: .seconds(Self.maximumSeconds + 0.4)); if !Task.isCancelled { finishRecording() } }
        } catch { self.error = "Die Aufnahme konnte nicht starten."; recording = nil }
    }
    func finishRecording() {
        guard let recorder, let slot = recording else { return }
        recordTask?.cancel(); recorder.stop(); self.recorder = nil; recording = nil
        adopt(recorder.url, for: slot); try? FileManager.default.removeItem(at: recorder.url)
    }

    // MARK: Sound

    nonisolated private static func load(_ url: URL) throws -> AVAudioPCMBuffer? {
        let file = try AVAudioFile(forReading: url), format = file.processingFormat
        let frames = AVAudioFrameCount(min(Double(file.length), format.sampleRate * 8))
        guard frames > 0, let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), let converter = AVAudioConverter(from: format, to: RadioCodec.pcm) else { return nil }
        try file.read(into: input, frameCount: frames)
        guard let output = AVAudioPCMBuffer(pcmFormat: RadioCodec.pcm, frameCapacity: AVAudioFrameCount(Double(frames) * 24_000 / format.sampleRate) + 1024) else { return nil }
        var used = false
        converter.convert(to: output, error: nil) { _, status in
            if used { status.pointee = .endOfStream; return nil }
            used = true; status.pointee = .haveData; return input
        }
        guard let raw = output.floatChannelData?[0], output.frameLength > 0 else { return nil }
        var samples = Array(UnsafeBufferPointer(start: raw, count: Int(output.frameLength)))
        let peak = samples.map(abs).max() ?? 0
        guard peak > 0.005 else { return nil }
        if let first = samples.firstIndex(where: { abs($0) > peak * 0.05 }) { samples.removeFirst(max(0, first - 120)) }
        samples = Array(samples.prefix(Int(maximumSeconds * 24_000)))
        let fade = min(480, samples.count)
        for index in samples.indices {
            samples[index] *= 0.75 / peak
            let left = samples.count - index; if left < fade { samples[index] *= Float(left) / Float(fade) }
        }
        return pcm(samples)
    }
    nonisolated private static func pcm(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: RadioCodec.pcm, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }
    nonisolated static func render(_ tone: Tone, slot: Slot) -> AVAudioPCMBuffer? {
        let rate = 24_000.0
        /// One partial: start and end pitch, begin, length, loudness.
        func beep(_ parts: [(from: Double, to: Double, at: Double, length: Double, gain: Double)], noise: Double = 0) -> AVAudioPCMBuffer? {
            let total = parts.map { $0.at + $0.length }.max() ?? 0
            var samples = [Float](repeating: 0, count: Int(total * rate)), seed: UInt32 = 7
            for part in parts {
                var phase = 0.0; let count = Int(part.length * rate), offset = Int(part.at * rate)
                for index in 0..<count where offset + index < samples.count {
                    let progress = Double(index) / Double(count)
                    phase += 2 * .pi * (part.from + (part.to - part.from) * progress) / rate
                    let envelope = min(1, Double(index) / 90) * min(1, Double(count - index) / 260)
                    samples[offset + index] += Float(sin(phase) * part.gain * envelope)
                }
            }
            if noise > 0 {
                for index in samples.indices {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let envelope = min(1, Double(index) / 60) * min(1, Double(samples.count - index) / 900)
                    samples[index] += Float((Double(seed >> 8) / 8_388_608 - 1) * noise * envelope)
                }
            }
            return pcm(samples)
        }
        switch tone {
        case .off: return nil
        case .custom: return (try? load(url(slot))) ?? nil
        case .click: return beep([(1900, 700, 0, 0.018, 0.5), (900, 420, 0.03, 0.02, 0.35)], noise: 0.05)
        case .roger: return beep([(1050, 1050, 0, 0.09, 0.4), (780, 780, 0.1, 0.11, 0.4)])
        case .chirp: return beep([(1250, 1450, 0, 0.055, 0.38), (1250, 1450, 0.085, 0.055, 0.38)])
        case .static: return beep([(300, 200, 0, 0.16, 0.02)], noise: 0.22)
        case .soft: return beep([(523, 523, 0, 0.2, 0.25), (784, 784, 0.07, 0.24, 0.2)])
        case .heart: return beep([(78, 52, 0, 0.12, 0.6), (150, 90, 0, 0.09, 0.2), (72, 46, 0.19, 0.15, 0.55), (140, 80, 0.19, 0.1, 0.2)])
        case .space: return beep([(2525, 2525, 0, 0.18, 0.32)])
        }
    }
    /// 16-bit WAV in memory, so a tone plays without temporary files.
    nonisolated static func wave(_ buffer: AVAudioPCMBuffer) -> Data? {
        guard let samples = buffer.floatChannelData?[0] else { return nil }
        let count = Int(buffer.frameLength); var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8)); add(UInt32(36 + count * 2)); data.append(Data("WAVEfmt ".utf8)); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(24_000)); add(UInt32(48_000)); add(UInt16(2)); add(UInt16(16)); data.append(Data("data".utf8)); add(UInt32(count * 2))
        for index in 0..<count { add(Int16(max(-1, min(1, samples[index])) * 32_000)) }
        return data
    }
}
