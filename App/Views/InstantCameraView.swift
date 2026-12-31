import AudioToolbox
import AVFoundation
import SwiftUI
import UIKit

/// The front camera for a photo wish. One camera for the whole app, so it can be warm before its screen appears.
final class InstantCamera: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    static let shared = InstantCamera()
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "eu.rjlove.instant-camera", qos: .userInteractive)
    private var device: AVCaptureDevice?
    private var wanted = false, taking = false
    /// Ready to send: turned upright and small enough. Everything slow has already happened away from the screen.
    @Published var photo: Data?
    @Published var error: String?
    @Published var running = false
    /// The shutter falls. The picture itself follows a moment later.
    @Published var snapped = false
    private(set) var poster: Data?

    /// Turned on as soon as a wish is known, not only when its screen is there. Nobody took over: off again.
    @MainActor static func warm() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
        InstantClock.shared.begin(); shared.reset(); shared.run()
        Task { try? await Task.sleep(for: .seconds(6)); if !InstantCameraView.visible { shared.stop() } }
    }
    @MainActor func reset() { photo = nil; error = nil; snapped = false; poster = nil }
    func start() async {
        guard !Task.isCancelled else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            await MainActor.run { self.error = "Die Kamera ist nicht freigegeben. Du kannst den Fotowunsch später beantworten." }; return
        }
        guard !Task.isCancelled else { return }
        run()
    }
    private func run() {
        queue.async {
            self.wanted = true
            do {
                try self.configure()
                if !self.session.isRunning { self.session.startRunning() }
                let live = self.session.isRunning
                DispatchQueue.main.async { InstantClock.shared.note(.live); self.running = live }
            } catch { DispatchQueue.main.async { self.error = error.localizedDescription } }
        }
    }
    private func configure() throws {
        guard session.inputs.isEmpty else { return }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else { throw InstantCameraError.missing }
        let input = try AVCaptureDeviceInput(device: camera)
        session.beginConfiguration(); defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { throw InstantCameraError.missing }
        session.addInput(input); session.addOutput(output); device = camera
        output.maxPhotoQualityPrioritization = .balanced
        if output.isZeroShutterLagSupported { output.isZeroShutterLagEnabled = true }
        if output.isResponsiveCaptureSupported { output.isResponsiveCaptureEnabled = true }
    }
    /// Takes the picture as soon as the exposure has settled, after a third of a second at the latest.
    func capture() {
        queue.async {
            guard self.wanted, self.session.isRunning, !self.taking else { return }
            self.taking = true; let limit = Date.now.addingTimeInterval(0.35)
            Thread.sleep(forTimeInterval: 0.06)
            while self.device?.isAdjustingExposure == true, Date.now < limit { Thread.sleep(forTimeInterval: 0.02) }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            settings.photoQualityPrioritization = .balanced
            // RJ Love clicks itself. Where the sound of the system is required by law, it stays.
            if self.output.isShutterSoundSuppressionSupported { settings.isShutterSoundSuppressionEnabled = true }
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }
    func stop() {
        queue.async {
            self.wanted = false; self.taking = false
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.running = false }
        }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        DispatchQueue.main.async { InstantClock.shared.note(.shutter); self.snapped = true; CameraClick.play() }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let jpeg = photo.fileDataRepresentation().flatMap { MediaPicker.Coordinator.cameraJPEG($0) }
        let small = jpeg.flatMap { MediaPicker.Coordinator.poster($0) }
        queue.async { self.taking = false }
        DispatchQueue.main.async {
            if let error { self.error = error.localizedDescription }
            else if let jpeg { self.poster = small; InstantClock.shared.note(.picture); self.photo = jpeg }
            else { self.error = MediaError.unreadable.localizedDescription }
        }
    }
    #if DEBUG
    @MainActor func pretend(_ data: Data?) { reset(); snapped = true; CameraClick.play(); poster = data; photo = data }
    #endif
}
private enum InstantCameraError: LocalizedError { case missing; var errorDescription: String? { "Die Frontkamera ist gerade nicht verfügbar. Bitte versuch es gleich noch einmal." } }

