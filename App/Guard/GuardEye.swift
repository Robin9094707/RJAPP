import AVFoundation
import Observation
import os
import Vision

/// Watches through the front camera whether exactly one person is looking. Every picture is judged in memory and thrown away at once:
/// nothing here writes a file, keeps a picture or talks to the server.
@MainActor @Observable final class GuardEye {
    enum Sight: Equatable { case starting, clear, nobody, several, device, blind, far, flat, denied, unavailable }
    private(set) var sight: Sight = .starting
    var clear: Bool { sight == .clear }
    @ObservationIgnored private var watcher: GuardWatcher?
    @ObservationIgnored private var watchdog: Task<Void, Never>?

    func start() async {
        guard watcher == nil else { return }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--lab-guard-clear") { sight = .clear; return }
        #endif
        guard await AVCaptureDevice.requestAccess(for: .video) else { sight = .denied; return }
        let fresh = GuardWatcher(); watcher = fresh
        fresh.told = { [weak self] value in Task { @MainActor in guard let self, self.watcher === fresh else { return }; if self.sight != value { self.sight = value } } }
        guard await fresh.open() else { sight = .unavailable; watcher = nil; return }
        // A camera that delivers nothing (covered by the system, taken by another app) must never leave the picture standing.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100)); guard !Task.isCancelled, let self, let watcher = self.watcher else { return }
                if watcher.age > 0.45, self.sight == .clear { watcher.doubt(); self.sight = .blind }
            }
        }
    }
    func stop() { watchdog?.cancel(); watchdog = nil; watcher?.close(); watcher = nil; sight = .starting }
}

/// What counts as "one person and nothing else", apart from the camera so it can be tested.
struct GuardJudge {
    /// This many good looks in a row until it opens. A single bad one closes it.
    static let needed = 5
    private(set) var good = 0
    mutating func reset() { good = 0 }
    /// `depth`: what the Face ID camera says about the one face; nil only on an iPhone that has none.
    /// `faces`: width of each face as a share of the picture. `people`: bodies or heads without a visible face count as well.
    mutating func judge(faces: [Double], people: Int, device: Bool, dark: Bool, depth: GuardDepth.Face? = nil) -> GuardEye.Sight {
        let seen: GuardEye.Sight = dark ? .blind : device ? .device : faces.count > 1 || people > 1 ? .several : faces.isEmpty || faces[0] < 0.1 ? .nobody : depth == .far ? .far : depth == .flat || depth == .unsure ? .flat : .clear
        if seen != .clear { good = 0; return seen }
        good += 1; return good >= Self.needed ? .clear : .starting
    }
}

final class GuardWatcher: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureDepthDataOutputDelegate, @unchecked Sendable {
    nonisolated(unsafe) var told: ((GuardEye.Sight) -> Void)?
    private let session = AVCaptureSession(), queue = DispatchQueue(label: "rjlove.guard-eye", qos: .userInitiated)
    private let lock = OSAllocatedUnfairLock()
    private var last = Date.distantPast, judge = GuardJudge(), count = 0, device = 0, people = 0, doubts = 0
    /// With Face ID every picture needs its measured distances. Without them it stays shut.
    private var deep = false, depth: (map: GuardDepth, at: Date)?
    var age: Double { lock.withLockUnchecked { Date.now.timeIntervalSince(last) } }

