import AVFoundation
import HomeKit
import Observation
import SwiftUI

@MainActor @Observable final class HomeKitDashboard: NSObject, HMHomeManagerDelegate, HMHomeDelegate {
    static let shared = HomeKitDashboard()
    var homes: [HMHome] = []
    var enabled = UserDefaults.standard.bool(forKey:"rjlove.homekit.enabled")
    var selectedID = UserDefaults.standard.string(forKey:"rjlove.homekit.home") ?? "" {
        didSet { UserDefaults.standard.set(selectedID,forKey:"rjlove.homekit.home"); if oldValue != selectedID { HomeCameraSessions.shared.stopAll(all:false) } }
    }
    var cameraID = UserDefaults.standard.string(forKey:"rjlove.homekit.camera") ?? "" {
        didSet { UserDefaults.standard.set(cameraID,forKey:"rjlove.homekit.camera") }
    }
    var message: String?
    /// iOS said no; only the settings can change that.
    private(set) var denied=false
    /// Apple Home hands out its list a moment after the permission. Until then an empty list means nothing.
    @ObservationIgnored private var loaded=false
    private var manager: HMHomeManager?
    @ObservationIgnored private var settling:Task<Void,Never>?
    var selected: HMHome? { homes.first { $0.uniqueIdentifier.uuidString == selectedID } }
    /// Only what the owner of this home shows, and nothing that was put away here.
    var cameras: [HMAccessory] { HomeShareCenter.shared.shown(HomeShareCenter.shared.house(selectedID)).filter(\.camera).compactMap(\.accessory) }
    var selectedCamera: HMAccessory? { cameras.first { $0.uniqueIdentifier.uuidString == cameraID } ?? cameras.first }
    func activate() {
        guard SigningProfile.current.homeKit else { message="Diese Installation hat keinen Zugriff auf Apple Home. Installiere RJ Love aus TestFlight.";return }
        enabled=true;UserDefaults.standard.set(true,forKey:"rjlove.homekit.enabled")
        if manager == nil { let value=HMHomeManager();value.delegate=self;manager=value }
        reload()
    }
    func restorePreferences() {
        let defaults=UserDefaults.standard
        selectedID=defaults.string(forKey:"rjlove.homekit.home") ?? ""
        cameraID=defaults.string(forKey:"rjlove.homekit.camera") ?? ""
        if defaults.bool(forKey:"rjlove.homekit.enabled") { activate() } else { disable() }
    }
    func disable() {
        HomeShareCenter.shared.unfloat();HomeCameraSessions.shared.stopAll()
        enabled=false;UserDefaults.standard.set(false,forKey:"rjlove.homekit.enabled")
        manager?.delegate=nil;manager=nil;loaded=false;denied=false;homes=[];message=nil;HomeShareCenter.shared.homesChanged([])
    }
    nonisolated func homeManagerDidUpdateHomes(_ manager:HMHomeManager) { Task {@MainActor in self.loaded=true;self.reload()} }
    nonisolated func homeManagerDidUpdateAuthorization(_ manager:HMHomeManager) { Task {@MainActor in self.reload()} }
    nonisolated func homeManager(_ manager:HMHomeManager,didAdd home:HMHome) { Task {@MainActor in self.reload()} }
    nonisolated func homeManager(_ manager:HMHomeManager,didRemove home:HMHome) { Task {@MainActor in self.reload()} }
    nonisolated func home(_ home:HMHome,didAdd accessory:HMAccessory) { Task {@MainActor in self.changed()} }
    nonisolated func home(_ home:HMHome,didRemove accessory:HMAccessory) { Task {@MainActor in self.changed()} }
    nonisolated func home(_ home:HMHome,didUpdate room:HMRoom,for accessory:HMAccessory) { Task {@MainActor in self.changed()} }
    nonisolated func home(_ home:HMHome,didUpdateNameFor room:HMRoom) { Task {@MainActor in self.changed()} }
    nonisolated func homeDidUpdateName(_ home:HMHome) { Task {@MainActor in self.changed()} }
    nonisolated func homeDidUpdateAccessControl(forCurrentUser home:HMHome) { Task {@MainActor in self.changed()} }
    /// Loading brings many small changes at once; they are taken together.
    func changed() { settling?.cancel();settling=Task { try? await Task.sleep(for:.milliseconds(300));if !Task.isCancelled {reload()} } }
    private func reload() {
        guard let manager else { return }
        guard manager.authorizationStatus.contains(.authorized) else {
            HomeCameraSessions.shared.stopAll();homes=[];HomeShareCenter.shared.homesChanged([])
            guard manager.authorizationStatus.contains(.determined) else {message=nil;return}
            denied=true
            message="Erlaube RJ Love den Zugriff auf Home in den iOS-Einstellungen unter Apps, RJ Love.";return
        }
        homes=manager.homes;message=nil;denied=false
        if homes.isEmpty,loaded {message="Apple Home zeigt hier noch kein Zuhause. Lege eines in der Home-App an oder nimm die Einladung dort an."}
        for home in homes {home.delegate=self}
        HomeShareCenter.shared.homesChanged(homes)
        if selected == nil,let first=homes.first { selectedID=first.uniqueIdentifier.uuidString }
        if selectedCamera == nil { cameraID="" }
    }
}

