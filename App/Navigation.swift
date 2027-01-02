import SwiftUI

/// Every page that can lie on top of the chat.
enum AppPlace: Hashable {
    case action(HomeQuickAction)
    case setting(SettingsPage)
    case shared(ChatDetailsView.Tab)
    case facts
    case compare
    case plans
    case surprises
    case serverStorage
    case care
    case places
    case hearts
    case calls
    case sleep
    case numbers
}

extension AppState {
    /// The chat is the only start since 13.10. Older versions kept another page under this key, which the backup still carries.
    /// The chat is what you see right now, with nothing above it.
    var chatOnTop: Bool { path.isEmpty }

    /// Opens a page above what is there, or goes back to it when it is already open.
    func open(_ action: HomeQuickAction) {
        switch action {
        case .recordFart: openFartRecorder()
        case .status: showingStatus = true
        case .messenger, .home: openChat()
        case .wake: dismissEverything(); showingWake = true
        default: open(.action(action))
        }
    }
    func open(_ place: AppPlace) {
        switch place {
        // Several rows lead here; they open what lies above the pages.
        case .setting(.news): dismissEverything(); showingChangelog = true; return
        case .setting(.setup): dismissEverything(); setupJourney.presented = true; return
        case .action(let action) where [.recordFart, .status, .messenger, .home, .wake].contains(action): open(action); return
        default: break
        }
        dismissEverything()
        if let index = path.firstIndex(of: place) { go(Array(path.prefix(through: index))) }
        else { path.append(place) }
    }
    /// For links from outside: one page directly above the start, however deep you were before.
    func jump(_ action: HomeQuickAction) {
        if [.status, .recordFart, .messenger, .home, .wake].contains(action) { open(action); return }
        dismissEverything()
        go([.action(action)])
    }
    /// The one step back into the conversation, from everywhere.
    func openChat() {
        dismissEverything()
        go([])
    }
    /// Pages opened by links inside a page do not appear in the path, so they are closed by hand when the path stays the same.
    private func go(_ goal: [AppPlace]) {
        if path != goal { path = goal } else { StackTrim.trim(to: goal.count + 1) }
    }
    private func dismissEverything() {
        stackVersion += 1
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        showingStatus = false; showingEvening = false; showingDiagnosis = false; showingUpdate = false; showingInvite = false; showingRadio = false; showingSearch = false; showingWake = false; notificationDestination = nil
    }
}

@MainActor enum StackTrim {
    /// How many pages lie on each other, including those opened by links inside a page.
    static var depth: Int { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first.flatMap(find)?.viewControllers.count ?? 0 }
    static func trim(to count: Int) {
        let root = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
        guard let stack = root.flatMap(find), stack.viewControllers.count > count else { return }
        stack.popToViewController(stack.viewControllers[count - 1], animated: true)
    }
    private static func find(_ controller: UIViewController) -> UINavigationController? {
        if let stack = controller as? UINavigationController { return stack }
        for child in controller.children { if let stack = find(child) { return stack } }
        return nil
    }
}

struct AppPlaceView: View {
    let place: AppPlace
    /// Every page on its own, see QuickActionDestination.
    var body: some View { page }
    private var page: AnyView {
        switch place {
        case .action(let action): AnyView(QuickActionDestination(action: action))
        case .setting(let page): AnyView(SettingsPageView(page: page))
        case .shared(let tab): AnyView(ChatDetailsView(start: tab))
        case .facts: AnyView(PartnerFactsView())
        case .compare: AnyView(SurroundingsPage())
        case .plans: AnyView(PlansPage())
        case .surprises: AnyView(SurprisesPage())
        case .serverStorage: AnyView(ServerStoragePage())
        case .care: AnyView(CarePage())
        case .places: AnyView(PlacesPage())
        case .hearts: AnyView(HeartsPage())
        case .calls: AnyView(CallHistoryPage())
        case .sleep: AnyView(SleepPage())
        case .numbers: AnyView(ChatNumbersPage())
        }
    }
}

/// The way back into the chat, at the top of every page.
struct ChatReturn: ViewModifier {
    @Environment(AppState.self) private var app
    @State private var chat = ChatStore.shared
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) { ConnectionBar() }.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { app.openChat() } label: {
                    Image(systemName: "bubble.left.and.bubble.right.fill").foregroundStyle(LovePalette.pink)
                }
                .badge(chat.unread)
                .accessibilityLabel(chat.unread > 0 ? "Zum Chat, \(chat.unread) ungelesen" : "Zum Chat").accessibilityIdentifier("chat-return")
            }
        }
    }
}
extension View { func chatReturn() -> some View { modifier(ChatReturn()) } }

