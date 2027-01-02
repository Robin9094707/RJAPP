import SwiftUI

/// The small line at the edge, the glass bar behind it and the camera window. Everything is gone when nobody is home.
struct HomeLayer: View {
    @State private var center = HomeShareCenter.shared
    @Environment(AppState.self) private var app
    @State private var keyboard = false
    private var stripVisible: Bool { center.stripReady && !center.panel && !keyboard && app.path.isEmpty }
    var body: some View {
        ZStack {
            if stripVisible {
                HomeStripHandle().transition(.move(edge: center.left ? .leading : .trailing).combined(with: .opacity))
            }
            if center.panel {
                Color.black.opacity(0.14).ignoresSafeArea().contentShape(Rectangle()).onTapGesture { close() }.transition(.opacity).accessibilityHidden(true)
                HomePanel(close: close).transition(.move(edge: center.left ? .leading : .trailing).combined(with: .opacity))
            }
            if let device = center.floating { HomeFloat(device: device).id(device.id).transition(.scale(scale: 0.7).combined(with: .opacity)) }
            if center.stripNote { hidden.transition(.move(edge: .bottom).combined(with: .opacity)) }
            if let note = center.note { Text(note).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 18).padding(.vertical, 12).glassEffect(.regular, in: Capsule()).padding(.horizontal, 24).frame(maxHeight: .infinity, alignment: .top).padding(.top, 120).transition(.opacity) }
        }
        .animation(.spring(duration: 0.35), value: stripVisible)
        .ignoresSafeArea(.keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in keyboard = false }
        .onChange(of: app.stackVersion) { _, _ in if center.panel { close() } }
    }
    private func close() { withAnimation(.spring(duration: 0.35)) { center.panel = false } }
    private var hidden: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Seitenleiste ausgeblendet").font(.subheadline.weight(.semibold))
            Text("Wieder einschalten: Mein Profil, Zuhause & Seitenleiste.").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Rückgängig") { withAnimation(.spring(duration: 0.35)) { center.showStrip(true) } }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("home-strip-undo")
        }
        .padding(18).frame(maxWidth: 340, alignment: .leading).background(Color(uiColor: .systemBackground).opacity(0.6), in: RoundedRectangle(cornerRadius: 24, style: .continuous)).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 20).padding(.bottom, 96).frame(maxHeight: .infinity, alignment: .bottom)
    }
}

/// Only a few points wide, so that reading, scrolling and writing never meet it by accident.
private struct HomeStripHandle: View {
    @State private var center = HomeShareCenter.shared
    @State private var pull: CGFloat = 0
    @State private var held = false
    var body: some View {
        GeometryReader { room in
            let top = 96.0, free = max(1, room.size.height - top - 150 - 76)
            Capsule().fill(Color.primary.opacity(0.28)).overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                .frame(width: 4.5 + min(5, pull / 6), height: held ? 66 : 54)
                .frame(width: 16, height: 76, alignment: center.left ? .leading : .trailing)
                .padding(center.left ? .leading : .trailing, 2.5)
                .contentShape(Rectangle())
                .onTapGesture { open() }
                .onLongPressGesture(minimumDuration: 0.6) { center.hideByHolding() } onPressingChanged: { on in withAnimation(.spring(duration: 0.3)) { held = on } }
                .simultaneousGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global).onChanged { move in
                    let inward = center.left ? move.translation.width : -move.translation.width
                    pull = max(0, inward); if inward > 26, !center.panel { open() }
                }.onEnded { _ in withAnimation(.spring(duration: 0.3)) { pull = 0 } })
                .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel("Zuhause von \(center.name)").accessibilityHint("Öffnet Kamera und Geräte")
                .accessibilityAction(named: "Seitenleiste ausblenden") { center.hideByHolding() }.accessibilityAction { open() }.accessibilityIdentifier("home-strip")
                .position(x: center.left ? 9 : room.size.width - 9, y: top + 38 + free * center.height)
        }
    }
    private func open() { Haptics.selection(); withAnimation(.spring(duration: 0.4, bounce: 0.18)) { center.panel = true } }
}