struct HomeKitDashboardCard:View {
    @State private var home=HomeKitDashboard.shared
    @State private var confirmingDisable=false
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                LoveSectionTitle("Unser Zuhause",subtitle:home.selected?.name ?? "Dein Apple Home in RJ Love")
                Menu {
                    NavigationLink("Zuhause, Geräte & Szenen",destination:HomeKitView())
                    if home.enabled { Button("HomeKit deaktivieren",systemImage:"power",role:.destructive) { confirmingDisable=true } }
                } label:{Image(systemName:"ellipsis.circle").frame(width:44,height:44)}.accessibilityLabel("HomeKit-Optionen")
            }
            if !home.enabled {
                Text(home.message ?? "Kameras aus deinem eigenen oder geteilten Apple Home. Live-Bilder bleiben bei HomeKit.").font(.subheadline).foregroundStyle(.secondary)
                Button("Mit Apple Home verbinden",systemImage:"house.fill") { home.activate() }.buttonStyle(.glass)
            } else {
                if let message=home.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                if !home.homes.isEmpty {
                    Picker("Zuhause",selection:$home.selectedID) { ForEach(home.homes,id:\.uniqueIdentifier) { Text($0.name).tag($0.uniqueIdentifier.uuidString) } }
                    if let camera=home.selectedCamera {
                        HomeCameraTile(accessory:camera).id(camera.uniqueIdentifier)
                    } else { Label("Keine freigegebene Kamera in diesem Zuhause",systemImage:"video.slash").font(.caption).foregroundStyle(.secondary) }
                    NavigationLink("Alle Kameras, Geräte & Szenen",destination:HomeKitView()).font(.subheadline.weight(.semibold))
                }
            }
        }.loveCard().task { if home.enabled { home.activate() } }
        .confirmationDialog("HomeKit in RJ Love deaktivieren?",isPresented:$confirmingDisable,titleVisibility:.visible) {
            Button("HomeKit deaktivieren",role:.destructive) { home.disable() }
            Button("Abbrechen",role:.cancel) {}
        } message:{Text("Live-Bild und Sprechen werden beendet. Dein Apple-Zuhause und seine Freigaben bleiben erhalten.")}
    }
}

@MainActor final class HomeCameraSessions {
    static let shared=HomeCameraSessions()
    private var feeds:[String:HomeCameraFeed]=[:]
    /// Somebody talks through a camera: nobody else may take the microphone away.
    var speaking:Bool { feeds.values.contains {$0.speaking} }
    var sounding:Bool { feeds.values.contains {$0.listening || $0.speaking} }
    func feed(for accessory:HMAccessory)->HomeCameraFeed {
        let id=accessory.uniqueIdentifier.uuidString,profile=accessory.cameraProfiles?.first
        // Apple Home may hand out a new camera object for the same device.
        if let feed=feeds[id],feed.serves(profile) || feed.watched { return feed }
        let feed=HomeCameraFeed(id:id,profile:profile);feeds[id]=feed;return feed
    }
    func feed(_ device:HomeDevice)->HomeCameraFeed {
        if let accessory=device.accessory {return feed(for:accessory)}
        if let feed=feeds[device.id] {return feed}
        let feed=HomeCameraFeed(id:device.id,profile:nil,sample:true);feeds[device.id]=feed;return feed
    }
    /// The little window goes on when another home is chosen; only leaving the app stops everything.
    func stopAll(all:Bool=true) { for (id,feed) in feeds where all || id != HomeShareCenter.shared.floating?.id { feed.stop() } }
    func muteAll() { for feed in feeds.values {feed.muteForInterruption()} }
    func end(_ id:String) { feeds[id]?.stop() }
    /// Looking is still allowed, talking no more.
    func hush(_ id:String) { if let feed=feeds[id],feed.speaking { Task {await feed.audio(listen:true,talk:false)} } }
}