/// How long the camera really took on this iPhone. Stays on the device and is shown under "Unser BeReal".
@MainActor @Observable final class InstantClock {
    enum Step: String { case live, shutter, picture }
    static let shared = InstantClock()
    @ObservationIgnored private var begun = Date.distantPast
    private(set) var last = UserDefaults.standard.dictionary(forKey: "rjlove.instant-times") as? [String: Double] ?? [:]
    func begin() { if Date.now.timeIntervalSince(begun) > 8 { begun = .now } }
    func note(_ step: Step) {
        let time = Date.now.timeIntervalSince(begun); guard time < 8 else { return }
        if step == .live { last = [:] }
        if last[step.rawValue] == nil { last[step.rawValue] = time }
        if step == .picture { UserDefaults.standard.set(last, forKey: "rjlove.instant-times"); begun = .distantPast }
    }
    var line: String? {
        guard let live = last["live"], let shutter = last["shutter"] else { return nil }
        let text = { (value: Double) in value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "de_DE"))) + " s" }
        return "Zuletzt: Kamera nach \(text(live)), Foto nach \(text(shutter))"
    }
}

/// A real shutter with a little winding wheel behind it. Quiet when the iPhone is muted. Source: rj-camera.txt.
@MainActor enum CameraClick {
    private static let sound: SystemSoundID = {
        var id: SystemSoundID = 0
        if let url = Bundle.main.url(forResource: "rj-camera", withExtension: "caf") { AudioServicesCreateSystemSoundID(url as CFURL, &id) }
        return id
    }()
    static func prepare() { _ = sound }
    static func play() { AudioServicesPlaySystemSound(sound); Haptics.impact(.rigid) }
}

private final class CameraPreviewHost: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
private struct InstantCameraPreview: UIViewRepresentable {
    let camera: InstantCamera
    func makeUIView(context: Context) -> CameraPreviewHost {
        let view = CameraPreviewHost(); view.preview.session = camera.session; view.preview.videoGravity = .resizeAspectFill; return view
    }
    func updateUIView(_ uiView: CameraPreviewHost, context: Context) {}
}

/// Six blades around a hole. `open` 1 shows everything, 0 is closed.
private struct Iris: Shape {
    var open: CGFloat
    var animatableData: CGFloat { get { open } set { open = newValue } }
    func path(in rect: CGRect) -> Path {
        let reach = hypot(rect.width, rect.height) * 0.62, radius = reach * open, turn = (1 - open) * 1.3
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        let corner = { (index: Int, size: CGFloat, extra: CGFloat) -> CGPoint in
            let angle = CGFloat(index) * .pi / 3 + turn + extra; return CGPoint(x: middle.x + cos(angle) * size, y: middle.y + sin(angle) * size)
        }
        var path = Path()
        for index in 0..<6 {
            path.move(to: corner(index, radius, 0)); path.addLine(to: corner(index + 1, radius, 0))
            path.addLine(to: corner(index + 1, reach * 2.2, 0.5)); path.addLine(to: corner(index, reach * 2.2, 0.5)); path.closeSubpath()
        }
        return path
    }
}