/// Camera first, then what matters most.
private struct HomePanel: View {
    let close: () -> Void
    @State private var center = HomeShareCenter.shared
    @Environment(AppState.self) private var app
    @State private var tall: CGFloat = 320
    @State private var slide: CGFloat = 0
    @State private var cameraID = ""
    private var all: [HomeDevice] { center.shown(center.theirs) }
    private var cameras: [HomeDevice] { all.filter(\.camera) }
    /// The order of Apple Home stays within the same rank.
    private var devices: [HomeDevice] {
        let list: [HomeDevice] = all.filter { !$0.controls.isEmpty && !$0.camera }
        var order: [(rank: Int, place: Int, device: HomeDevice)] = []
        for (place, device) in list.enumerated() { order.append((rank: device.rank, place: place, device: device)) }
        order.sort { a, b in a.rank == b.rank ? a.place < b.place : a.rank < b.rank }
        return order.prefix(6).map { $0.device }
    }
    var body: some View {
        GeometryReader { room in
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(spacing: 14) {
                        if let camera = cameras.first(where: { $0.id == cameraID }) ?? cameras.first {
                            if cameras.count > 1 { Picker("Kamera", selection: Binding(get: { camera.id }, set: { cameraID = $0 })) { ForEach(cameras) { Text($0.name).tag($0.id) } }.pickerStyle(.menu) }
                            HomeCameraTile(device: camera, autoplay: true).id(camera.id)
                        }
                        HomeDeviceGrid(devices: devices)
                        Button { close(); if let id = center.theirs?.id { HomeKitDashboard.shared.selectedID = id }; app.open(.homeKit) } label: { Label("Alle Geräte", systemImage: "square.grid.2x2").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 32) }.buttonStyle(.glass).accessibilityIdentifier("home-all")
                    }
                    .padding(.horizontal, 14).padding(.bottom, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
                .frame(height: min(tall, max(160, room.size.height - 190))).scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            }
            .frame(width: min(330, room.size.width - 40))
            .background(Color(uiColor: .systemBackground).opacity(0.72), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 32, style: .continuous)).clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 24, y: 8)
            .offset(x: slide)
            .simultaneousGesture(DragGesture(minimumDistance: 18).onChanged { move in
                let out = center.left ? -move.translation.width : move.translation.width
                if out > abs(move.translation.height) { slide = center.left ? -out : out }
            }.onEnded { move in
                let out = center.left ? -move.translation.width : move.translation.width
                if out > 70, out > abs(move.translation.height) { close() } else { withAnimation(.spring(duration: 0.3)) { slide = 0 } }
            })
            .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: center.left ? .leading : .trailing)
        }
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape) { close() }.accessibilityIdentifier("home-panel")
    }
    private var header: some View {
        HStack(spacing: 11) {
            PartnerAvatar(name: center.name, size: 36)
            VStack(alignment: .leading, spacing: 1) { Text("Bei \(center.name)").font(.headline).lineLimit(1); HomePresenceDot() }
            Spacer(minLength: 4)
            Button { close(); app.open(.setting(.home)) } label: { Image(systemName: "slider.horizontal.3").font(.body.weight(.medium)).frame(width: 40, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Zuhause & Seitenleiste")
            Button { close() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 40, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Zuklappen").accessibilityIdentifier("home-close")
        }.padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 10)
    }
}

/// The camera stays while you write. iOS gives the picture of a HomeKit camera to no window outside the app, so it lives inside RJ Love.
private struct HomeFloat: View {
    let device: HomeDevice
    @State private var center = HomeShareCenter.shared
    @Environment(\.scenePhase) private var phase
    @State private var corner = UnitPoint.topTrailing
    @State private var move = CGSize.zero
    @State private var fullscreen = false
    private var feed: HomeCameraFeed { HomeCameraSessions.shared.feed(device) }
    var body: some View {
        GeometryReader { room in
            let size = CGSize(width: min(212, room.size.width * 0.54), height: min(212, room.size.width * 0.54) * 9 / 16)
            let spot = place(corner, room.size, size)
            HomeCameraPicture(feed: feed)
                .overlay { if let error = feed.error, !feed.live { Button { feed.start() } label: { VStack(spacing: 5) { Image(systemName: "arrow.clockwise"); Text(error).font(.caption2).multilineTextAlignment(.center).lineLimit(4) }.foregroundStyle(.white).padding(.horizontal, 26).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.55)) }.buttonStyle(.plain).accessibilityLabel(error + " Noch einmal versuchen") } }
                .overlay(alignment: .topLeading) { small("xmark", "Schließen") { center.unfloat() } }
                .overlay(alignment: .topTrailing) { small("arrow.up.left.and.arrow.down.right", "Vollbild") { fullscreen = true } }
                .overlay(alignment: .bottomTrailing) { if feed.live { small(feed.listening ? "speaker.wave.2.fill" : "speaker.slash.fill", feed.listening ? "Stumm" : "Zuhören") { Task { await feed.audio(listen: !feed.listening, talk: false) } } } }
                .overlay(alignment: .bottomLeading) { if feed.live, feed.canSpeak, feed.mayTalk { small(feed.speaking ? "mic.fill" : "mic", feed.speaking ? "Auflegen" : "Sprechen", tint: feed.speaking ? .red : nil) { Task { await feed.audio(listen: true, talk: !feed.speaking) } } } }
                .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.7) }
                .shadow(color: .black.opacity(0.28), radius: 16, y: 6)
                .position(x: spot.x + move.width, y: spot.y + move.height)
                .gesture(DragGesture(minimumDistance: 5).onChanged { move = $0.translation }.onEnded { end in
                    let x = spot.x + end.predictedEndTranslation.width, y = spot.y + end.predictedEndTranslation.height
                    withAnimation(.spring(duration: 0.4, bounce: 0.2)) { corner = UnitPoint(x: x < room.size.width / 2 ? 0 : 1, y: y < room.size.height / 2 ? 0 : 1); move = .zero }
                })
                .accessibilityElement(children: .contain).accessibilityLabel("Kamera \(device.name)").accessibilityIdentifier("home-float")
        }
        .onChange(of: phase) { _, now in if now == .active { feed.start() } else if now == .background { feed.stop() } }
        .fullScreenCover(isPresented: $fullscreen) { HomeCameraFullscreen(name: device.name, feed: feed) }
    }
    private func place(_ corner: UnitPoint, _ room: CGSize, _ size: CGSize) -> CGPoint {
        CGPoint(x: corner.x < 0.5 ? size.width / 2 + 14 : room.width - size.width / 2 - 14, y: corner.y < 0.5 ? size.height / 2 + 128 : room.height - size.height / 2 - 76)
    }
    private func small(_ symbol: String, _ label: String, tint: Color? = nil, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.selection(); action() } label: { Image(systemName: symbol).font(.caption.weight(.bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(tint ?? .black.opacity(0.45), in: Circle()).frame(width: 42, height: 42).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
