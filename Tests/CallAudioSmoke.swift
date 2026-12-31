import AVFoundation
// Opus there and back, letters in the wrong order, lost ones and the waiting time. Run by GitHub as well.
@main struct CallAudioSmoke {
    static func main() {
        let coder = AVAudioConverter(from: CallCodec.pcm, to: CallCodec.opus)!, decoder = AVAudioConverter(from: CallCodec.opus, to: CallCodec.pcm)!
        coder.bitRate = 32_000
        var letter = Data(), bytes = 0, at = 0
        for number in 1...50 {
            let sound = AVAudioPCMBuffer(pcmFormat: CallCodec.pcm, frameCapacity: 960)!; sound.frameLength = 960
            for index in 0..<960 { sound.floatChannelData![0][index] = Float(sin(Double(at) * 440 * 2 * .pi / 48_000)) * 0.5; at += 1 }
            let data = CallCodec.encode(sound, coder)!; bytes += data.count; letter.append(CallCodec.pack(UInt32(number), data))
        }
        let pieces = CallCodec.unpack(letter); precondition(pieces.count == 50 && pieces[9].0 == 10); precondition(bytes < 8_000, "\(bytes) Bytes je Sekunde")
        var loud: Float = 0; for piece in pieces { let back = CallCodec.decode(piece.1, decoder)!; for index in 0..<Int(back.frameLength) { loud = max(loud, abs(back.floatChannelData![0][index])) } }
        precondition(loud > 0.35 && loud < 0.8, "Lautstärke \(loud)")
        precondition(CallCodec.unpack(letter.dropLast(3)).count == 49 && CallCodec.unpack(Data([1, 2])).isEmpty)
        var jitter = CallJitter(), said: [UInt8] = [], gaps = 0
        func hear(_ steps: Int) { for _ in 0..<steps { switch jitter.step() { case .play(let d): said.append(d[0]); case .gap: gaps += 1; case .wait: break } } }
        for number in [2, 1, 4, 3, 5] { jitter.add(UInt32(number), Data([UInt8(number)])) }
        hear(5); precondition(said == [1, 2, 3, 4, 5]); jitter.add(3, Data([3])); for number in [6, 8, 9] { jitter.add(UInt32(number), Data([UInt8(number)])) }
        hear(4); precondition(said == [1, 2, 3, 4, 5, 6, 8, 9] && gaps == 1)
        let before = jitter.goal; hear(1); precondition(jitter.goal == before + 2)
        for number in 20...80 { jitter.add(UInt32(number), Data([UInt8(number)])) }; hear(1); precondition(said.last! > 60, "Rückstand wird nicht aufgeholt")
        var drift = CallJitter(), sent: UInt32 = 0; for step in 0..<6_000 { sent += 1; drift.add(sent, Data([1])); if step % 200 == 199 { sent += 1; drift.add(sent, Data([1])) }; _ = drift.step() }
        precondition(drift.waiting.count <= drift.goal + 3, "Verzögerung wächst: \(drift.waiting.count)")
        let ring = CallRing(size: 4); var out = [Float](repeating: 0, count: 4); ring.write([1, 2, 3, 4, 5], 4); ring.write([6], 1); precondition(ring.read(&out, 4) == 4 && out == [2, 3, 4, 6] && ring.count == 0)
        print("Anrufton: \(bytes * 8 / 1000) kbit/s, alles in Ordnung")
    }
}