/// Pages that grow out of what was tapped and shrink back into it: the profile out of the picture, the map out of its card.
enum GrowPlace: String {
    case profile, map
    /// Only where the picture or the card really is beneath the new page. From everywhere else it opens as usual.
    init?(_ place: AppPlace, over below: AppPlace?) {
        switch (place, below) {
        case (.action(.partner), .action(.messenger)): self = .profile
        case (.action(.map), .action(.partner)): self = .map
        default: return nil
        }
    }
}
extension EnvironmentValues { @Entry var growSpace: Namespace.ID?; @Entry var grown: GrowPlace? }
struct GrowSource: ViewModifier {
    let place: GrowPlace, radius: CGFloat
    @Environment(\.growSpace) private var space
    func body(content: Content) -> some View {
        if let space { content.matchedTransitionSource(id: place, in: space) { $0.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous)) } } else { content }
    }
}
/// Pulling down belongs to the page itself: it refreshes the profile and moves the map. Back leads the arrow and the swipe from the edge.
private struct GrowGestures: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            // iOS adds its gestures while the page opens.
            Task { [weak self] in for _ in 0..<6 { self?.calm(); try? await Task.sleep(for: .milliseconds(250)) } }
        }
        private func calm() {
            var next: UIView? = superview
            while let view = next {
                for gesture in view.gestureRecognizers ?? [] where gesture.name?.hasSuffix("ZoomInteractiveDismissSwipeDown") == true || gesture.name?.hasSuffix("ZoomInteractiveDismissPinch") == true { gesture.isEnabled = false }
                next = view.superview
            }
        }
    }
    func makeUIView(context: Context) -> Probe { let view = Probe(); view.isUserInteractionEnabled = false; return view }
    func updateUIView(_ view: Probe, context: Context) {}
}
private struct GrowArrival: ViewModifier {
    @Environment(\.growSpace) private var space
    /// Decided once when the page opens; on the way back the path has already changed.
    @State private var grown: GrowPlace?
    init(place: AppPlace, below: AppPlace?) { _grown = State(initialValue: GrowPlace(place, over: below)) }
    func body(content: Content) -> some View {
        if let grown, let space { content.environment(\.grown, grown).background { GrowGestures() }.navigationTransition(.zoom(sourceID: grown, in: space)) } else { content }
    }
}
extension AppState {
    /// What lies directly beneath a page.
    func below(_ place: AppPlace) -> AppPlace? {
        guard let index = path.lastIndex(of: place) else { return path.last ?? .action(.messenger) }
        return index == 0 ? .action(.messenger) : path[index - 1]
    }
}

