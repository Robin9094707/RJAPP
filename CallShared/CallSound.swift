import AVFoundation
import os

/// Numbers waiting between the thread of the sound hardware and everybody else. Fixed memory, nothing is allocated while talking.
final class CallRing: @unchecked Sendable {
    private let memory: UnsafeMutablePointer<Float>, size: Int
    private var head = 0, filled = 0
    private let lock = OSAllocatedUnfairLock()
    init(size: Int) { self.size = size; memory = .allocate(capacity: size); memory.initialize(repeating: 0, count: size) }
    deinit { memory.deallocate() }
    var count: Int { lock.withLockUnchecked { filled } }
    /// The oldest sound makes room when nobody fetched it.
    func write(_ source: UnsafePointer<Float>, _ amount: Int) {
        lock.withLockUnchecked {
            for index in 0..<min(amount, size) { memory[(head + filled) % size] = source[index]; if filled < size { filled += 1 } else { head = (head + 1) % size } }
        }
    }
    @discardableResult func read(_ target: UnsafeMutablePointer<Float>, _ amount: Int) -> Int {
        lock.withLockUnchecked {
            let ready = min(amount, filled)
            for index in 0..<ready { target[index] = memory[(head + index) % size] }
            head = (head + ready) % size; filled -= ready; return ready
        }
    }
    func clear() { lock.withLockUnchecked { head = 0; filled = 0 } }
}

/// Puts what arrives back in order and hands it out evenly. Waits longer when the net is restless and less when it is calm.
struct CallJitter {
    enum Step: Equatable { case wait, play(Data), gap }
    private(set) var waiting: [UInt32: Data] = [:]
    private(set) var next: UInt32?
    /// How many pieces of 20 ms are kept back.
    private(set) var goal = 5
    private var calm = 0, running = false
    /// The fewest pieces waiting lately, and how long that was watched.
    private var fewest = Int.max, watched = 0
    static let most = 25
    mutating func add(_ number: UInt32, _ data: Data) {
        if let next, number < next, next - number < 5_000 { return }
        waiting[number] = data
    }
    /// Once every 20 ms.
    mutating func step() -> Step {
        guard let first = waiting.keys.min() else { if running { running = false; goal = min(Self.most, goal + 2); calm = 0 }; return .wait }
        if !running { guard waiting.count >= goal else { return .wait }; running = true; next = first }
        let wanted = next ?? first
        // Too much piled up after a hiccup: skip ahead, so nobody talks past the other.
        if waiting.count > goal + 12 { waiting.keys.sorted().prefix(waiting.count - goal).forEach { waiting[$0] = nil }; next = waiting.keys.min(); return step() }
        // Two devices never count exactly alike. What always lies there unused is only delay, so one piece goes every two seconds.
        fewest = min(fewest, waiting.count); watched += 1
        if watched >= 100 { let spare = fewest > goal; fewest = .max; watched = 0; if spare { waiting[wanted] = nil; next = wanted &+ 1; return step() } }
        next = wanted &+ 1; calm += 1
        if calm > 500, goal > 4 { goal -= 1; calm = 0 }
        if let data = waiting.removeValue(forKey: wanted) { return .play(data) }
        if let nearest = waiting.keys.min(), nearest > wanted + 15 { next = nearest }
        return .gap
    }
}

enum CallCodec {
    static let rate = 48_000.0, frame = 960
    static let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
    static let opus: AVAudioFormat = {
        var description = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: UInt32(frame), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &description)!
    }()
    /// Number, length, sound. Several of them make one letter.
    static func pack(_ number: UInt32, _ data: Data) -> Data {
        var value = Data(); withUnsafeBytes(of: number.bigEndian) { value.append(contentsOf: $0) }; withUnsafeBytes(of: UInt16(data.count).bigEndian) { value.append(contentsOf: $0) }; value.append(data); return value
    }
    static func unpack(_ data: Data) -> [(UInt32, Data)] {
        var result: [(UInt32, Data)] = [], at = data.startIndex
        while at + 6 <= data.endIndex {
            let number = data[at..<at + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }, size = Int(data[at + 4]) << 8 | Int(data[at + 5]); at += 6
            guard size > 0, at + size <= data.endIndex else { break }
            result.append((number, data.subdata(in: at..<at + size))); at += size
        }
        return result
    }
    static func encode(_ sound: AVAudioPCMBuffer, _ coder: AVAudioConverter) -> Data? {
        let output = AVAudioCompressedBuffer(format: opus, packetCapacity: 1, maximumPacketSize: max(1, coder.maximumOutputPacketSize)); var used = false
        coder.convert(to: output, error: nil) { _, state in if used { state.pointee = .noDataNow; return nil }; used = true; state.pointee = .haveData; return sound }
        guard output.packetCount > 0, let packet = output.packetDescriptions?[0], packet.mDataByteSize > 0 else { return nil }
        return Data(bytes: output.data + Int(packet.mStartOffset), count: Int(packet.mDataByteSize))
    }
    static func decode(_ data: Data, _ decoder: AVAudioConverter) -> AVAudioPCMBuffer? {
        let input = AVAudioCompressedBuffer(format: opus, packetCapacity: 1, maximumPacketSize: data.count)
        data.withUnsafeBytes { input.data.copyMemory(from: $0.baseAddress!, byteCount: data.count) }
        input.byteLength = UInt32(data.count); input.packetCount = 1
        input.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(data.count))
        guard let output = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(frame * 2)) else { return nil }
        var used = false
        decoder.convert(to: output, error: nil) { _, state in if used { state.pointee = .noDataNow; return nil }; used = true; state.pointee = .haveData; return input }
        return output.frameLength > 0 ? output : nil
    }
}