struct InstantCameraView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @MainActor static var visible = false
    let request: SharedRecord
    @ObservedObject private var camera = InstantCamera.shared
    @State private var cancelled = false
    @State private var captured = false
    @State private var sending = false
    @State private var capturedAt = Date.now
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var uploadTask: Task<Void, Never>?
    @State private var uploadedAsset: String?
    @State private var error: String?
    @State private var picture: UIImage?
    @State private var iris: CGFloat = 1
    @State private var printed = false
    @State private var developed = false
    @State private var developedAt = Date.distantFuture
    @State private var gone = false
    private var prompt: String { request.payload.title?.isEmpty == false ? request.payload.title! : "Bitte lächeln 🥰" }
    private var partner: String { app.partner?.displayName ?? "dein Lieblingsmensch" }

    var body: some View {
        GeometryReader { space in
            ZStack {
                Color.black
                if camera.photo == nil || !printed { live(space.size) }
                if let picture { Image(uiImage: picture).resizable().scaledToFill().frame(width: space.size.width, height: space.size.height).blur(radius: 40, opaque: true).opacity(developed ? 0.45 : 0).accessibilityHidden(true) }
                if let picture { print(picture, in: space.size) }
                Iris(open: iris).fill(Color(white: 0.09)).overlay { Iris(open: iris).stroke(Color.white.opacity(0.16), lineWidth: 1) }
                    .opacity(iris < 1 ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
            }.frame(width: space.size.width, height: space.size.height).clipped()
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { title }
        .overlay(alignment: .bottom) { controls }
        .environment(\.colorScheme, .dark).statusBarHidden()
        .interactiveDismissDisabled()
        .task {
            CameraClick.prepare()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-instant-camera") {
                captured = true; try? await Task.sleep(for: .seconds(1)); camera.pretend(PreviewFixtures.media().poster); return
            }
            #endif
            app.location.requestPhotoLocation()
            // Camera and question at the same time: whether the wish still stands decides about sending, not about the picture.
            async let ready: Void = camera.start()
            await verify(); await ready
        }
        .onAppear { Self.visible = true; cancelled = false; InstantClock.shared.begin(); if camera.running { advance() } else { camera.reset() } }
        .onChange(of: camera.running) { _, _ in advance() }
        .onChange(of: camera.snapped) { _, value in if value { shut() } }
        .onChange(of: camera.photo) { _, value in if value != nil { camera.stop(); show(); beginUpload() } }
        .onChange(of: phase) { _, value in if value != .active { if camera.photo == nil { camera.stop() } } else { resume() } }
        .onDisappear { Self.visible = false; cancelled = true; uploadTask?.cancel(); camera.stop(); camera.reset() }
    }

    private func live(_ size: CGSize) -> some View {
        InstantCameraPreview(camera: camera).frame(width: size.width, height: size.height)
            .opacity(camera.running ? 1 : 0).animation(.easeOut(duration: 0.15), value: camera.running)
            .overlay { if !camera.running, camera.error == nil, picture == nil { Image(systemName: "camera.aperture").font(.system(size: 64, weight: .thin)).foregroundStyle(.white.opacity(0.5)).symbolEffect(.rotate, isActive: !still) } }
            .accessibilityLabel("Kameravorschau")
    }
    /// The picture comes out on paper, develops and flies off.
    private func print(_ image: UIImage, in size: CGSize) -> some View {
        let width = min(size.width * 0.76, size.height * 0.46)
        return VStack(spacing: 0) {
            Image(uiImage: image).resizable().scaledToFill().frame(width: width - 28, height: (width - 28) * 1.16).clipped()
                .saturation(developed ? 1 : 0.05).contrast(developed ? 1 : 0.45).brightness(developed ? 0 : 0.28).blur(radius: developed ? 0 : 5)
                .overlay { Color(red: 0.80, green: 0.87, blue: 0.86).opacity(developed ? 0 : 0.72) }
                .clipShape(RoundedRectangle(cornerRadius: 4)).padding(.top, 14)
            HStack(spacing: 6) {
                Text(prompt).font(.custom("Noteworthy-Bold", size: 17)).lineLimit(1).minimumScaleFactor(0.6)
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(LovePalette.pink)
            }.foregroundStyle(Color(white: 0.2)).padding(.horizontal, 16).frame(height: 58)
        }
        .frame(width: width).background(Color(red: 0.985, green: 0.975, blue: 0.955), in: RoundedRectangle(cornerRadius: 8, style: .continuous)).compositingGroup()
        .shadow(color: .black.opacity(0.5), radius: 26, y: 16)
        .rotation3DEffect(.degrees(printed || still ? 0 : 32), axis: (x: 1, y: 0, z: 0))
        .rotationEffect(.degrees(still ? 0 : gone ? 14 : printed ? -3 : 0))
        .scaleEffect(gone ? 0.35 : 1)
        .offset(x: gone && !still ? size.width * 0.35 : 0, y: still ? 0 : gone ? -size.height : printed ? 0 : size.height * 0.75)
        .opacity(still && (!printed || gone) ? 0 : 1)
        .accessibilityElement(children: .ignore).accessibilityLabel("Dein Foto").accessibilityIdentifier("instant-picture")
    }
    private var title: some View {
        VStack(spacing: 4) {
            Text(prompt).font(.system(.title2, design: .rounded, weight: .bold)).multilineTextAlignment(.center).accessibilityIdentifier("instant-prompt")
            Text("Für \(partner)").font(.subheadline).foregroundStyle(.white.opacity(0.75))
        }.foregroundStyle(.white).padding(.horizontal, 22).padding(.vertical, 12)
            .glassEffect(.regular.tint(.black.opacity(0.25)), in: RoundedRectangle(cornerRadius: 26, style: .continuous)).padding(.horizontal, 24).padding(.top, 12)
    }
    private var controls: some View {
        VStack(spacing: 12) {
            if let error = error ?? camera.error {
                Text(error).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.center).padding(14).glassEffect(.regular.tint(.orange.opacity(0.3)), in: RoundedRectangle(cornerRadius: 20))
                if camera.photo != nil { Button("Foto erneut senden") { beginUpload() }.buttonStyle(.glassProminent).tint(LovePalette.pink) }
                else { Button("Noch einmal versuchen") { self.error = nil; camera.reset(); captured = false; Task { async let ready: Void = camera.start(); await verify(); await ready } }.buttonStyle(.glassProminent).tint(LovePalette.pink) }
            } else if sending {
                Label(gone ? "Gesendet" : "Wird gesendet …", systemImage: gone ? "checkmark" : "paperplane.fill").font(.subheadline.weight(.semibold)).contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 11).glassEffect(.regular, in: Capsule()).accessibilityIdentifier("instant-sending")
            }
            if !gone {
                Button(role: .cancel) { skip() } label: { Text(sending ? "Doch nicht senden" : "Jetzt nicht").font(.body.weight(.medium)).padding(.horizontal, 10).padding(.vertical, 4) }
                    .buttonStyle(.glass).tint(.white)
            }
            Text("Das Foto entsteht und geht sofort. Unter „Unser BeReal“ kannst du es zurückrufen.").font(.caption2).foregroundStyle(.white.opacity(0.6)).multilineTextAlignment(.center)
        }.padding(.horizontal, 28).padding(.bottom, 18)
    }

    private func shut() {
        guard !still else { return }
        withAnimation(.easeIn(duration: 0.09)) { iris = 0 } completion: { withAnimation(.easeOut(duration: 0.24)) { iris = 1 } }
    }
    private func show() {
        guard let data = camera.photo else { return }
        picture = UIImage(data: data)?.preparingForDisplay() ?? UIImage(data: data); developedAt = Date.now.addingTimeInterval(still ? 0.6 : 1.3)
        withAnimation(still ? .easeIn(duration: 0.2) : .spring(duration: 0.55, bounce: 0.22).delay(0.05)) { printed = true }
        withAnimation(.easeInOut(duration: still ? 0.3 : 1.05).delay(0.2)) { developed = true }
    }
    private func verify() async {
        do {
            let state = try await app.refreshPhotoRequests()
            if !cancelled, !state.incoming.contains(where: { $0.id == request.id }), !gone, !app.records.contains(where: { $0.payload.requestID == request.id }) { cancelled = true; uploadTask?.cancel(); camera.stop(); dismiss() }
        } catch { if camera.photo == nil, camera.error == nil, !camera.running { self.error = "Fotowunsch konnte nicht geprüft werden: " + error.localizedDescription } }
    }
    private func advance() {
        guard !cancelled, UIApplication.shared.applicationState == .active, camera.running, camera.photo == nil, !captured else { return }
        captured = true; capturedAt = .now
        if let coordinate = app.location.freshPhotoCoordinate { latitude = coordinate.latitude; longitude = coordinate.longitude }
        camera.capture()
    }
    private func resume() {
        guard !cancelled else { return }
        if camera.photo != nil { beginUpload() }
        else if !camera.running { captured = false; Task { await camera.start(); advance() } }
        else { advance() }
    }
    private func skip() {
        cancelled = true
        UserDefaults.standard.set(Date.now, forKey: "rjlove.photo-skip." + request.id)
        uploadTask?.cancel(); camera.stop(); dismiss()
    }
    private func beginUpload() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview-instant-camera") { sending = true; Task { try? await Task.sleep(for: .seconds(2.6)); await fly() }; return }
        #endif
        guard !cancelled, !sending, UIApplication.shared.applicationState == .active, let data = camera.photo else { return }
        sending = true; error = nil
        let poster = camera.poster
        uploadTask = Task {
            do {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                try data.write(to: file, options: .completeFileProtection)
                defer { try? FileManager.default.removeItem(at: file) }
                if uploadedAsset == nil {
                    uploadedAsset = try await MediaTransfer.shared.upload(SelectedMedia(files: [file], mimeTypes: ["image/jpeg"], kind: "image", capturedAt: capturedAt, poster: poster), api: app.api).first
                }
                try Task.checkCancellation()
                guard !cancelled, let id = uploadedAsset else { sending = false; return }
                let photo = try await app.api.replyToPhotoRequest(id: request.id, assetID: id, caption: prompt, poster: poster, capturedAt: capturedAt, latitude: latitude, longitude: longitude)
                await fly()
                app.receiveInstantPhoto(photo, requestID: request.id)
                dismiss()
            } catch { sending = false; if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    /// Never before the picture has developed: everybody should see what is on its way.
    private func fly() async {
        let wait = developedAt.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(min(wait, 2))) }
        Haptics.success()
        withAnimation(still ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.1)) { gone = true }
        try? await Task.sleep(for: .milliseconds(still ? 250 : 430))
    }
}