    func open() async -> Bool {
        await withCheckedContinuation { done in
            queue.async { [self] in
                guard let camera = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front) ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front), let input = try? AVCaptureDeviceInput(device: camera) else { done.resume(returning: false); return }
                session.beginConfiguration(); session.sessionPreset = .vga640x480; session.automaticallyConfiguresApplicationAudioSession = false
                let output = AVCaptureVideoDataOutput(); output.alwaysDiscardsLateVideoFrames = true; output.setSampleBufferDelegate(self, queue: queue)
                guard session.canAddInput(input), session.canAddOutput(output) else { session.commitConfiguration(); done.resume(returning: false); return }
                session.addInput(input); session.addOutput(output)
                let ruler = AVCaptureDepthDataOutput(); deep = camera.deviceType == .builtInTrueDepthCamera
                if deep {
                    // Nothing is smoothed or filled in: a guessed distance must not pass for a measured one.
                    ruler.isFilteringEnabled = false; ruler.alwaysDiscardsLateDepthData = true; ruler.setDelegate(self, callbackQueue: queue)
                    guard session.canAddOutput(ruler) else { session.commitConfiguration(); done.resume(returning: false); return }
                    session.addOutput(ruler); ruler.connection(with: .depthData)?.isEnabled = true
                }
                session.commitConfiguration()
                if (try? camera.lockForConfiguration()) != nil {
                    let kinds = [kCVPixelFormatType_DepthFloat32, kCVPixelFormatType_DepthFloat16]
                    if deep, let best = camera.activeFormat.supportedDepthDataFormats.filter({ kinds.contains(CMFormatDescriptionGetMediaSubType($0.formatDescription)) }).max(by: { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width }) { camera.activeDepthDataFormat = best }
                    camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 15); camera.unlockForConfiguration() }
                session.startRunning(); done.resume(returning: session.isRunning)
            }
        }
    }
    func close() { told = nil; queue.async { [self] in session.stopRunning(); session.inputs.forEach(session.removeInput); session.outputs.forEach(session.removeOutput) } }
    func depthDataOutput(_ output: AVCaptureDepthDataOutput, didOutput data: AVDepthData, timestamp: CMTime, connection: AVCaptureConnection) {
        // Upright and mirrored like the picture, so both speak about the same place.
        let map = data.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32).applyingExifOrientation(.leftMirrored).depthDataMap
        CVPixelBufferLockBaseAddress(map, .readOnly); defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return }
        let wide = CVPixelBufferGetWidth(map), high = CVPixelBufferGetHeight(map), row = CVPixelBufferGetBytesPerRow(map)
        // Every second point is plenty and keeps the iPhone cool.
        let step = wide > 300 ? 2 : 1; var metres: [Float] = []; metres.reserveCapacity(wide / step * (high / step))
        for y in 0..<high / step { let line = (base + y * step * row).assumingMemoryBound(to: Float.self); for x in 0..<wide / step { metres.append(line[x * step]) } }
        depth = (GuardDepth(wide: wide / step, high: high / step, metres: metres), .now)
    }
    /// Vision counts from the bottom, the distances from the top.
    private static func area(_ box: CGRect) -> GuardDepth.Area { .init(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
    func doubt() { queue.async { [self] in judge.reset() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = CMSampleBufferGetImageBuffer(sample) else { return }
        lock.withLockUnchecked { last = .now }; count += 1
        let faces = VNDetectFaceRectanglesRequest(), handler = VNImageRequestHandler(cvPixelBuffer: picture, orientation: .leftMirrored)
        var asked: [VNRequest] = [faces]
        // Faces in every picture, the slower questions in turns.
        let things = VNClassifyImageRequest(), bodies = VNDetectHumanRectanglesRequest(); bodies.upperBodyOnly = true
        if count % 3 == 1 { asked.append(things) } else if count % 3 == 2 { asked.append(bodies) }
        let boards = VNDetectRectanglesRequest(); boards.maximumObservations = 6; boards.minimumSize = 0.12; boards.minimumAspectRatio = 0.3; boards.minimumConfidence = 0.6; if deep, count % 3 == 0 { asked.append(boards) }
        do { try handler.perform(asked) } catch { judge.reset(); told?(.blind); return }
        if count % 3 == 1 {
            let found = (things.results ?? []).contains { ["phone", "camera"].contains($0.identifier) && $0.confidence > 0.3 }
            // Seen once, it stays suspicious for a moment: a hand that moves blurs the picture.
            device = found ? 3 : max(0, device - 1)
        }
        if count % 3 == 2 { people = (bodies.results ?? []).filter { $0.confidence > 0.6 && $0.boundingBox.width > 0.12 }.count }
        let sure = (faces.results ?? []).filter { $0.confidence > 0.5 }, widths = sure.map { Double($0.boundingBox.width) }
        var found: GuardDepth.Face?
        if deep {
            found = .unsure
            if let depth, Date.now.timeIntervalSince(depth.at) < 0.3 {
                if let face = sure.first.map({ Self.area($0.boundingBox) }) { found = depth.map.judge(face); if depth.map.blocked(before: face) { device = max(device, 2) } }
                if count % 3 == 0, (boards.results ?? []).contains(where: { depth.map.board(Self.area($0.boundingBox)) }) { device = 3 }
            }
            // One unclear measurement is normal, like a strand of hair. A second one in a row closes it.
            if found == .unsure { doubts += 1; if doubts < 2, judge.good >= GuardJudge.needed { found = .real } } else { doubts = 0 }
        }
        told?(judge.judge(faces: widths, people: people, device: device > 0, dark: Self.dark(picture), depth: found))
    }
    /// A finger on the lens gives an even, nearly black picture.
    private static func dark(_ picture: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(picture, .readOnly); defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        guard CVPixelBufferGetPlaneCount(picture) > 0, let base = CVPixelBufferGetBaseAddressOfPlane(picture, 0)?.assumingMemoryBound(to: UInt8.self) else { return false }
        let wide = CVPixelBufferGetWidthOfPlane(picture, 0), high = CVPixelBufferGetHeightOfPlane(picture, 0), row = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        var sum = 0, amount = 0
        for y in stride(from: 0, to: high, by: 24) { for x in stride(from: 0, to: wide, by: 24) { sum += Int(base[y * row + x]); amount += 1 } }
        return amount > 0 && sum / amount < 18
    }
}