/// One stack: the chat, everything else above it. No tab bar.
struct MainView: View {
    @Environment(AppState.self) private var appState
    @State private var cinema = CinemaCoordinator.shared
    @Namespace private var growSpace
    private var miniPlayer: Bool { cinema.active && cinema.provider == "plex" && !cinema.screenVisible && cinema.foreground && !cinema.miniPlayerHidden }
    var body: some View {
        @Bindable var state = appState
        @Bindable var journey = appState.setupJourney
        NavigationStack(path: $state.path) {
            MessengerView()
                .navigationDestination(for: AppPlace.self) { place in AppPlaceView(place: place).modifier(GrowArrival(place: place, below: appState.below(place))) }
        }
        .environment(\.growSpace, growSpace)
        .modifier(CinemaVideoInset())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if miniPlayer { CinemaMiniPlayer().frame(height: 52).glassEffect(.regular.interactive(), in: Capsule()).padding(.horizontal, 14).padding(.vertical, 6).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(LoveMotion.gentle, value: miniPlayer)
        .tint(LovePalette.pink)
        .onChange(of: cinema.mediaID) { _, _ in cinema.miniPlayerHidden = false }
        .overlay { HomeLayer() }
        .overlay { SurpriseOverlay() }
        .overlay { CelebrationOverlay() }
        .overlay { DuetOverlay() }
        .overlay { NoticeOverlay() }
        .overlay { NapQuestion() }
        .sheet(isPresented: Bindable(CelebrationStage.shared).askingBirthday, onDismiss: { appState.offerForegroundMoments() }) { BirthdaySheet(theirs: false, first: true) }
        .task { CelebrationStage.shared.appeared() }
        .overlay(alignment: .top) { TVConnectionBanner() }
        .overlay(alignment: .top) { WalkieNowPlayingPill() }
        #if DEBUG
        .task { AvatarStore.shared.preview(); PerfMeter.shared.start(appState) }
        #endif
        .task { CinemaCoordinator.shared.configure(app: appState); appState.acceptQuickCaptureRequest() }
        .task(id: appState.quickCaptureAttempt) { if appState.pendingQuickCapture != nil { await appState.presentQuickCapture() } }
        .onChange(of: journey.presented) { _, shown in if !shown { appState.acceptQuickCaptureRequest() } }
        // An overlay, not a safe-area inset: the content never shifts while the recorder opens.
        .overlay(alignment: .top) {
            QuickCaptureFallbackButton(waiting: appState.pendingQuickCapture != nil && !appState.showingFartRecorder && !journey.presented) { appState.acceptQuickCaptureRequest() }
        }
        .onChange(of: appState.me?.id) { _, _ in CinemaCoordinator.shared.configure(app: appState) }
        .onChange(of: appState.path) { old, new in
            dismissKeyboard()
            if old.contains(.action(.timeline)), !new.contains(.action(.timeline)) { appState.openedTrip = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in appState.activeSince = .now; appState.hurryPhotoWish(); CelebrationStage.shared.appeared(); DuetCenter.shared.look(); NapCenter.shared.look() }
        .modifier(CallLayer())
        .modifier(MainSheets())
        .modifier(MainCovers())
    }
}

/// Short things that lie above the current page and close again.
private struct MainSheets: ViewModifier {
    @Environment(AppState.self) private var appState
    func body(content: Content) -> some View {
        @Bindable var state = appState
        content
            .sheet(item: $state.notificationDestination, onDismiss: { appState.offerForegroundMoments() }) { route in NotificationDestinationView(route: route).id(route.id) }
            .sheet(isPresented: $state.showingEvening, onDismiss: { appState.didCloseEvening() }) { NavigationStack { SharedJournalView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { state.showingEvening = false } } } } }
            .sheet(isPresented: $state.showingHealthUpgrade, onDismiss: { appState.health.deferExpandedAccess(); appState.offerForegroundMoments() }) { HealthPermissionsUpgradeView() }
            .sheet(isPresented: $state.showingSleepIntro, onDismiss: { appState.offerForegroundMoments() }) { SleepIntroSheet() }
            .sheet(isPresented: $state.showingHomeIntro, onDismiss: { appState.offerForegroundMoments() }) { HomeIntroSheet() }
            .sheet(isPresented: $state.showingDiagnosis) { NavigationStack { PhoneDiagnosisView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { state.showingDiagnosis = false } } } } }
            .sheet(isPresented: $state.showingPermissionReminder, onDismiss: { appState.offerForegroundMoments() }) { PermissionReminderView() }
            .sheet(isPresented: $state.showingInvite, onDismiss: { appState.offerForegroundMoments() }) { SurroundingsInvite() }
            .sheet(isPresented: $state.showingUpdate, onDismiss: { appState.offerForegroundMoments() }) { NewVersionView() }
            .sheet(isPresented: $state.showingStatus) { StatusEditorSheet() }
            .sheet(isPresented: $state.showingSearch) { SearchView() }
            .sheet(isPresented: $state.showingWake) { WakeComposerView() }
            .sheet(isPresented: $state.showingFartRecorder, onDismiss: { appState.offerForegroundMoments() }) { FartRecorderView(autoStart: appState.quickFartRecording) }
            .sheet(item: $state.pendingSweet, onDismiss: { appState.offerForegroundMoments() }) { SweetPlaybackView(record: $0) }
    }
}
private struct MainCovers: ViewModifier {
    @Environment(AppState.self) private var appState
    func body(content: Content) -> some View {
        @Bindable var state = appState
        @Bindable var journey = appState.setupJourney
        content
            .fullScreenCover(isPresented: $state.showingRadio) { NavigationStack { WalkieView().toolbar { ToolbarItem(placement: .topBarLeading) { Button("Schließen", systemImage: "chevron.down") { state.showingRadio = false } } } } }
            .fullScreenCover(isPresented: $state.showingChangelog, onDismiss: { appState.offerForegroundMoments() }) { WhatsNewView() }
            .fullScreenCover(item: $state.pendingPhotoRequest, onDismiss: { appState.offerForegroundMoments() }) { InstantCameraView(request: $0) }
            .fullScreenCover(isPresented: $journey.presented, onDismiss: { Task { _ = await appState.syncNow(showErrors: false) } }) { SetupJourneyView() }
    }
}