@MainActor @Observable final class HomeCameraFeed:NSObject,HMCameraStreamControlDelegate,HMCameraSnapshotControlDelegate {
    var source:HMCameraSource?
    var error:String?
    var live=false
    var connecting=false
    var listening=false
    var speaking=false
    var changingAudio=false
    let id:String
    let sample:Bool
    var canSpeak:Bool { profile?.speakerControl != nil || sample }
    /// The owner decides who talks at their home, and only while they are there.
    var mayTalk:Bool { HomeShareCenter.shared.device(id).map {HomeShareCenter.shared.may($0)} ?? true }
    private var maySee:Bool { HomeShareCenter.shared.device(id).map {HomeShareCenter.shared.sees($0)} ?? true }
    private let profile:HMCameraProfile?
    private var viewers:Set<UUID>=[]
    private var timeout:Task<Void,Never>?
    var watched:Bool { !viewers.isEmpty }
    func serves(_ other:HMCameraProfile?)->Bool { profile === other }
    init(id:String,profile:HMCameraProfile?,sample:Bool=false) { self.id=id;self.profile=profile;self.sample=sample;super.init() }
    func retain(_ id:UUID,autoplay:Bool) {
        viewers.insert(id)
        profile?.snapshotControl?.delegate=self
        if !live { source=profile?.snapshotControl?.mostRecentSnapshot;if maySee {profile?.snapshotControl?.takeSnapshot()} }
        if autoplay { start() }
    }
    func release(_ id:UUID) {
        viewers.remove(id)
        if viewers.isEmpty { stop();error=nil;profile?.snapshotControl?.delegate=nil }
    }
    func start() {
        guard !live,!connecting else { return }
        if sample {live=true;return}
        guard maySee else {error="Diese Kamera ist gerade nicht freigegeben.";return}
        guard let control=profile?.streamControl else { error="Diese Kamera bietet kein Livebild an.";return }
        guard HomeKitDashboard.shared.enabled else { return }
        connecting=true;error=nil;control.delegate=self;control.startStream()
        timeout?.cancel();timeout=Task { [weak self] in
            do { try await Task.sleep(for:.seconds(15)) } catch { return }
            guard let self,self.connecting else { return }
            self.stop();self.error="Die Kamera antwortet gerade nicht. Vielleicht ist sie aus, ohne WLAN oder jemand schaut schon zu."
        }
    }
    func muteForInterruption() {
        let sounded=listening || speaking
        speaking=false;listening=false
        profile?.streamControl?.cameraStream?.updateAudioStreamSetting(.muted) {_ in}
        if sounded {AudioSessionGate.release()}
    }
    func stop() {
        let sounded=listening || speaking
        timeout?.cancel();timeout=nil
        profile?.streamControl?.cameraStream?.updateAudioStreamSetting(.muted) { _ in }
        profile?.streamControl?.delegate=nil;profile?.streamControl?.stopStream()
        live=false;connecting=false;listening=false;speaking=false;changingAudio=false
        source=profile?.snapshotControl?.mostRecentSnapshot
        if sounded {AudioSessionGate.release()}
    }
    func audio(listen:Bool,talk:Bool) async {
        if sample {listening=listen || talk;speaking=talk;return}
        guard !changingAudio,live,let stream=profile?.streamControl?.cameraStream else { return }
        changingAudio=true;defer { changingAudio=false }
        // A call or a recording keeps the sound for itself.
        if listen || talk,!speaking,AudioSessionGate.recording {error="Gerade läuft ein Anruf oder eine Aufnahme. Danach geht der Ton der Kamera.";return}
        if talk {
            guard canSpeak else {error="Diese Kamera unterstützt kein Sprechen.";return}
            guard mayTalk else {error="Sprechen geht gerade nicht. Das muss freigegeben und jemand dort zu Hause sein.";return}
            guard await AVAudioApplication.requestRecordPermission() else {error="Erlaube den Mikrofonzugriff in den iOS-Einstellungen, um zu sprechen.";return}
        }
        guard live,profile?.streamControl?.cameraStream === stream,UIApplication.shared.applicationState == .active else { return }
        let before=(listening,speaking)
        if listen || talk {
            // Claimed first, so that nobody else switches the sound off in between.
            listening=true;speaking=talk
            try? await AudioSessionGate.prepare {
                let session=AVAudioSession.sharedInstance()
                if talk {try session.setCategory(.playAndRecord,mode:.videoChat,options:[.defaultToSpeaker,.allowBluetoothHFP])} else {try session.setCategory(.playback,mode:.default)}
                try session.setActive(true)
            }
        }
        do {
            try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
                stream.updateAudioStreamSetting(talk ? .bidirectionalAudioAllowed : listen ? .incomingAudioAllowed : .muted) { issue in
                    if let issue { continuation.resume(throwing:issue) } else { continuation.resume() }
                }
            }
            guard live,profile?.streamControl?.cameraStream === stream else { return }
            guard UIApplication.shared.applicationState == .active else {muteForInterruption();return}
            listening=listen || talk;speaking=talk;error=nil
            if !listening {AudioSessionGate.release()}
        } catch { (listening,speaking)=live ? before:(false,false);if !listening {AudioSessionGate.release()};self.error=HomeWords.friendly(error) }
    }
    nonisolated func cameraStreamControlDidStartStream(_ control:HMCameraStreamControl) {
        Task {@MainActor in
            guard self.connecting,!self.viewers.isEmpty,HomeKitDashboard.shared.enabled else {return}
            self.timeout?.cancel();self.source=control.cameraStream;self.live=true;self.connecting=false;self.error=nil
            control.cameraStream?.updateAudioStreamSetting(.muted) {_ in}
        }
    }
    nonisolated func cameraStreamControl(_ control:HMCameraStreamControl,didStopStreamWithError issue:Error?) {
        Task {@MainActor in
            let sounded=self.listening || self.speaking
            self.timeout?.cancel();self.live=false;self.connecting=false;self.speaking=false;self.listening=false
            self.source=self.profile?.snapshotControl?.mostRecentSnapshot;self.error=issue.map(HomeWords.friendly)
            if sounded {AudioSessionGate.release()}
        }
    }
    nonisolated func cameraSnapshotControl(_ control:HMCameraSnapshotControl,didTake snapshot:HMCameraSnapshot?,error:Error?) {
        // A missing still picture is no reason to complain while the live picture is on its way.
        Task {@MainActor in if !self.live {if let snapshot {self.source=snapshot};if !self.connecting {self.error=error.map(HomeWords.friendly)}}}
    }
    nonisolated func cameraSnapshotControlDidUpdateMostRecentSnapshot(_ control:HMCameraSnapshotControl) {
        Task {@MainActor in if !self.live {self.source=control.mostRecentSnapshot}}
    }
}

