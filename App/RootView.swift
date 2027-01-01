import SwiftUI

struct RootView:View {
    @Environment(AppState.self) private var appState
    @ObservedObject private var update=UpdateCoordinator.shared
    var body:some View {
        ZStack {
            LoveBackground()
            switch appState.phase {
            case .setup:ServerSetupView().transition(.opacity)
            case .restoring:LoveLaunchView(message:appState.connectionMessage).transition(.opacity)
            case .authenticated:
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--preview-tv-dashboard") {TVPreviewView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-tv-wall") {TVPreviewView(wall:true)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-cinema") {NavigationStack{CinemaView()}}
                else if ProcessInfo.processInfo.arguments.contains("--verify-video-audio") {VideoAudioVerificationView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-instant-gallery") {NavigationStack{InstantGalleryView()}.fullScreenCover(item:Binding(get:{appState.pendingPhotoRequest},set:{appState.pendingPhotoRequest=$0})){InstantCameraView(request:$0)}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-gallery") {NavigationStack{MomentsView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-moment-map") {NavigationStack{MomentsView(mapOnOpen:true)}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-radio") {NavigationStack{WalkieView()}.onAppear{RadioService.shared.preview(ProcessInfo.processInfo.arguments.contains("--talking") ? .talking:ProcessInfo.processInfo.arguments.contains("--listening") ? .listening:ProcessInfo.processInfo.arguments.contains("--off") ? .off:.ready)}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-tones") {RadioStyleView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-map") {NavigationStack{PartnerMapView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-numbers") {NavigationStack{ChatNumbersPage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-life") {NavigationStack{LifeBookPage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-sleep") {NavigationStack{SleepPage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-battery") {NavigationStack{ScrollView{VStack(spacing:20){BatteryCompareCard();ChatNumbersTeaser()}.padding(20)}.background(LoveBackground())}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-care") {NavigationStack{CarePage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-places") {NavigationStack{PlacesPage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-alert") {PlaceAlertSheet()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-companion") {CompanionSheet()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-birthday") {BirthdaySheet(theirs:false,first:true)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-timeline") {NavigationStack{JourneyView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-trip") {NavigationStack{TripDetailView(trip:PreviewFixtures.journey(owner:"partner").trips[1],name:"Sonne")}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-notes") {NavigationStack{LoveNotesView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-draw") {LoveNoteEditor()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-update") {NewVersionView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-partner") {NavigationStack{PartnerPage()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-pause") {RadioPauseView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-volume") {RadioVolumeView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-sounds") {RadioSoundsView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-diagnosis") {NavigationStack{PhoneDiagnosisView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-reminder") {PermissionReminderView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-news") {WhatsNewView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-poop") {NavigationStack{DropPoopView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-relationship") {NavigationStack{ScrollView{RelationshipHomeCard().padding(20)}.background(LoveBackground())}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-playlist") {NavigationStack{EveningPlaylistView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-ai-summary") {NavigationStack{AIDaySummaryView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-profile") {NavigationStack{SettingsView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-status") {NavigationStack{StatusEditorView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-recorder") {FartRecorderView(autoStart:false)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-delivery") {NavigationStack{DeliveryCenterView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-planner") {NavigationStack{PlannerView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-media-composer") {MediaComposer(media:PreviewFixtures.media(),kind:.moment)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-facts") {NavigationStack{PartnerFactsView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-avatar") {AvatarSheet(suggesting:false)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-avatar-suggest") {AvatarSheet(suggesting:true)}
                else if ProcessInfo.processInfo.arguments.contains("--preview-crop") {Color.black.task{try? await Task.sleep(for:.seconds(1))}.overlay{if let data=ChatMedia.shared.peek("p1")?.jpegData(compressionQuality:0.9),let draft=ChatDrafts.picture(data,type:.jpeg){CropView(file:draft.file,round:ProcessInfo.processInfo.arguments.contains("--round")){_ in}}}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-messenger") {NavigationStack{MessengerView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-lovehub") {NavigationStack{LoveHubView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-sharing") {NavigationStack{ProfileSettingsDetailView(section:.sharing)}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-speech") {NavigationStack{SpeechSettingsView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-storage") {NavigationStack{ChatStorageView()}}
                else if ProcessInfo.processInfo.arguments.contains("--preview-setup") {SetupJourneyView()}
                else if ProcessInfo.processInfo.arguments.contains("--preview-health") {NavigationStack{HealthDashboardView()}}
                else {MainView()}
                #else
                MainView()
                #endif
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).accessibilityIdentifier("rj-root").previewAccessibilityEnvironment()
            .animation(LoveMotion.gentle,value:appState.phase)
            .overlay{if update.requirement != nil && !appState.showingFartRecorder && appState.pendingQuickCapture == nil {UpdateRequiredView().transition(.opacity)}}
            .animation(LoveMotion.fade,value:update.requirement)
            .overlay{LoveSplashOverlay()}
            #if DEBUG
            .task {
                guard let name = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--celebrate=") })?.dropFirst(12) else {
                    if let name = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--duet=") })?.dropFirst(7) { try? await Task.sleep(for: .seconds(3)); DuetCenter.shared.rehearse(String(name)) }
                    return
                }
                try? await Task.sleep(for: .seconds(3)); let stage = CelebrationStage.shared
                if name == "new-year" { stage.preview(CelebrationStage.Show.newYear(2027)) } else if name == "birthday" { stage.preview(CelebrationStage.Show.birthday(theirs: true, age: 24)) }
                else if name == "arrival" { stage.preview(CelebrationStage.Show.arrival(.init(id: "x", userID: "p", state: "arrived", startedAt: "", latitude: 0, longitude: 0, toPartner: true))) } else if let feast = Festival(rawValue: String(name)) { stage.preview(feast) }
            }
            #endif
            .task{await appState.activate()}
            .alert(item:Binding(get:{appState.alert},set:{appState.alert=$0})){Alert(title:Text($0.title),message:Text($0.message),dismissButton:.default(Text("OK")))}
    }
}
/// Only appears when the emergency recorder could not open on its own within a moment
/// (for example while another sheet was still closing). A normal quick start never shows it.
struct QuickCaptureFallbackButton:View {
    let waiting:Bool
    let open:()->Void
    @State private var visible=false
    var body:some View {
        ZStack {
            if visible {
                Button("Notfallaufnahme öffnen",systemImage:"cloud.fill",action:open)
                    .buttonStyle(.glassProminent).tint(LovePalette.violet).padding(8).transition(.opacity)
            }
        }
        .animation(LoveMotion.fade,value:visible)
        .task(id:waiting) {
            guard waiting else { visible=false; return }
            try? await Task.sleep(for:.milliseconds(1600))
            if !Task.isCancelled { visible=true }
        }
    }
}

/// While a walkie message plays out loud (for example right after opening the app), a small glass pill
/// shows who is speaking and lets you stop it.
struct WalkieNowPlayingPill: View {
    @Environment(AppState.self) private var app
    @State private var walkie = WalkieService.shared
    @State private var radio = RadioService.shared
    var body: some View {
        ZStack {
            if radio.phase == .listening {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").font(.subheadline.weight(.bold)).foregroundStyle(LovePalette.pink)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                    Text((radio.speaker ?? "Dein Schatz") + " spricht").font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                .padding(.horizontal, 18).padding(.vertical, 12)
                .glassEffect(.regular, in: Capsule()).padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if let id = walkie.playingID, let message = walkie.messages.first(where: { $0.id == id }) {
                HStack(spacing: 10) {
                    Image(systemName: "antenna.radiowaves.left.and.right").font(.subheadline.weight(.bold)).foregroundStyle(LovePalette.pink)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                    Text(message.senderID == app.me?.id ? "Deine Nachricht" : "Funk von " + (app.partner?.displayName ?? "deinem Schatz"))
                        .font(.subheadline.weight(.semibold)).lineLimit(1)
                    ProgressView(value: walkie.playProgress).frame(width: 54).tint(LovePalette.pink)
                    Button { walkie.stopPlayback(clearQueue: true) } label: {
                        Image(systemName: "stop.fill").font(.caption.weight(.bold)).frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Funk stoppen")
                }
                .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
                .glassEffect(.regular.tint(LovePalette.pink.opacity(0.12)).interactive(), in: Capsule())
                .padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(LoveMotion.spring, value: walkie.playingID).animation(LoveMotion.spring, value: radio.phase)
    }
}
