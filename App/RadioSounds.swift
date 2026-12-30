import AVFoundation
import Foundation

/// Little sounds that go over the radio without speaking.
enum RadioSound: String, CaseIterable, Identifiable {
    case fart, longFart, kiss, heart, boing, horn, trombone, laser, doorbell, drum
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fart: "Pups"; case .longFart: "Langer Pups"; case .kiss: "Küsschen"; case .heart: "Herzklopfen"; case .boing: "Boing"
        case .horn: "Tröte"; case .trombone: "Oh nein"; case .laser: "Laser"; case .doorbell: "Ding-Dong"; case .drum: "Ba-dum-tss"
        }
    }
    var emoji: String {
        switch self {
        case .fart: "💨"; case .longFart: "🌪️"; case .kiss: "💋"; case .heart: "💓"; case .boing: "🤸"
        case .horn: "📯"; case .trombone: "🎺"; case .laser: "🛸"; case .doorbell: "🔔"; case .drum: "🥁"
        }
    }
    private var length: Double {
        switch self {
        case .fart: 0.9; case .longFart: 2.4; case .kiss: 0.7; case .heart: 2.6; case .boing: 1.0
        case .horn: 1.4; case .trombone: 2.6; case .laser: 1.1; case .doorbell: 1.8; case .drum: 1.3
        }
    }
    func render() -> AVAudioPCMBuffer? {
        let rate = 24_000.0, count = Int(length * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: RadioCodec.pcm, frameCapacity: AVAudioFrameCount(count)), let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        var seed: UInt64 = 88172645463325252, phase = 0.0, low = 0.0
        func noise() -> Double { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Double(seed % 20_001) / 10_000 - 1 }
        func hit(_ t: Double, _ at: Double, _ decay: Double) -> Double { t < at ? 0 : exp(-(t - at) * decay) }
        for index in 0..<count {
            let t = Double(index) / rate, part = t / length
            var value = 0.0
            func saw(_ hertz: Double) -> Double { phase += hertz / rate; phase -= floor(phase); return phase * 2 - 1 }
            switch self {
            case .fart, .longFart:
                // A flapping low buzz with a little air in it.
                let wobble = sin(t * 2 * .pi * (self == .fart ? 7 : 4.3)) * 18 + sin(t * 2 * .pi * 17) * 9
                let raw = saw((self == .fart ? 118 : 88) + wobble - part * (self == .fart ? 45 : 22) + (self == .longFart && part > 0.8 ? (part - 0.8) * 420 : 0))
                let flutter = 0.55 + 0.45 * sin(t * 2 * .pi * (31 + 9 * sin(t * 5)))
                low += (raw * flutter + noise() * 0.35 - low) * 0.32
                value = low * 1.5 * min(1, t * 40) * min(1, (1 - part) * 9)
            case .kiss:
                low += (noise() - low) * (0.2 + part * 0.6)
                value = low * hit(t, 0.12, 26) * 1.3 + sin(2 * .pi * (900 + 2600 * t) * t) * hit(t, 0.14, 34) * 0.55
            case .heart:
                let beat = t.truncatingRemainder(dividingBy: 0.86)
                value = sin(2 * .pi * 56 * beat) * hit(beat, 0, 14) + sin(2 * .pi * 48 * (beat - 0.24)) * hit(beat, 0.24, 12) * 0.8
                value *= 1.4
            case .boing: value = sin(2 * .pi * (180 * t + 14 * sin(2 * .pi * 11 * t) * exp(-t * 2))) * exp(-t * 3)
            case .horn: value = (saw(311) * 0.6 + sin(2 * .pi * 466 * t) * 0.35) * min(1, t * 30) * min(1, (1 - part) * 12)
            case .trombone:
                let step = min(3, Int(t / 0.5)), start = Double(step) * 0.5, tone = [233.1, 220.0, 207.7, 196.0][step]
                let bend = step == 3 ? sin(2 * .pi * 5.5 * t) * 5 - (t - start) * 14 : 0
                low += (saw(tone + bend) - low) * 0.3
                value = low * min(1, (t - start) * 40) * (step < 3 ? min(1, (start + 0.47 - t) * 30) : min(1, (length - t) * 3))
            case .laser: value = sin(2 * .pi * (1500 * t - 620 * t * t + 12 * sin(2 * .pi * 24 * t))) * min(1, (1 - part) * 5) * 0.7
            case .doorbell:
                func bell(_ hertz: Double, _ at: Double) -> Double { let x = t - at; return x < 0 ? 0 : (sin(2 * .pi * hertz * x) + 0.4 * sin(2 * .pi * hertz * 2.01 * x)) * exp(-x * 3.2) }
                value = (bell(659.3, 0) + bell(523.3, 0.55)) * 0.55
            case .drum:
                func thump(_ at: Double) -> Double { let x = t - at; return x < 0 ? 0 : sin(2 * .pi * (150 * x - 90 * x * x)) * exp(-x * 13) }
                value = thump(0) + thump(0.2) + noise() * hit(t, 0.48, 5) * 0.4
            }
            out[index] = Float(max(-0.95, min(0.95, value * 0.8)))
        }
        return buffer
    }
    /// A file in the voice format, at most two minutes.
    static func load(_ url: URL) throws -> AVAudioPCMBuffer {
        let file = try AVAudioFile(forReading: url), format = file.processingFormat
        let frames = AVAudioFrameCount(min(Double(file.length), format.sampleRate * 119))
        guard frames > 0, let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let converter = AVAudioConverter(from: format, to: RadioCodec.pcm) else { throw MediaError.unreadable }
        try file.read(into: input, frameCount: frames)
        guard let output = RadioCodec.resample(input, with: converter), let samples = output.floatChannelData?[0] else { throw MediaError.unreadable }
        var loudest: Float = 0.0001
        for index in 0..<Int(output.frameLength) { loudest = max(loudest, abs(samples[index])) }
        let gain = min(12, 0.95 / loudest)  // many of these recordings are rather quiet
        for index in 0..<Int(output.frameLength) { samples[index] *= gain }
        return output
    }
    static func save(_ buffer: AVAudioPCMBuffer) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("radio-sound-" + UUID().uuidString + ".m4a")
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24_000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000])
        try file.write(from: buffer)
        return url
    }
}