struct HomeCameraTile:View {
    let name:String
    var autoplay=false
    var external=false
    private let feed:HomeCameraFeed
    private let device:HomeDevice?
    @Environment(\.scenePhase) private var phase
    @State private var viewer=UUID()
    @State private var fullscreen=false
    init(accessory:HMAccessory,autoplay:Bool=false,external:Bool=false) {
        name=accessory.name;self.autoplay=autoplay;self.external=external
        feed=HomeCameraSessions.shared.feed(for:accessory);device=HomeShareCenter.shared.device(accessory.uniqueIdentifier.uuidString)
    }
    init(device:HomeDevice,autoplay:Bool=false) { name=device.name;self.autoplay=autoplay;feed=HomeCameraSessions.shared.feed(device);self.device=device }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if external {
                HStack {
                    Label(name,systemImage:"web.camera.fill").font(.subheadline.bold()).lineLimit(1)
                    Spacer()
                    Text(feed.live ? "LIVE" : feed.connecting ? "Verbindet …" : "Vorschau").font(.caption2.bold()).foregroundStyle(feed.live ? .green : .secondary)
                }
                HomeCameraPicture(feed:feed).frame(maxWidth:.infinity,maxHeight:.infinity).clipShape(RoundedRectangle(cornerRadius:18))
            } else {
                HomeCameraPicture(feed:feed).frame(maxWidth:.infinity).aspectRatio(16/9,contentMode:.fit)
                    .overlay(alignment:.topLeading) {HomeLiveBadge(name:name,feed:feed).padding(9)}
                    .overlay(alignment:.topTrailing) {
                        Button {fullscreen=true} label:{Image(systemName:"arrow.up.left.and.arrow.down.right").font(.footnote.weight(.bold)).foregroundStyle(.white).frame(width:32,height:32).background(.black.opacity(0.4),in:Circle()).frame(width:44,height:44).contentShape(Rectangle())}.buttonStyle(.plain).padding(3).accessibilityLabel("Vollbild")
                    }
                    .clipShape(RoundedRectangle(cornerRadius:20,style:.continuous))
                HomeCameraButtons(feed:feed,float:device.map { device in {HomeShareCenter.shared.float(device)} })
            }
            if let error=feed.error { Text(error).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
        }.task { feed.retain(viewer,autoplay:autoplay) }.onDisappear { feed.release(viewer) }
        .onChange(of:phase) { _,value in if value == .background {feed.stop()} else if value == .inactive {feed.muteForInterruption()} else if autoplay {feed.start()} }
        .fullScreenCover(isPresented:$fullscreen) { HomeCameraFullscreen(name:name,feed:feed) }
    }
}
struct HomeCameraFullscreen:View {
    let name:String
    let feed:HomeCameraFeed
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var viewer=UUID()
    var body:some View {
        ZStack {
            Color.black.ignoresSafeArea()
            HomeCameraPicture(feed:feed).ignoresSafeArea(edges:.horizontal)
        }.safeAreaInset(edge:.top) {
            HStack {HomeLiveBadge(name:name,feed:feed);Spacer();Button("Fertig",systemImage:"xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)}.padding(.horizontal,18).padding(.top,8)
        }.safeAreaInset(edge:.bottom) {
            VStack(spacing:10) { if let error=feed.error {Text(error).font(.footnote).multilineTextAlignment(.center)};HomeCameraButtons(feed:feed) }.padding(.horizontal,28).padding(.bottom,12)
        }.preferredColorScheme(.dark).task {feed.retain(viewer,autoplay:true)}.onDisappear {feed.release(viewer);Task { await feed.audio(listen:false,talk:false) }}
        .onChange(of:phase) { _,phase in if phase == .background {feed.stop()} else if phase == .inactive {feed.muteForInterruption()} else {feed.start()} }
    }
}
struct HomeLiveBadge:View {
    let name:String
    let feed:HomeCameraFeed
    var body:some View {
        HStack(spacing:6) {
            Circle().fill(feed.live ? Color.green:Color.white.opacity(0.6)).frame(width:7,height:7)
            Text(name).lineLimit(1)
        }.font(.caption.weight(.semibold)).foregroundStyle(.white).padding(.horizontal,10).padding(.vertical,6).background(.black.opacity(0.4),in:Capsule())
        .accessibilityElement(children:.ignore).accessibilityLabel(name+(feed.live ? ", live":feed.connecting ? ", verbindet":", Vorschau"))
    }
}
/// The picture itself: live, the last still picture or a calm word about what is missing.
struct HomeCameraPicture:View {
    let feed:HomeCameraFeed
    var body:some View {
        ZStack {
            Color.black
            if feed.sample { HomeSamplePicture() }
            else if let source=feed.source { HomeCameraSurface(source:source) }
            else if !feed.connecting { Image(systemName:"video.slash").font(.title).foregroundStyle(.white.opacity(0.6)) }
            if feed.connecting { ProgressView().tint(.white).controlSize(.large) }
        }
    }
}
struct HomeCameraButtons:View {
    let feed:HomeCameraFeed
    var float:(()->Void)?=nil
    var body:some View {
        HStack(spacing:8) {
            button(feed.live || feed.connecting ? "pause.fill":"play.fill",feed.live || feed.connecting ? "Anhalten":"Live",on:false) { if feed.live || feed.connecting {feed.stop()} else {feed.start()} }
            button(feed.listening ? "speaker.wave.2.fill":"speaker.slash.fill",feed.listening ? "Stumm":"Zuhören",on:feed.listening && !feed.speaking,off:!feed.live || feed.changingAudio) {Task {await feed.audio(listen:!feed.listening,talk:false)}}
            if feed.canSpeak,feed.mayTalk {
                button(feed.speaking ? "mic.fill":"mic",feed.speaking ? "Auflegen":"Sprechen",on:feed.speaking,tint:.red,off:!feed.live || feed.changingAudio) {Task {await feed.audio(listen:true,talk:!feed.speaking)}}
            }
            if let float {button("pip.enter","Behalten",on:false,action:float)}
        }
    }
    private func button(_ symbol:String,_ title:String,on:Bool,tint:Color=LovePalette.pink,off:Bool=false,action:@escaping ()->Void)->some View {
        Button {Haptics.selection();action()} label:{
            VStack(spacing:4) {Image(systemName:symbol).font(.system(size:16,weight:.semibold)).frame(height:20).contentTransition(.symbolEffect(.replace));Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)}
                .foregroundStyle(on ? AnyShapeStyle(.white):AnyShapeStyle(.primary)).frame(maxWidth:.infinity).frame(height:50)
                .background(on ? AnyShapeStyle(tint):AnyShapeStyle(Color.primary.opacity(0.07)),in:RoundedRectangle(cornerRadius:16,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(off).opacity(off ? 0.4:1).accessibilityLabel(title)
    }
}
private struct HomeCameraSurface:UIViewRepresentable {
    let source:HMCameraSource
    func makeUIView(context:Context)->HMCameraView {let view=HMCameraView();view.cameraSource=source;view.contentMode = .scaleAspectFit;return view}
    func updateUIView(_ view:HMCameraView,context:Context) {if view.cameraSource !== source {view.cameraSource=source}}
    static func dismantleUIView(_ view:HMCameraView,coordinator:()) {view.cameraSource=nil}
}
/// Stands in for a camera in the preview.
private struct HomeSamplePicture:View {
    var body:some View {
        GeometryReader { room in
            let size=room.size
            ZStack(alignment:.bottom) {
                LinearGradient(colors:[Color(red:0.93,green:0.84,blue:0.74),Color(red:0.80,green:0.67,blue:0.56)],startPoint:.top,endPoint:.bottom)
                Rectangle().fill(Color(red:0.55,green:0.40,blue:0.31)).frame(height:size.height*0.24)
                HStack(alignment:.bottom,spacing:size.width*0.07) {
                    Image(systemName:"lamp.floor.fill").font(.system(size:size.height*0.5));Image(systemName:"sofa.fill").font(.system(size:size.height*0.36));Image(systemName:"tree.fill").font(.system(size:size.height*0.3))
                }.foregroundStyle(Color(red:0.32,green:0.22,blue:0.2)).padding(.bottom,size.height*0.14)
            }
        }.accessibilityHidden(true)
    }
}

struct HomeKitView:View {
    @State private var home=HomeKitDashboard.shared
    @State private var center=HomeShareCenter.shared
    @Environment(AppState.self) private var app
    @State private var executing=false
    @State private var previewID=""
    private var house:House? { center.house(previewID.isEmpty ? home.selectedID:previewID) }
    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:20) {
                if center.houses.isEmpty {HomeKitDashboardCard()} else {
                    if center.houses.count > 1 {
                        Picker("Zuhause",selection:Binding(get:{house?.id ?? ""},set:{if home.homes.isEmpty {previewID=$0} else {home.selectedID=$0}})) { ForEach(center.houses) {Text(title($0)).tag($0.id)} }.pickerStyle(.segmented)
                    }
                    if let house {page(house)}
                }
                Button {app.open(.setting(.home))} label:{SettingsLine(title:"Zuhause & Seitenleiste",symbol:"slider.horizontal.3",tint:LovePalette.pink).loveCard()}.buttonStyle(.plain).accessibilityIdentifier("home-settings")
                if home.enabled {Text("Livebild und Ton laufen direkt über Apple Home, nie über euren Server. Aufzeichnungen bleiben in Apple Home.").font(.footnote).foregroundStyle(.secondary)}
            }.padding(20).frame(maxWidth:640).frame(maxWidth:.infinity)
        }.background(LoveBackground()).chatReturn().navigationTitle("Unser Zuhause").navigationBarTitleDisplayMode(.inline)
        .toolbar {if home.enabled,!center.houses.isEmpty {ToolbarItem(placement:.topBarTrailing) {HomeKitMenu()}}}
        .task {if home.enabled {home.activate()};await center.refresh()}
        .onAppear {if center.house(home.selectedID) == nil {previewID=center.houses.first?.id ?? ""}}
    }
    private func title(_ house:House)->String {house.id == center.mineID ? "Mein Zuhause":house.id == center.theirsID ? "Bei "+center.name:house.name}
    @ViewBuilder private func page(_ house:House)->some View {
        let devices=center.shown(house),cameras=devices.filter(\.camera),others=devices.filter {!$0.controls.isEmpty}
        if center.governed(house.id) {HomePresenceLine()}
        else if center.enabled,center.state.theirs?.ready == true,center.theirsID.isEmpty,house.id != center.mineID {Text("Ordne einmal zu, welches Zuhause \(center.name) gehört. Dann erscheinen hier die Geräte.").font(.subheadline).foregroundStyle(.secondary)}
        ForEach(cameras) {camera in HomeCameraTile(device:camera).loveCard().id(camera.id)}
        if let apple=house.home {scenes(apple,house)}
        ForEach(rooms(others),id:\.self) {room in
            LoveSectionTitle(room.isEmpty ? "Weitere Geräte":room)
            HomeDeviceGrid(devices:others.filter {$0.room == room})
        }
        if devices.isEmpty {ContentUnavailableView("Noch nichts zu sehen",systemImage:"house",description:Text(center.governed(house.id) ? "\(center.name) hat hier noch keine Geräte freigegeben.":"In diesem Zuhause gibt es noch keine Geräte."))}
        let away=center.putAway(house)
        if !away.isEmpty {
            LoveGroup("Bei dir ausgeblendet") {ForEach(away) {device in
                HStack(spacing:12) {LoveIcon(symbol:device.symbol,tint:.secondary,size:30);Text(device.name);Spacer();Button("Einblenden") {Task {await center.tuck(device,false)}}.buttonStyle(.glass).controlSize(.small)}
            }}
        }
    }
    private func rooms(_ devices:[HomeDevice])->[String] {
        let names:Set<String>=Set(devices.map(\.room))
        return names.sorted { (a:String,b:String)->Bool in
            if a.isEmpty {return false};if b.isEmpty {return true}
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
    @ViewBuilder private func scenes(_ selected:HMHome,_ house:House)->some View {
        let allowed=selected.actionSets.filter {center.may($0,in:house)}
        if !allowed.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                LoveSectionTitle("Szenen",subtitle:"Aus Apple Home")
                ForEach(allowed,id:\.uniqueIdentifier) {scene in
                    Button(scene.name,systemImage:"sparkles") {
                        guard center.may(scene,in:house) else {return}
                        executing=true
                        selected.executeActionSet(scene) {issue in Task {@MainActor in executing=false;home.message=issue.map(HomeWords.friendly)} }
                    }.buttonStyle(.glass).disabled(executing)
                }
                if let message=home.message {Text(message).font(.caption).foregroundStyle(.secondary)}
            }.loveCard()
        }
    }
}
/// Switches Apple Home off in RJ Love, as the card did before.
private struct HomeKitMenu:View {
    @State private var confirming=false
    var body:some View {
        Menu {Button("HomeKit deaktivieren",systemImage:"power",role:.destructive) {confirming=true}} label:{Image(systemName:"ellipsis")}.accessibilityLabel("HomeKit-Optionen")
            .confirmationDialog("HomeKit in RJ Love deaktivieren?",isPresented:$confirming,titleVisibility:.visible) {
                Button("HomeKit deaktivieren",role:.destructive) {HomeKitDashboard.shared.disable()}
                Button("Abbrechen",role:.cancel) {}
            } message:{Text("Live-Bild und Sprechen werden beendet. Dein Apple-Zuhause und seine Freigaben bleiben erhalten.")}
    }
}
