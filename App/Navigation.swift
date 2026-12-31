import SwiftUI

/// Every page that can lie on top of the start page.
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
}

extension AppState {
    static let startKey = "rjlove.start-page"
    /// What may be the first page. The chat is the default, also after updating from a version with tabs.
    static let startPages: [HomeQuickAction] = [.messenger, .home, .experience, .studio, .map, .moments, .together, .diary, .walkie, .cinema, .groupChat, .aiChat]
    static func savedStartPage() -> HomeQuickAction {
        UserDefaults.standard.string(forKey: startKey).flatMap(HomeQuickAction.init(rawValue:)).flatMap { startPages.contains($0) ? $0 : nil } ?? .messenger
    }
    func choose(start: HomeQuickAction) {
        guard start != startPage else { return }
        UserDefaults.standard.set(start.rawValue, forKey: Self.startKey)
        // The page you are on stays; only what lies beneath it changes.
        startPage = start
    }

    var chatIsStart: Bool { startPage == .messenger }
    /// The chat is what you see right now, with nothing above it.
    var chatOnTop: Bool { path.isEmpty ? chatIsStart : path.last == .action(.messenger) }

    /// Opens a page above what is there, or goes back to it when it is already open.
    func open(_ action: HomeQuickAction) {
        switch action {
        case .recordFart: openFartRecorder()
        case .status: showingStatus = true
        case .messenger: openChat()
        case .wake: dismissEverything(); showingWake = true
        default: open(.action(action))
        }
    }
    func open(_ place: AppPlace) {
        switch place {
        // Several rows lead here; they open what lies above the pages.
        case .setting(.news): dismissEverything(); showingChangelog = true; return
        case .setting(.setup): dismissEverything(); setupJourney.presented = true; return
        case .action(let action) where [.recordFart, .status, .messenger, .wake].contains(action): open(action); return
        default: break
        }
        dismissEverything()
        if place == .action(startPage) { go([]) }
        else if let index = path.firstIndex(of: place) { go(Array(path.prefix(through: index))) }
        else { path.append(place) }
    }
    /// For links from outside: one page directly above the start, however deep you were before.
    func jump(_ action: HomeQuickAction) {
        if [.status, .recordFart, .messenger, .wake].contains(action) { open(action); return }
        dismissEverything()
        go(action == startPage ? [] : [.action(action)])
    }
    /// The one step back into the conversation, from everywhere.
    func openChat() {
        dismissEverything()
        go(chatIsStart ? [] : [.action(.messenger)])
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
    var body: some View {
        switch place {
        case .action(let action): QuickActionDestination(action: action)
        case .setting(let page): SettingsPageView(page: page)
        case .shared(let tab): ChatDetailsView(start: tab)
        case .facts: PartnerFactsView()
        case .compare: SurroundingsPage()
        case .plans: PlansPage()
        case .surprises: SurprisesPage()
        case .serverStorage: ServerStoragePage()
        case .care: CarePage()
        }
    }
}

/// The way back into the chat, at the top of every page.
struct ChatReturn: ViewModifier {
    @Environment(AppState.self) private var app
    @State private var chat = ChatStore.shared
    func body(content: Content) -> some View {
        content.toolbar {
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

/// One stack: the start page, everything else above it. No tab bar.
struct MainView: View {
    @Environment(AppState.self) private var appState
    @State private var cinema = CinemaCoordinator.shared
    private var miniPlayer: Bool { cinema.active && cinema.provider == "plex" && !cinema.screenVisible && cinema.foreground && !cinema.miniPlayerHidden }
    var body: some View {
        @Bindable var state = appState
        @Bindable var journey = appState.setupJourney
        NavigationStack(path: $state.path) {
            AppPlaceView(place: .action(appState.startPage))
                .navigationDestination(for: AppPlace.self) { AppPlaceView(place: $0) }
        }
        .modifier(CinemaVideoInset())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if miniPlayer { CinemaMiniPlayer().frame(height: 52).glassEffect(.regular.interactive(), in: Capsule()).padding(.horizontal, 14).padding(.vertical, 6).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(LoveMotion.gentle, value: miniPlayer)
        .tint(LovePalette.pink)
        .onChange(of: cinema.mediaID) { _, _ in cinema.miniPlayerHidden = false }
        .overlay { SurpriseOverlay() }
        .overlay { CelebrationOverlay() }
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in appState.activeSince = .now; CelebrationStage.shared.appeared() }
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
struct ChatReturnIf: ViewModifier { let on: Bool; func body(content: Content) -> some View { if on { content.chatReturn() } else { content } } }
