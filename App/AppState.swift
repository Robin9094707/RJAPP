import Intents
import ActivityKit
import CoreLocation
import Foundation
import Observation
import UIKit
import WidgetKit

enum SessionPhase: Equatable {
    case setup
    case restoring
    case authenticated
}

struct AppAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor
@Observable
final class AppState {
    static let profileKey = "rjlove.server-profile.v1"
    static let tokenKey = "server-token"
    static let deviceIDKey = "rjlove.device-id"

    private(set) var phase: SessionPhase = .restoring
    private(set) var isSyncing = false
    private(set) var me: UserProfile?
    private(set) var partners: [PartnerSnapshot] = []
    private(set) var records: [SharedRecord] = []
    private(set) var deletedRecordIDs:Set<String> = []
    private(set) var thoughts: [String: Int] = [:]
    private(set) var storageUsedBytes = 0
    private(set) var features: ServerFeatures?
    private(set) var lastSync: Date?
    private(set) var connectionMessage = "Verbindung wird geprüft …"
    var homeLayout = HomeLayout.standard
    /// The message a notification asked for; the chat tab goes there and clears it.
    var chatJump: String?
    /// What the chat widget asked for: "record" or "write".
    var chatStart: String?
    var homeRevision = 0
    /// The first page and everything opened above it.
    var path: [AppPlace] = []
    /// Rises when the stack has to begin anew, so that pages opened inside other pages close as well.
    var stackVersion = 0
    var showingSearch = false
    var showingWake = false
    /// The recording somebody tapped in the chat; the studio shows it first.
    var studioFocus: String?
    var notificationDestination: NotificationRoute?
    private(set) var pendingNotificationRoute: NotificationRoute?
    var experienceSection: ExperienceSection = .farts
    var showingFartRecorder = false
    var quickFartRecording = false
    var quickCaptureAttempt = UUID()
    private(set) var pendingQuickCapture: QuickCaptureRequest?
    private var quickCaptureObserver: NSObjectProtocol?
    private var sessionRevision = UUID()
    private(set) var farts: [FartClip] = []
    var fartArchiveVisible = false
    private(set) var loadingFartArchive = false
    var alert: AppAlert?
    var showingChangelog = false
    var activity:[String:PartnerActivity] = [:]
    var showingStatus = false
    var showingHealthUpgrade = false
    /// What is new about sleep, shown once on every device.
    var showingSleepIntro = false
    /// Asked once about the two homes of Apple Home.
    var showingHomeIntro = false
    var showingDiagnosis = false
    var push: ExternalPushStatus?
    var showingPermissionReminder = false
    var showingUpdate = false
    var showingInvite = false
    #if DEBUG
    @ObservationIgnored private var labSignIn = false
    #endif
    /// Trip that a notification asked for.
    var openedTrip: String?
    var showingEvening = false
    /// The daily look back only comes right after opening the app, never while somebody is writing.
    var activeSince = Date.now
    private var eveningPresentedDay=Date.now
    var pendingSweet: SharedRecord?
    /// The camera warms up the moment a wish is about to open.
    var pendingPhotoRequest: SharedRecord? { didSet { if let pendingPhotoRequest, pendingPhotoRequest.id != oldValue?.id { InstantCamera.warm() } } }
    private(set) var sendingPhotoRequest=false
    private(set) var recallingPhotoRequest=false
    var outgoingPhotoRequest:SharedRecord? {records.first{$0.kind == .photo_request && $0.ownerID==me?.id && $0.payload.completed != true}}
    /// Incoming wishes that are still open, independent of the auto-camera setting.
    var incomingPhotoRequests:[SharedRecord] {records.filter{$0.kind == .photo_request && $0.payload.targetID==me?.id && $0.payload.completed != true}}
    private(set) var nudgingPhotoRequest=false
    var dailyQuestion: DailyQuestionState?
    var serverDay: String { serverLocalDay }
    static let photoSkipInterval: TimeInterval = 3 * 3600
    /// "Jetzt nicht" only pauses the automatic camera for a few hours; the wish stays visible on Home.
    static func photoRequestSkipped(_ id: String) -> Bool {
        guard let date = UserDefaults.standard.object(forKey: "rjlove.photo-skip." + id) as? Date else { return false }
        return Date.now.timeIntervalSince(date) < photoSkipInterval
    }
    var storageByUser: [String:Int] = [:]
    var thoughtHistory: [ThoughtEvent] = []
    var lastOpened: [String:String] = [:]
    var openedRecords: [OpenedRecord] = []
    private var lastHealthRefresh = Date.distantPast
    private var activating = false
    private var updateOfferedVersion:String?
    private var updateOfferedDay=""
    private var archiveKinds:Set<RecordKind> = []
    @ObservationIgnored private var fullArchives:Set<RecordKind> = []

    var myStatus: PresencePayload?
    var statusMessage: String {
        didSet { UserDefaults.standard.set(statusMessage, forKey: "rjlove.status-message") }
    }
    var shareWiFiName: Bool {
        didSet { UserDefaults.standard.set(shareWiFiName, forKey: "rjlove.share-wifi-name") }
    }

    let setupJourney = SetupJourney()
    let studio = AudioStudioService.shared
    let api = APIClient()
    let nearby = NearbyService()
    let location = LocationService.shared
    let deviceStatus = DeviceStatusService.shared
    let health = HealthService.shared
    let notifications = NotificationCoordinator.shared
    let alarms = AlarmService.shared
    let liveActivity = LiveActivityService.shared
    let calendar = CalendarService.shared

    private(set) var profile: ServerProfile?
    private var pollTask: Task<Void, Never>?
    private var notificationTasks: [Task<Void, Never>] = []
    private(set) var lastPresenceUpload = Date.distantPast
    private var queuedPresenceTask: Task<Void, Never>?
    private var isActivated = false
    private var serverLocalDay = WidgetSharedStore.localDayStamp()

    init() {
        statusMessage = UserDefaults.standard.string(forKey: "rjlove.status-message") ?? "Bin für dich da 💗"
        shareWiFiName = UserDefaults.standard.bool(forKey: "rjlove.share-wifi-name")
        profile = Self.loadProfile()
        PresenceReporter.app = self
        WidgetSharedStore.migrateLegacyAppData()
        configureCallbacks()
        quickCaptureObserver = NotificationCenter.default.addObserver(forName: QuickCaptureRequests.notification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.acceptQuickCaptureRequest() }
        }
        restoreSession()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { loadPreview() }
        #endif
    }

    var partner: PartnerSnapshot? { partners.first }
    var notes: [SharedRecord] { records.filter { $0.kind == .note } }
    var reminders: [SharedRecord] { records.filter { $0.kind == .reminder } }
    var moments: [SharedRecord] { records.filter { $0.kind == .moment } }
    var geofences: [SharedRecord] { records.filter { $0.kind == .geofence } }
    var calendarEvents: [SharedRecord] { records.filter { $0.kind == .calendar } }
    var myThoughtCount: Int {
        let synchronized: Int
        if serverLocalDay == WidgetSharedStore.localDayStamp() {
            synchronized = me.flatMap { thoughts[$0.id] } ?? 0
        } else {
            synchronized = 0
        }
        return synchronized + WidgetSharedStore.pendingThoughtsToday()
    }
    var partnerThoughtCount: Int {
        guard serverLocalDay == WidgetSharedStore.localDayStamp() else { return 0 }
        return partner.flatMap { thoughts[$0.id] } ?? 0
    }
    var isUsingHTTPS: Bool { profile?.baseURL.lowercased().hasPrefix("https://") == true }

    func activate() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return }
        #endif
        #if DEBUG
        if let entry = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-login=") }) {
            // Two starts at once would sign each other out.
            guard !labSignIn else { return }; labSignIn = true; defer { labSignIn = false }
            let parts = entry.dropFirst(12).split(separator: "|").map(String.init)
            if parts.count == 3, profile?.username != parts[1] || profile?.baseURL != parts[0] || phase != .authenticated { await login(server: parts[0], username: parts[1], password: parts[2]) }
            if phase == .authenticated { openFromArguments() }
        }
        #endif
        if phase == .restoring { restoreSession() }
        acceptQuickCaptureRequest()
        hurryPhotoWish()
        guard UIApplication.shared.applicationState == .active, !activating else { return }
        activating = true; defer { activating = false }
        acceptQuickCaptureRequest()
        nearby.resumeForeground()
        Task{await refreshNearbySearch()}
        if phase == .authenticated { try? await api.recordAppOpen(); WalkieService.shared.attach(self); WalkieService.shared.start(); Task { await RadioService.shared.prepare() } }
        if health.sharingEnabled { await health.refresh(force:true); lastHealthRefresh = .now }

        if profile != nil {
            do { try await api.checkCompatibility() }
            catch { connectionMessage = error.localizedDescription; return }
        }
        guard !isActivated else {
            startPolling()
            await syncNow(showErrors: false)
            offerForegroundMoments()
            return
        }
        isActivated = true
        await liveActivity.tidy(recording:studio.mode == .recording,searching:nearby.running)
        liveActivity.restorePushObservers()
        DriveActivityService.shared.start(); Task { await DriveActivityService.shared.tellStart(force: true) }
        deviceStatus.start()
        AudioRouteService.shared.changed = { [weak self] in self?.queuePresenceUpload(force: true) }
        AudioRouteService.shared.start()
        Task { await ChatMedia.shared.tidy() }
        location.start()
        await notifications.refreshStatus()
        if notifications.authorizationStatus == .authorized ||
            notifications.authorizationStatus == .provisional ||
            notifications.authorizationStatus == .ephemeral {
            UIApplication.shared.registerForRemoteNotifications()
            if let token = UserDefaults.standard.string(forKey: NotificationCoordinator.deviceTokenKey) {
                await registerDeviceToken(token)
            }
        }
        BackgroundRefreshCoordinator.shared.schedule()
        observeSystemEvents()
        startPolling()
        await scheduleSharedReminders()
        await NotificationCoordinator.shared.refreshStatus()
        Task { await reportPhone() }
        await syncNow(showErrors: false)
        offerForegroundMoments()
    }

    func refreshNearbySearch() async {
        await nearby.reconcile(api:api,partnerAvailable:phase == .authenticated && partner != nil)
    }
    func prepareToLeaveForeground(){nearby.prepareForBackground();HomeCameraSessions.shared.muteAll();Task {await SettingsBackup.shared.sync(app:self)}}

    func deactivateForeground() {
        HomeCameraSessions.shared.stopAll()
        if phase == .authenticated {Task {try? await api.reportActivity(mode:"inactive")}}
        location.enterBackground()
        WalkieService.shared.stop()
        studio.finishRecording()
        // A running transmission owns the audio session and must survive locking the iPhone.
        let radio=RadioService.shared.audioActive
        if !EveningPlaylistService.shared.active,!radio {studio.stopPlayback()}
        nearby.enterBackground(api: api)
        if !EveningPlaylistService.shared.active,!radio {VoiceNoteService.shared.stop()}
        pollTask?.cancel()
        pollTask = nil
        ChatUploadKeeper.shared.briefly()
        BackgroundRefreshCoordinator.shared.schedule()
    }

    func login(server: String, username: String, password: String) async {
        guard let url = Self.normalizedServerURL(server) else {
            alert = AppAlert(title: "Serveradresse prüfen", message: APIClientError.invalidServerURL.localizedDescription)
            return
        }
        sessionRevision = UUID()
        phase = .restoring
        connectionMessage = "Sichere Anmeldung …"
        let newProfile = ServerProfile(baseURL: url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), username: username.trimmingCharacters(in: .whitespacesAndNewlines))
        api.configure(baseURL: url, token: nil)
        do {
            try await api.checkCompatibility()
            let response = try await api.login(username: newProfile.username, password: password, deviceID: deviceID)
            try KeychainStore.set(response.token, for: Self.tokenKey)
            if profile != newProfile {
                AppCache.clear()
                health.sharingEnabled = false
                health.shareActivity = false; health.shareSleep = false; health.shareVitals = false
                location.sharingEnabled = false
                WidgetSharedStore.clearPendingThoughts()
                WidgetSharedStore.saveSnapshot(WidgetSnapshot())
                DraftText.shared.clear()
            }
            profile = newProfile
            Self.saveProfile(newProfile)
            me = response.user
            api.configure(baseURL: url, token: response.token)
            phase = .authenticated
            connectionMessage = "Verbunden"
            keepLogin()
            acceptQuickCaptureRequest()
            DebugLogger.shared.log("Anmeldung erfolgreich", category: "Server")
            await syncNow(showErrors: true)
            offerForegroundMoments()
            if let token = UserDefaults.standard.string(forKey: NotificationCoordinator.deviceTokenKey) { await registerDeviceToken(token) }
            startPolling()
        } catch {
            phase = .setup
            connectionMessage = "Nicht verbunden"
            alert = AppAlert(title: "Anmeldung fehlgeschlagen", message: error.localizedDescription)
            DebugLogger.shared.log("Anmeldung fehlgeschlagen: \(error.localizedDescription)", category: "Server")
        }
    }

    /// While signing out nothing that is still running may put the sign-in back.
    @ObservationIgnored private var leaving = false
    func logout() async {
        leaving = true; defer { leaving = false }
        sessionRevision = UUID()
        // First of all: even without a network nobody is signed in again by iCloud.
        UserDefaults.standard.set(true, forKey: CloudLogin.outKey)
        if let profile { CloudLogin.forget(profile.username) }
        await DocumentFileCache.shared.clear()
        await SettingsBackup.shared.sync(app:self)
        SettingsBackup.shared.reset()
        await CinemaCoordinator.shared.leave()
        CinemaCoordinator.shared.reset()
        HomeShareCenter.shared.reset()
        EveningPlaylistService.shared.stop()
        await RadioService.shared.reset()
        WalkieService.shared.reset()
        dailyQuestion = nil
        nearby.stop(api: api)
        await liveActivity.stop(preservingPreference:true)
        await DriveActivityService.shared.stop()
        await api.logout()
        KeychainStore.delete(Self.tokenKey)
        phase = .setup
        me = nil
        activity=[:]
        partners = []
        homeLayout = .standard; homeRevision = 0
        records = []; deletedRecordIDs=[]; archiveKinds=[];fullArchives=[];fullFarts=false;thoughtHistory=[];lastOpened=[:];openedRecords=[];storageByUser=[:]
        farts = []
        studio.discard()
        showingFartRecorder = false
        showingEvening=false
        notificationDestination=nil
        thoughts = [:]
        DraftText.shared.clear()
        queuedPresenceTask?.cancel()
        location.stop()
        storageUsedBytes = 0
        features = nil
        lastSync = nil
        pollTask?.cancel()
        AppCache.clear()
        ChatStore.shared.signOut()
        AvatarStore.shared.signOut()
        SurroundingsService.shared.signOut()
        LoveNotesService.shared.reset()
        WidgetSharedStore.clearPendingThoughts()
        WidgetSharedStore.saveSnapshot(WidgetSnapshot())
        lastWidgetContent=nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Most syncs bring nothing new. Writing the same values again would redraw every open page for nothing.
    private func keep<Value: Equatable>(_ path: ReferenceWritableKeyPath<AppState, Value>, _ value: Value) { if self[keyPath: path] != value { self[keyPath: path] = value } }
    /// What the waiting chat request brought. Only the values that changed are touched, so nothing else is drawn again.
    func adopt(_ live: ChatLiveParts, first: Bool) {
        guard phase == .authenticated else { return }
        if let people = live.people {
            keep(\.me, people.me)
            // Position, battery and the rest come in their own part.
            keep(\.partners, people.partners.map { person in var person = person; if person.presence == nil { person.presence = partners.first { $0.id == person.id }?.presence }; return person })
            if features?.avatarEnabled == true { AvatarStore.shared.adopt(me: people.me, partner: people.partners.first, api: api) }
        }
        if let presence = live.presence, !partners.isEmpty, partners[0].presence != presence { partners[0].presence = presence }
        if let mine = live.mine { keep(\.myStatus, mine) }
        if let value = live.activity { keep(\.activity, value.activity); keep(\.lastOpened, value.lastOpened) }
        if let value = live.storage { keep(\.storageByUser, value) }
        if let value = live.care { CareCenter.shared.adopt(value) }
        if let value = live.sleep { SleepCenter.shared.app = self; SleepCenter.shared.adopt(value) }
        if let value = live.server { ConnectionState.shared.adopt(value) }
        if let value = live.homes { HomeShareCenter.shared.app = self; HomeShareCenter.shared.adopt(value) }
        if let value = live.duet { DuetCenter.shared.adopt(value) }
        if let value = live.effects { EffectCenter.shared.app = self; EffectCenter.shared.adopt(value) }
        if let value = live.notice { NoticeCenter.shared.app = self; NoticeCenter.shared.adopt(value) }
        if live.presence != nil || live.mine != nil { NapCenter.shared.app = self; NapCenter.shared.look() }
        if live.people != nil || live.presence != nil { updateWidgetSnapshot() }
        // Whether these are new or only unknown yet: right after a full comparison nothing has to be loaded again.
        if first, lastSync.map({ Date.now.timeIntervalSince($0) < 3 }) ?? true { return }
        if live.farts != nil { Task { await refreshFarts() } }
        if live.rest != nil { if isSyncing { syncAgain = true } else { Task { await syncNow(showErrors: false) } } }
    }
    #if DEBUG
    func pretend(_ nap: PresencePayload.Nap) { if !partners.isEmpty { partners[0].presence?.nap = nap } }
    #endif
    func lineBroke() { for id in activity.keys where activity[id]?.online != nil { activity[id]?.online = nil } }
    /// Newer states of recordings that came along with their card in the chat.
    func adopt(clips: [FartClip]) {
        for clip in clips { if let index = farts.firstIndex(where: { $0.id == clip.id }), farts[index] != clip, (clip.revision ?? 0) >= (farts[index].revision ?? 0) { farts[index] = clip } }
    }
    /// Whether the older recordings are here as well, not only the newest.
    @ObservationIgnored private var fullFarts = false
    private func freshen(_ page: [FartClip]) {
        let known = Set(page.map(\.id)), oldest = page.last?.createdAt ?? ""
        keep(\.farts, page + farts.filter { !known.contains($0.id) && !page.isEmpty && $0.createdAt < oldest })
    }
    private func refreshFarts() async {
        if fartArchiveVisible { await loadFartArchive(); return }
        let revision = sessionRevision
        guard let page = try? await api.newestFarts(), revision == sessionRevision else { return }
        freshen(page)
    }
    /// Something changed while a comparison was already running: it may have missed it, so one more follows.
    @ObservationIgnored private var syncAgain = false
    @discardableResult
    func syncNow(showErrors: Bool = true) async -> Bool {
        guard phase == .authenticated, !isSyncing else { return false }
        isSyncing = true
        let revision = sessionRevision
        let syncAPI = api.sessionCopy()
        syncAgain = false
        defer { isSyncing = false; if syncAgain { syncAgain = false; Task { await syncNow(showErrors: false) } } }
        do {
            try await syncAPI.checkCompatibility()
            let snapshot = try await syncAPI.bootstrap()
            guard revision == sessionRevision else { return false }
            keep(\.me, snapshot.me)
            // First of all: the settings backup must know what this server can keep.
            keep(\.features, snapshot.features); Pulse.supported = snapshot.features.pulseEnabled == true; ConnectionState.shared.good()
            acceptQuickCaptureRequest()
            CinemaCoordinator.shared.configure(app:self)
            await SettingsBackup.shared.sync(app:self)
            guard revision == sessionRevision else { return false }
            if let server=profile?.baseURL{LocalFartStore.shared.configure(server:server,userID:snapshot.me.id)}
            setupJourney.check(profile: profile, userID: snapshot.me.id)
            keep(\.partners, snapshot.partners)
            if snapshot.features.avatarEnabled == true { AvatarStore.shared.adopt(me: snapshot.me, partner: snapshot.partners.first, api: api) }
            Task{await refreshNearbySearch()}
            keep(\.activity, snapshot.activity ?? [:]); FartEars.app = self; FartEars.tell(); VoiceEars.app = self; VoiceEars.tell(); CareCenter.shared.app = self
            keep(\.myStatus, snapshot.myPresence)
            if let preferences = snapshot.preferences { applyPreferences(preferences) }
            let snapshotIDs=Set(snapshot.records.map(\.id));let deleted=Set(snapshot.deletedRecordIDs ?? [])
            deletedRecordIDs.formUnion(deleted)
            let history=records.filter{archiveKinds.contains($0.kind) && !snapshotIDs.contains($0.id) && !deletedRecordIDs.contains($0.id)}
            keep(\.records, snapshot.records.filter { !deletedRecordIDs.contains($0.id) } + history)
            dismissRecalledPhotoRequest(); hurryPhotoWish(ask: false)
            if fullFarts, let newest = snapshot.farts { freshen(newest) } else { keep(\.farts, snapshot.farts ?? []) }
            keep(\.thoughts, snapshot.thoughts)
            keep(\.serverLocalDay, snapshot.localDay)
            keep(\.storageUsedBytes, snapshot.storageUsedBytes)
            keep(\.storageByUser, snapshot.storageByUser ?? [:])
            keep(\.thoughtHistory, snapshot.thoughtHistory ?? [])
            keep(\.lastOpened, snapshot.lastOpened ?? [:])
            keep(\.openedRecords, snapshot.openedRecords ?? [])
            LoveNotesService.adopt(address: snapshot.features.widgetURL, base: profile?.baseURL)
            Task { await LoveNotesService.shared.refresh(app: self) }
            if let question = snapshot.dailyQuestion { dailyQuestion = question }
            WalkieService.shared.attach(self); CallCenter.shared.attach(self)
            if UIApplication.shared.applicationState == .active { WalkieService.shared.refresh() }
            lastSync = .now
            connectionMessage = "Gerade synchronisiert"
            synchronizeGeofences()
            await process(snapshot.commands, events: snapshot.events)
            guard revision == sessionRevision else { return false }
            await scheduleSharedReminders()
            await drainWidgetThoughts()
            guard revision == sessionRevision else { return false }
            updateWidgetSnapshot()
            await updateLiveActivity()
            guard revision == sessionRevision else { return false }
            persistCache()
            shareAccess(); ChatStore.shared.attach(self); await ChatStore.shared.refresh()
            if health.sharingEnabled, Date.now.timeIntervalSince(lastHealthRefresh)>60 { await health.refresh(); lastHealthRefresh = .now }
            queuePresenceUpload(force: true)
            await PlannerService.shared.reconcile(app: self)
            if pendingQuickCapture == nil, !setupJourney.presented, !showingFartRecorder, pendingSweet==nil,pendingPhotoRequest==nil,UserDefaults.standard.string(forKey:"rjlove.changelog-seen") != RJVersion.app { showingChangelog = true }
            presentPendingNotification()
            offerForegroundMoments()
            return true
        } catch let issue as UpdateRequirement {
            guard revision == sessionRevision else { return false }
            connectionMessage = issue.localizedDescription
            return false
        } catch let error as APIClientError {
            guard revision == sessionRevision else { return false }
            if case .server(let status, _) = error, status == 401 {
                // Expiration is not an explicit logout: keep offline data and local drafts.
                sessionRevision = UUID()
                // What the server no longer takes must not be offered again. A newer one from another device stays.
                if let old = KeychainStore.get(Self.tokenKey) { for kept in CloudLogin.all() where kept.token == old { CloudLogin.remove(kept.id) } }
                KeychainStore.delete(Self.tokenKey)
                pollTask?.cancel(); pollTask=nil
                phase = .setup
                showingFartRecorder=false
                me=nil; partners=[]
                if let profile, let url=Self.normalizedServerURL(profile.baseURL) { api.configure(baseURL:url,token:nil) }
                connectionMessage = "Sitzung abgelaufen. Bitte erneut anmelden; eure Daten bleiben erhalten."
                return false
            }
            connectionMessage = "Offline · Daten bleiben erhalten"
            ConnectionState.shared.failed(error)
            if showErrors { alert = AppAlert(title: "Synchronisierung fehlgeschlagen", message: error.localizedDescription) }
            DebugLogger.shared.log("Sync: \(error.localizedDescription)", category: "Server")
            return false
        } catch {
            connectionMessage = "Offline · Daten bleiben erhalten"
            ConnectionState.shared.failed(error)
            if showErrors { alert = AppAlert(title: "Synchronisierung fehlgeschlagen", message: error.localizedDescription) }
            return false
        }
    }

    func sendThought() async {
        _ = WidgetSharedStore.addPendingThought()
        updateWidgetSnapshot()
        Haptics.success()
        await drainWidgetThoughts()
        if WidgetSharedStore.pendingThoughts() > 0 {
            connectionMessage = "Offline · Herzgedanke vorgemerkt"
        }
        updateWidgetSnapshot()
        persistCache()
    }

    /// Always a fresh recording. Only a recording that could not be sent is opened again as it was.
    func openFartRecorder(unsent: Bool = false) {
        quickFartRecording = !unsent
        showingFartRecorder = true
    }
    func loadFartArchive() async {
        guard !loadingFartArchive else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return }
        #endif
        loadingFartArchive = true; defer { loadingFartArchive = false }
        do {
            // The newest at once, everything further back once and quietly. Afterwards only when the number no longer fits.
            let revision = sessionRevision, page = try await api.fartPage(limit: 60)
            guard revision == sessionRevision else { return }
            freshen(page.clips)
            if fullFarts, let total = page.total, total == farts.count { return }
            let all = try await api.loadFartArchive()
            guard revision == sessionRevision else { return }
            keep(\.farts, all); fullFarts = true
        }
        catch { if !Task.isCancelled && !(error is CancellationError) { alert = AppAlert(title: "Archiv konnte nicht geladen werden", message: error.localizedDescription) } }
    }
    private func receiveFart(_ clip: FartClip) {
        farts.removeAll { $0.id == clip.id }; farts.insert(clip, at: 0)
        farts.sort { $0.createdAt > $1.createdAt }
        persistCache()
    }
    func shareFart(title: String, caption: String, category: String, includeLocation: Bool = true, situation: String = "alltag") async -> Bool {
        do {
            guard let draft = studio.draft else { return false }
            guard draft.ownerID == me?.id else { studio.discard(); return false }
            let data = try Data(contentsOf: draft.url)
            let body = FartUpload(id: draft.id, title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Ein kleines Meisterwerk" : title, caption: caption, category: category, duration: draft.duration, waveform: draft.waveform, recordedAt: draft.recordedAt, location: includeLocation ? draft.location : nil, situation: situation, audioBase64: data.base64EncodedString())
            receiveFart(try await api.uploadFart(body))
            studio.discard(); Haptics.success()
            return true
        } catch { studio.keepUnsent(); alert = AppAlert(title: "Duftpost wartet noch", message: error.localizedDescription + " Deine lokale Aufnahme bleibt erhalten."); return false }
    }
    func removeFartLocation(_ clip: FartClip) async {
        do { receiveFart(try await api.removeFartLocation(id: clip.id)) }
        catch { alert = AppAlert(title: "Aufnahmeort entfernen",message: error.localizedDescription) }
    }
    func editFart(_ body: FartUpload) async throws {
        receiveFart(try await api.editFart(body)); studio.stopPlayback(); Haptics.success()
    }
    func rateFart(_ clip: FartClip, overall: Int, power: Int, style: Int, comment: String) async -> Bool {
        do { receiveFart(try await api.rateFart(id: clip.id, overall: overall, power: power, style: style, comment: comment)); Haptics.success(); return true }
        catch { alert = AppAlert(title: "Bewertung", message: error.localizedDescription); return false }
    }
    func reactToFart(_ clip: FartClip, emoji: String) async {
        do { receiveFart(try await api.reactToFart(id: clip.id, emoji: emoji)) }
        catch { alert = AppAlert(title: "Reaktion", message: error.localizedDescription) }
    }
    func deleteFart(_ clip: FartClip) async {
        do { try await api.deleteFart(id: clip.id); farts.removeAll { $0.id == clip.id }; studio.stopPlayback(); persistCache() }
        catch { alert = AppAlert(title: "Löschen", message: error.localizedDescription) }
    }

    func sendWake(message: String, dueAt: Date = .now.addingTimeInterval(2), repeatUntilAck: Bool = false) async -> Bool {
        guard let partner else { return false }
        do {
            _ = try await api.sendWake(targetID: partner.id, message: message, dueAt: dueAt, repeatUntilAck: repeatUntilAck)
            Haptics.success()
            return true
        } catch {
            alert = AppAlert(title: "Weckruf nicht gesendet", message: error.localizedDescription)
            return false
        }
    }

    func saveRecord(id: String? = nil, kind: RecordKind, payload: RecordPayload) async -> SharedRecord? {
        do {
            let record = try await api.upsertRecord(id: id ?? UUID().uuidString, kind: kind, payload: payload)
            records.removeAll { $0.id == record.id }
            records.insert(record, at: 0)
            synchronizeGeofences()
            updateWidgetSnapshot()
            if kind == .reminder { await scheduleSharedReminders() }; if [.calendar,.milestone,.reminder].contains(kind) { await PlannerService.shared.reconcile(app: self) }
            persistCache()
            Haptics.success()
            return record
        } catch {
            alert = AppAlert(title: "Speichern fehlgeschlagen", message: error.localizedDescription)
            return nil
        }
    }

    func removeRecord(_ record: SharedRecord) async throws {
        do { try await api.deleteRecord(id: record.id) }
        catch let issue as APIClientError {
            if case .server(let status,_) = issue,status == 404 { /* Already removed on the other device. */ }
            else { throw issue }
        }
        deletedRecordIDs.insert(record.id)
        records.removeAll { $0.id == record.id }
        MomentPreviewCache.shared.remove(key: record.id + record.updatedAt)
        alarms.cancel(id: record.id)
        synchronizeGeofences()
        updateWidgetSnapshot()
        persistCache()
        Haptics.success()
    }
    func deleteRecord(_ record: SharedRecord) async -> Bool {
        do { try await removeRecord(record); return true }
        catch { alert = AppAlert(title: "Löschen fehlgeschlagen",message: error.localizedDescription); return false }
    }

    func registerDeviceToken(_ token: String) async {
        guard phase == .authenticated else { return }
        do {
            let environment = SigningProfile.current.pushEnvironment
            try await api.registerDevice(token: token, deviceID: deviceID, environment: environment)
            PushRegistrationStatus.shared.error = nil
            DebugLogger.shared.log("APNs-Gerät registriert", category: "Push")
        } catch {
            PushRegistrationStatus.shared.error = error.localizedDescription
            DebugLogger.shared.log("APNs-Gerät: \(error.localizedDescription)", category: "Push")
        }
    }

    func queuePresenceUpload(force: Bool = false) {
        queuedPresenceTask?.cancel()
        let interval:Double = UIApplication.shared.applicationState == .active ? 8:30
        let dying = deviceStatus.batteryLevel.map { $0 <= 5 } == true && deviceStatus.batteryState == "unplugged"  // the last words must not wait
        let delay = force || dying && Date.now.timeIntervalSince(lastPresenceUpload) > 3 ? 0.0 : max(0, interval - Date.now.timeIntervalSince(lastPresenceUpload))
        queuedPresenceTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            await self?.uploadPresence()
        }
    }

    func setStatus(text: String, hours: Int, quiet: Bool, radioPause: Bool? = nil, radioMessage: String = "") async -> Bool {
        do {
            let duration=min(features?.avatarEnabled == true ? 24:8,max(0,hours))
            let deadline=duration>0 ? Date.now.addingTimeInterval(Double(duration)*3600).rjISO8601 : ""
            // Quiet time ends after eight hours at the latest, even if the words stay longer.
            let rest=deadline.isEmpty || duration>8 ? Date.now.addingTimeInterval(28800).rjISO8601:deadline
            var body=["status_message":String(text.prefix(120)), "status_expires_at":deadline, "dnd_until":quiet ? rest:""]
            // Left out, a running radio break simply continues.
            if let radioPause {body["radio_pause_until"]=radioPause ? rest:"";body["radio_pause_message"]=String(radioMessage.prefix(120))}
            _ = try await api.execute(try api.request(path:"/v1/status",method:"POST",body:JSONEncoder().encode(body)),as:EmptyResponse.self)
            statusMessage=text
            _ = await syncNow(showErrors:false)
            await RadioService.shared.refresh()
            return true
        } catch { alert=AppAlert(title:"Status nicht geteilt",message:error.localizedDescription); return false }
    }
    /// A radio break, on its own or together with quiet time. `minutes` 0 ends it.
    func pauseRadio(minutes: Int, message: String, quiet: Bool) async -> Bool {
        do {
            let until=minutes>0 ? Date.now.addingTimeInterval(Double(min(480,minutes))*60).rjISO8601:""
            var body=["status_message":myStatus==nil ? statusMessage:myStatus?.visibleStatus ?? "","status_expires_at":myStatus?.statusExpiresAt ?? "","radio_pause_until":until,"radio_pause_message":String(message.prefix(120))]
            body["dnd_until"]=minutes>0 ? (quiet ? until:myStatus?.isQuiet==true ? myStatus?.dndUntil ?? "":""):quiet ? "":myStatus?.isQuiet==true ? myStatus?.dndUntil ?? "":""
            _ = try await api.execute(try api.request(path:"/v1/status",method:"POST",body:JSONEncoder().encode(body)),as:EmptyResponse.self)
            await RadioService.shared.refresh()
            _ = await syncNow(showErrors:false)
            Haptics.success();return true
        } catch { alert=AppAlert(title:"Funkpause nicht gespeichert",message:error.localizedDescription); return false }
    }
    func uploadPresence() async {
        guard phase == .authenticated else { return }
        var payload = PresencePayload()
        if location.sharingEnabled, let value = location.lastLocation {
            payload.latitude = value.coordinate.latitude
            payload.longitude = value.coordinate.longitude
            payload.horizontalAccuracy = value.horizontalAccuracy
            payload.altitude = value.altitude
            payload.verticalAccuracy = value.verticalAccuracy > 0 ? value.verticalAccuracy : nil
            payload.building = FloorSense.shared.building
            payload.speed = value.speed >= 0 ? value.speed : nil
            payload.course = value.course >= 0 ? value.course : nil
            payload.locationTimestamp = value.timestamp.rjISO8601
        }
        payload.locationSharing = location.sharingEnabled
        payload.permissions = PhoneReport.current()
        payload.batteryLevel = deviceStatus.batteryLevel
        payload.batteryState = deviceStatus.batteryState
        payload.lowPowerMode = deviceStatus.lowPowerMode
        payload.networkType = deviceStatus.networkType
        payload.networkDetail = deviceStatus.networkDetail; payload.linkQuality = deviceStatus.reception?.rawValue
        payload.wifiName = shareWiFiName ? deviceStatus.wifiName : nil
        payload.motion = deviceStatus.motion
        payload.motionConfidence=deviceStatus.motionConfidence
        payload.motionUpdatedAt=deviceStatus.motionUpdatedAt?.rjISO8601
        if health.sharingEnabled {
            payload.steps = health.shareActivity ? health.steps : nil
            payload.sleepMinutes = health.shareSleep ? health.sleepMinutes : nil
            payload.sleepScore = health.shareSleep ? health.sleepScore : nil
            payload.healthMetrics = health.sharedMetrics
            payload.healthMetricDates = health.sharedMetricDates
            // Newer servers get whole nights on their own way, see SleepCenter.
            payload.sleepSummary = health.shareSleep && features?.sleepEnabled != true ? health.sleepSummary:nil
            payload.healthUpdatedAt = health.lastUpdated?.rjISO8601
        }
        payload.focused = FocusService.shared.refresh()
        AudioRouteService.shared.refresh()
        if AudioRouteService.shared.share { payload.audio = AudioRouteService.shared.route }
        payload.music = AudioRouteService.shared.music
        payload.appState = UIApplication.shared.applicationState == .active ? "foreground":"background"
        payload.statusMessage = statusMessage
        payload.deviceName = UIDevice.current.model
        payload.iosVersion = UIDevice.current.systemVersion; payload.thermal = Warmth.now.rawValue
        payload.appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        do {
            let answer = try await api.postPresence(payload)
            location.setLive(until: answer.liveUntil?.rjDate)
            lastPresenceUpload = .now
            Pulse.shared.reported(); await Pulse.shared.handIn(api)
        } catch {
            DebugLogger.shared.log("Status-Upload: \(error.localizedDescription)", category: "Server")
        }
    }

    /// The chat hears of it first, often before the next full sync.
    func partnerOffline(_ value: PresencePayload.Offline?) {
        guard !partners.isEmpty, partners[0].presence != nil, partners[0].presence?.offline != value else { return }
        partners[0].presence?.offline = value
    }
    /// Empty brings back the real name. Only this person sees the nickname.
    func setNickname(_ name: String) async throws {
        struct Answer: Decodable { let display_name: String; let nickname: String? }
        guard !partners.isEmpty else { return }
        let answer: Answer
        if ProcessInfo.processInfo.arguments.contains("--preview") { answer = .init(display_name: name.isEmpty ? partners[0].realName ?? partners[0].displayName : name, nickname: name.isEmpty ? nil : name) }
        else { answer = try await api.execute(try api.request(path: "/v1/nickname", method: "POST", body: JSONSerialization.data(withJSONObject: ["name": name])), as: Answer.self) }
        let real = partners[0].realName ?? partners[0].displayName
        partners[0].displayName = answer.display_name; partners[0].realName = answer.nickname == nil ? nil : real
        updateWidgetSnapshot(); _ = await syncNow(showErrors: false)
    }
    func receivePartnerPresence(_ presence: PresencePayload) {
        guard !partners.isEmpty else { return }
        partners[0].presence = presence
        updateWidgetSnapshot()
    }

    func didReadChangelog() {
        UserDefaults.standard.set(RJVersion.app,forKey:"rjlove.changelog-seen")
        showingChangelog = false
    }
    /// The partner already uses a newer RJ Love. Asked once per opening of the app, until it is installed.
    var newerVersion: String? {
        guard let latest=features?.latestAppVersion,latest.split(separator:".").count==3,RJVersion.older(RJVersion.app,than:latest) else {return nil}
        return latest
    }
    private var updateDue: Bool {
        guard let version=newerVersion,updateOffered != version else {return false}
        updateOffered=version;return true
    }
    private var updateOffered:String? {
        get {updateOfferedDay==WidgetSharedStore.localDayStamp() ? updateOfferedVersion:nil}
        set {updateOfferedVersion=newValue;updateOfferedDay=WidgetSharedStore.localDayStamp()}
    }
    @ObservationIgnored private var askingSiri = false
    /// Nothing else lies over the chat and nobody wants to be left alone.
    private var nothingAbove: Bool {
        notificationDestination == nil && pendingNotificationRoute == nil && UIApplication.shared.applicationState == .active && !showingChangelog && !showingSearch && !showingWake
            && !showingStatus && !showingHealthUpgrade && !showingSleepIntro && !showingHomeIntro && !showingDiagnosis && !showingPermissionReminder && !showingUpdate && !showingInvite && !showingEvening
            && myStatus?.isQuiet != true && !setupJourney.presented && !showingFartRecorder && pendingSweet == nil && pendingPhotoRequest == nil
    }
    private var openPhotoWish: SharedRecord? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey:"rjlove.instant-enabled") == nil || defaults.bool(forKey:"rjlove.instant-enabled") else { return nil }
        return incomingPhotoRequests.first { !Self.photoRequestSkipped($0.id) }
    }
    @ObservationIgnored private var hurrying = false
    /// Somebody tapped the reminder of a photo wish.
    nonisolated(unsafe) static var wishTapped = Date.distantPast
    /// Straight to the camera; the gallery only when no wish is open any more.
    private func answerPhotoWish() {
        incomingPhotoRequests.forEach { UserDefaults.standard.removeObject(forKey: "rjlove.photo-skip." + $0.id) }
        if let wish = incomingPhotoRequests.first { pendingPhotoRequest = wish; return }
        Task {
            _ = try? await refreshPhotoRequests()
            if let wish = incomingPhotoRequests.first { pendingPhotoRequest = wish } else { InstantCamera.shared.stop(); open(.instant) }
        }
    }
    /// A photo wish opens the camera at once. The full sync takes seconds, this question only one short answer.
    func hurryPhotoWish(ask: Bool = true) {
        guard phase == .authenticated, !hurrying, nothingAbove, setupJourney.finished, UserDefaults.standard.string(forKey:"rjlove.changelog-seen") == RJVersion.app else { return }
        if let wish = openPhotoWish { pendingPhotoRequest = wish; return }
        guard ask else { return }
        hurrying = true
        Task {
            defer { hurrying = false }
            guard (try? await refreshPhotoRequests()) != nil, nothingAbove, let wish = openPhotoWish else { return }
            pendingPhotoRequest = wish
        }
    }
    func offerForegroundMoments() {
        guard !askingSiri else { return }
        if pendingQuickCapture != nil { acceptQuickCaptureRequest(); return }
        presentPendingNotification()
        guard nothingAbove else { return }
        // A new iPhone goes through the setup first; nothing else may take its place.
        guard setupJourney.finished || ProcessInfo.processInfo.arguments.contains("--preview") else { return }
        let defaults = UserDefaults.standard
        if defaults.string(forKey:"rjlove.changelog-seen") != RJVersion.app {showingChangelog=true;return}
        if updateDue {showingUpdate=true;return}
        if SleepCenter.shared.introDue {showingSleepIntro=true;return}
        if HomeShareCenter.shared.introDue {showingHomeIntro=true;return}
        // Asked once, and only when the server can keep the answer. iOS itself asks only after a yes here.
        if features?.surroundingsEnabled == true, !SurroundingsService.asked, partner != nil {showingInvite=true;return}
        CelebrationStage.shared.look()
        DuetCenter.shared.look()
        if CelebrationStage.shared.show != nil || DuetCenter.shared.shown {return}
        // Asked once. Whoever says later finds it in the profile.
        if CareCenter.shared.enabled, CareCenter.shared.known, CareCenter.shared.myBirthday == nil, !defaults.bool(forKey:"rjlove.birthday-asked") {defaults.set(true,forKey:"rjlove.birthday-asked");CelebrationStage.shared.askingBirthday=true;return}
        // Without this question iOS never offers RJ Love when somebody writes with Siri. Asked once; the settings have it too.
        if INPreferences.siriAuthorizationStatus() == .notDetermined, SiriPeople.partner != nil, !defaults.bool(forKey:"rjlove.siri-asked"), !ProcessInfo.processInfo.arguments.contains("--preview") {
            defaults.set(true,forKey:"rjlove.siri-asked"); askingSiri = true
            INPreferences.requestSiriAuthorization { _ in Task { @MainActor [weak self] in self?.askingSiri = false; SiriPeople.teach(); self?.offerForegroundMoments() } }
            return
        }
        if permissionReminderDue {defaults.set(Date.now,forKey:Self.permissionAskedKey);showingPermissionReminder=true;return}
        if health.needsExpandedAccess {showingHealthUpgrade=true;return}
        if defaults.object(forKey:"rjlove.sweet-autoplay") == nil || defaults.bool(forKey:"rjlove.sweet-autoplay") {
            pendingSweet = records.filter { $0.kind == .chat && $0.ownerID != me?.id && $0.payload.autoplay == true }.sorted { $0.createdAt < $1.createdAt }.first { record in !openedRecords.contains { $0.recordID == record.id && $0.userID == me?.id } && !defaults.bool(forKey:"rjlove.opened."+record.id) }
        }
        if pendingSweet == nil { pendingPhotoRequest = openPhotoWish }
        if pendingSweet==nil,pendingPhotoRequest==nil,path.isEmpty,Date.now.timeIntervalSince(activeSince)<20,DraftText.shared.text.isEmpty,
           UserDefaults.standard.object(forKey:"rjlove.evening-auto") == nil || UserDefaults.standard.bool(forKey:"rjlove.evening-auto"),
           Calendar.current.component(.hour,from:.now)>=19,
           UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).flatMap(\.windows).first(where:{$0.isKeyWindow})?.rootViewController?.presentedViewController == nil,
           UserDefaults.standard.string(forKey:eveningSeenKey) != JournalDates.key(.now) {
            eveningPresentedDay = .now;showingEvening=true
        }
    }
    private var eveningSeenKey:String {"rjlove.evening-seen."+(profile?.baseURL ?? "")+"."+(me?.id ?? "")}
    func didCloseEvening(){UserDefaults.standard.set(JournalDates.key(eveningPresentedDay),forKey:eveningSeenKey);offerForegroundMoments()}
    func applyPreferences(_ value: UserPreferences) {
        homeLayout = value.dashboard; homeRevision = value.revision
        if let profile, let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: "rjlove.home-layout." + profile.baseURL + "." + profile.username)
        }
    }
    func refreshPhotoRequests() async throws -> PhotoRequestState {
        let state=try await api.photoRequestState()
        records.removeAll{$0.kind == .photo_request && $0.payload.completed != true}
        if let outgoing=state.outgoing {records.removeAll{$0.id==outgoing.id};records.append(outgoing)}
        for request in state.incoming {records.removeAll{$0.id==request.id};records.append(request)}
        dismissRecalledPhotoRequest();persistCache();return state
    }
    private func dismissRecalledPhotoRequest() {
        if let pendingPhotoRequest,!records.contains(where:{$0.id==pendingPhotoRequest.id && $0.kind == .photo_request && $0.payload.completed != true}) {self.pendingPhotoRequest=nil}
    }
    /// Goes out at once and never holds anybody up. Only one wish is open at a time, so a new one takes the place of the old one.
    func wishPhoto(_ title: String) {
        guard !sendingPhotoRequest, let me else { return }
        sendingPhotoRequest = true
        UserDefaults.standard.set(title, forKey: "rjlove.photo-wish-draft")
        let id = UUID().uuidString, before = outgoingPhotoRequest, revision = sessionRevision, now = Date.now.rjISO8601
        records.removeAll { $0.id == before?.id }
        records.insert(SharedRecord(id: id, kind: .photo_request, ownerID: me.id, payload: RecordPayload(title: title, targetID: partner?.id, completed: false), createdAt: now, updatedAt: now), at: 0)
        Task {
            defer { sendingPhotoRequest = false }
            do {
                if let before { try? await api.recallPhotoRequest(id: before.id) }
                let saved: SharedRecord
                // The same number again after a lost answer: the server never makes two wishes of it.
                do { saved = try await api.createPhotoRequest(id: id, title: title) }
                catch {
                    if case APIClientError.server(status: 409, message: _) = error, let open = try await api.photoRequestState().outgoing, open.id != id { try await api.recallPhotoRequest(id: open.id) }
                    else { try await Task.sleep(for: .seconds(1)) }
                    saved = try await api.createPhotoRequest(id: id, title: title)
                }
                guard revision == sessionRevision else { return }
                records.removeAll { $0.id == id }; records.insert(saved, at: 0)
                UserDefaults.standard.removeObject(forKey: "rjlove.photo-wish-draft"); Haptics.success(); persistCache()
            } catch {
                guard revision == sessionRevision else { return }
                records.removeAll { $0.id == id }; _ = try? await refreshPhotoRequests()
                alert = AppAlert(title: "Fotowunsch nicht gesendet", message: error.localizedDescription + "\nDein Text bleibt gespeichert.")
            }
        }
    }
    func nudgePhotoRequest(_ request:SharedRecord) async -> Bool {
        guard !nudgingPhotoRequest,request.ownerID==me?.id else{return false}
        nudgingPhotoRequest=true;defer{nudgingPhotoRequest=false}
        do {
            struct Nudge:Decodable{let nudgedAt:String;enum CodingKeys:String,CodingKey{case nudgedAt="nudged_at"}}
            _ = try await api.execute(try api.request(path:"/v1/photo-requests/\(request.id)/nudge",method:"POST",body:Data("{}".utf8)),as:Nudge.self)
            UserDefaults.standard.set(Date.now,forKey:"rjlove.photo-nudged."+request.id)
            Haptics.success();return true
        } catch {
            _ = try? await refreshPhotoRequests()
            alert=AppAlert(title:"Erinnern",message:error.localizedDescription);return false
        }
    }
    func refreshDailyQuestion() async {
        guard phase == .authenticated else { return }
        if let state = try? await api.dailyQuestion(day: serverLocalDay) { dailyQuestion = state }
    }
    func recallPhotoRequest(_ request:SharedRecord) async -> Bool {
        guard !recallingPhotoRequest,request.ownerID==me?.id else{return false}
        recallingPhotoRequest=true;defer{recallingPhotoRequest=false}
        do {
            try await api.recallPhotoRequest(id:request.id)
            records.removeAll{$0.id==request.id};dismissRecalledPhotoRequest();persistCache();Haptics.success();return true
        }catch{
            _ = try? await refreshPhotoRequests()
            alert=AppAlert(title:"Fotowunsch zurückrufen",message:error.localizedDescription);return false
        }
    }
    func receiveInstantPhoto(_ photo: SharedRecord, requestID: String) {
        records.removeAll { $0.id == photo.id }; records.insert(photo, at: 0)
        if let index = records.firstIndex(where: { $0.id == requestID }) { records[index].payload.completed = true }
        persistCache()
    }
    /// Lets "Teilen" send from other apps with this sign-in.
    private func shareAccess() {
        guard let profile, let me, let token = KeychainStore.get(Self.tokenKey) else { return }
        ChatAccess.leaveMark()
        ChatAccess.save(.init(base: profile.baseURL, token: token, userID: me.id, ready: features?.messengerEnabled == true))
        PhoneWatchLink.shared.tell()
    }
    func markOpened(_ record: SharedRecord) async {
        UserDefaults.standard.set(true,forKey:"rjlove.opened."+record.id)
        try? await api.markOpened(id:record.id)
    }
    func loadRecordArchive(kind: RecordKind) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview"), !ProcessInfo.processInfo.arguments.contains("--ui-test-server"){return}
        #endif
        do {
            // The newest are there at once. What lies further back follows once, quietly; after that only what is new is asked for.
            var offset = 0, first = true, fresh: [SharedRecord] = []
            while true {
                let page = try await api.recordArchive(kind: kind, offset: offset)
                try Task.checkCancellation()
                fresh += page; offset += page.count
                if first || page.count < 200 {
                    let known = Set(fresh.map(\.id)), oldest = fresh.last?.createdAt ?? "", all = page.count < 200
                    let older = all ? [] : records.filter { $0.kind == kind && !known.contains($0.id) && $0.createdAt <= oldest }
                    records = records.filter { $0.kind != kind } + fresh.filter { !deletedRecordIDs.contains($0.id) } + older
                }
                if page.count < 200 { archiveKinds.insert(kind); fullArchives.insert(kind); return }
                if first, fullArchives.contains(kind) { return }
                first = false; await Task.yield()
            }
        } catch { if !Task.isCancelled { alert = AppAlert(title:"Archiv",message:error.localizedDescription) } }
    }

    private func configureCallbacks() {
        liveActivity.onPushToken = { [weak self] id, token in
            guard let self, self.phase == .authenticated else { return }
            do { try await self.api.registerLiveActivity(id: id, token: token, environment: SigningProfile.current.pushEnvironment) }
            catch { DebugLogger.shared.log("Live-Push: \(error.localizedDescription)", category: "Push") }
        }
        location.onSharingChanged = { [weak self] in Task { @MainActor in self?.updateWidgetSnapshot();self?.queuePresenceUpload(force:true) } }
        location.onLocation = { [weak self] _ in
            Task { @MainActor in
                // In the background the dedicated uploader sends a small, merged update immediately.
                if UIApplication.shared.applicationState == .active { self?.queuePresenceUpload() }
                self?.updateWidgetSnapshot()
            }
        }
        location.onGeofenceEvent = { [weak self] id, name, event in
            Task { @MainActor in
                guard let self else { return }
                try? await self.api.sendGeofenceEvent(id: id, name: name, event: event)
                await self.syncNow(showErrors: false)
            }
        }
        deviceStatus.onMeaningfulChange = { [weak self] in
            Task { @MainActor in self?.queuePresenceUpload() }
        }
    }

    /// From now on this sign-in survives deleting the app.
    private func keepLogin() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return }
        #endif
        guard phase == .authenticated, !leaving, let profile, let token = KeychainStore.get(Self.tokenKey) else { return }
        UserDefaults.standard.set(false, forKey: CloudLogin.outKey)
        let kept = CloudLogin.Kept(server: profile.baseURL, username: profile.username, token: token, device: deviceID, model: UIDevice.current.model)
        Task.detached(priority: .utility) { CloudLogin.keep(kept) }
    }
    /// The sign-in from the iCloud Keychain, after the app was installed anew. The server still has the last word.
    func resume(_ kept: CloudLogin.Kept) {
        guard phase != .authenticated, Self.normalizedServerURL(kept.server) != nil, (try? KeychainStore.set(kept.token, for: Self.tokenKey)) != nil else { return }
        sessionRevision = UUID()
        UserDefaults.standard.set(kept.device, forKey: Self.deviceIDKey)
        profile = ServerProfile(baseURL: kept.server, username: kept.username); Self.saveProfile(profile!)
        DebugLogger.shared.log("Anmeldung aus dem iCloud-Schlüsselbund", category: "Server")
        restoreSession()
    }
    /// Freshly installed on a new iPhone, iCloud may need a moment until the sign-in arrives.
    func awaitCloudLogin() async {
        for _ in 0..<60 {
            guard phase == .setup, !Task.isCancelled else { return }
            if let kept = CloudLogin.automatic { resume(kept); if phase == .authenticated { await activate() }; return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func restoreSession() {
        if profile == nil, let kept = CloudLogin.automatic { resume(kept); return }
        guard let profile, let url = Self.normalizedServerURL(profile.baseURL) else {
            phase = .setup; connectionMessage = "Server einrichten"; return
        }
        let storedToken: String?
        do { storedToken = try KeychainStore.read(Self.tokenKey) }
        catch {
            phase = .restoring
            connectionMessage = "iPhone entsperren · gespeicherte Anmeldung wird geladen …"
            return
        }
        guard let token = storedToken else {
            phase = .setup
            connectionMessage = "Server einrichten"
            return
        }
        api.configure(baseURL: url, token: token)
        if let data = UserDefaults.standard.data(forKey: "rjlove.home-layout." + profile.baseURL + "." + profile.username),
           let preferences = try? JSONDecoder().decode(UserPreferences.self, from: data) {
            homeLayout = preferences.dashboard; homeRevision = preferences.revision
        }
        if let cached = AppCache.load(matching: profile) {
            apply(cached); ChatStore.shared.attach(self)
        }
        phase = .authenticated
        keepLogin()
        connectionMessage = lastSync == nil ? "Gespeicherte Sitzung" : "Offline-Daten geladen · synchronisiere …"
    }

    func openPendingNotification() {
        guard phase == .authenticated, me != nil, let url = AppDelegate.openedURL else { return }
        AppDelegate.openedURL = nil; handleDeepLink(url)
    }
    func acceptQuickCaptureRequest(){
        guard phase == .authenticated else {return}
        openPendingNotification()
        if let route=WidgetSharedStore.defaults?.string(forKey:"rjlove.route-requested"),let url=URL(string:route) {
            WidgetSharedStore.defaults?.removeObject(forKey:"rjlove.route-requested");handleDeepLink(url)
        }
        if let values=WidgetSharedStore.defaults?.dictionary(forKey:"rjlove.status-requested"),let text=values["text"] as? String {
            WidgetSharedStore.defaults?.removeObject(forKey:"rjlove.status-requested")
            Task { _ = await setStatus(text:text,hours:values["hours"] as? Int ?? 2,quiet:values["quiet"] as? Bool ?? false) }
        }
        if let request = QuickCaptureRequests.pending() {
            pendingQuickCapture = request
            quickCaptureAttempt = UUID()
        }
    }
    /// Called by the mounted main view, independent of network/health work.
    func presentQuickCapture() async {
        guard pendingQuickCapture != nil, phase == .authenticated, me != nil,
              !setupJourney.presented, UIApplication.shared.applicationState == .active else { return }
        if showingFartRecorder {
            quickFartRecording=true
            if studio.hasRecording { acknowledgeQuickCapture() }
            else if let id = me?.id { Task { await studio.start(ownerID: id); if studio.hasRecording { acknowledgeQuickCapture() } } }
            return
        }
        
        showingStatus=false; showingEvening=false; showingChangelog=false; showingHealthUpgrade=false; showingSleepIntro=false; showingHomeIntro=false; showingDiagnosis=false; showingPermissionReminder=false; showingUpdate=false; showingInvite=false; showingSearch=false
        notificationDestination=nil; pendingSweet=nil; pendingPhotoRequest=nil
        alert=nil
        // Wait for actual sheet dismissal instead of presenting two sheets in one frame.
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, phase == .authenticated,
                  UIApplication.shared.applicationState == .active else { return }
            let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
            if root?.presentedViewController == nil {
                openFartRecorder()
                return
            }
        }
    }
    func acknowledgeQuickCapture() {
        if let request = pendingQuickCapture { QuickCaptureRequests.acknowledge(request.id) }
        pendingQuickCapture = nil
    }
    private func observeSystemEvents() {
        notificationTasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .rjNotificationOpened) { self?.openPendingNotification() }
        })

        notificationTasks.append(Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(named: .rjDeviceTokenReceived) {
                guard let token = notification.object as? String else { continue }
                await self?.registerDeviceToken(token)
            }
        })

    }

    private func startPolling() {
        guard phase == .authenticated else { return }
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                // The waiting chat request brings changes by itself. As long as it stands, this is only the safety net.
                for step in 0..<5 {
                    try? await Task.sleep(for: .seconds(step == 0 ? 12 : 6))
                    guard !Task.isCancelled else { return }
                    if !ChatStore.shared.lineStands { break }
                    if step == 3 { break }
                }
                await self?.syncNow(showErrors: false)
            }
        }
    }

    private func process(_ commands: [RemoteCommand], events: [RemoteEvent]) async {
        for event in events {
            // A push test must only arrive through APNs. A poll-generated local
            // notification would falsely suggest that signing/server push works.
            if event.externalDelivery != true, event.kind != "push_test", event.kind != "wake_request", event.kind != "record_photo_request", myStatus?.isQuiet != true { await notifications.scheduleLocal(event: event) }
            try? await api.acknowledgeEvent(id: event.id)
        }
        await CommandDeliveryProcessor.shared.process(commands, api: api, senderName: partner?.displayName ?? "Schatzi")
    }

    private func scheduleSharedReminders() async {
        guard let myID = me?.id else { return }
        await alarms.reconcile(
            reminders: reminders,
            myID: myID,
            senderName: partner?.displayName ?? "Schatzi"
        )
    }

    private func drainWidgetThoughts() async {
        var sent = 0
        while WidgetSharedStore.pendingThoughts() > 0, sent < 20 {
            do {
                guard let pending = WidgetSharedStore.nextPendingThought() else{break}
                let response = try await api.sendThought(id:pending.id, occurredAt:pending.occurredAt)
                if response.day == serverLocalDay, let myID = me?.id { thoughts[myID] = max(thoughts[myID] ?? 0,response.count) }
                if let id=response.id,let received=response.receivedAt,!thoughtHistory.contains(where:{$0.id==id}) {thoughtHistory.insert(ThoughtEvent(id:id,userID:me?.id ?? "",occurredAt:response.occurredAt,receivedAt:received),at:0)}
                _ = WidgetSharedStore.consumePendingThought(id:pending.id)
                sent += 1
            } catch {
                break
            }
        }
    }

    @ObservationIgnored private var taughtPerson: SiriPeople.Person?
    /// Once per start and name: Siri then knows whom one writes to in RJ Love.
    private func teachChatIndex() {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, *), let person = SiriPeople.partner, person != taughtPerson else { return }
        taughtPerson = person; Task(priority: .utility) { await ChatIndex.teach() }
        #endif
    }
    private func updateWidgetSnapshot() {
        if let partner { SiriPeople.know(id: partner.id, name: partner.displayName, other: partner.realName) }
        teachChatIndex()
        var value = WidgetSnapshot(
            partnerName: partner?.displayName ?? "Schatzi",
            partnerBattery: partner?.presence?.batteryLevel,
            partnerBatteryState: partner?.presence?.batteryState,
            partnerNetwork: partner?.presence?.networkType,
            partnerMotion: partner?.presence?.motion,
            partnerLastSeen: partner?.presence?.updatedAt ?? partner?.presence?.reportedAt,
            myThoughts: myThoughtCount,
            partnerThoughts: partnerThoughtCount,
            lastSync: lastSync?.rjISO8601
        )
        let presence=partner?.presence
        value.locationSharing=presence?.locationSharing==true
        if presence?.locationSharing==true {value.locationUpdatedAt=presence?.locationTimestamp}
        if location.sharingEnabled,(location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse),presence?.locationSharing==true,
           let stamp=presence?.locationTimestamp?.rjDate,abs(stamp.timeIntervalSinceNow)<1800,
           let mine=location.lastLocation,mine.horizontalAccuracy>=0,abs(mine.timestamp.timeIntervalSinceNow)<1800,
           let lat=presence?.latitude,let lon=presence?.longitude,lat.isFinite,lon.isFinite,abs(lat)<=90,abs(lon)<=180 {
            value.distanceMeters=Int(mine.distance(from:CLLocation(latitude:lat,longitude:lon)))
            value.distanceValidUntil=min(stamp,mine.timestamp).addingTimeInterval(1800).rjISO8601
        }
        value.partnerSteps = partner?.presence?.steps
        value.partnerSleepMinutes = partner?.presence?.sleepMinutes
        let countdowns=records.compactMap{LoveCountdown(record:$0)}.sorted{($0.nextDate() ?? .distantFuture)<($1.nextDate() ?? .distantFuture)}
        value.countdowns=countdowns
        let featured=countdowns.first{$0.anniversary} ?? countdowns.first
        value.milestoneTitle=featured?.title
        value.milestoneDate=featured?.nextDate()?.rjISO8601
        WidgetSharedStore.saveSnapshot(value)
        // Reload widgets only when visible content changed (or as a periodic refresh of the
        // relative "last sync" label) instead of on every 12-second poll.
        var comparable=value;comparable.lastSync=nil
        if comparable != lastWidgetContent || Date.now.timeIntervalSince(lastWidgetReload)>600 {
            lastWidgetContent=comparable;lastWidgetReload = .now;PhoneWatchLink.shared.tell()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    @ObservationIgnored private var lastWidgetContent:WidgetSnapshot?
    @ObservationIgnored private var lastWidgetReload=Date.distantPast

    func retainNotificationRecord(_ record: SharedRecord) {
        records.removeAll { $0.id == record.id }
        records.append(record)
        archiveKinds.insert(record.kind)
    }

    private func presentPendingNotification() {
        guard phase == .authenticated, !setupJourney.presented, !showingFartRecorder, pendingQuickCapture == nil, let me, let route = pendingNotificationRoute else { return }
        pendingNotificationRoute = nil
        if let account = route.account, account != me.id {
            alert = AppAlert(title: "Anderes Konto", message: "Diese Mitteilung ist für das andere Konto. Bitte mit dem passenden Konto anmelden.")
            return
        }
        
        showingStatus=false; showingEvening=false; showingChangelog=false; showingHealthUpgrade=false; showingSleepIntro=false; showingHomeIntro=false; showingDiagnosis=false; showingPermissionReminder=false
        pendingSweet=nil; pendingPhotoRequest=nil
        showingSearch=false; showingUpdate=false; showingInvite=false; showingRadio=false
        // Whole pages open in the stack, a single post lies above it.
        let pages: [String: HomeQuickAction] = ["home": .home, "partner": .partner, "planner": .planner, "moments": .moments, "farts": .studio, "poop": .poop, "countdowns": .countdowns, "question": .question, "instant": .instant, "feed": .feed]
        if route.target == "instant", Date.now.timeIntervalSince(Self.wishTapped) < 30 { Self.wishTapped = .distantPast; answerPhotoWish() }
        else if route.target == "chat" { chatJump = route.identifier; openChat() }
        else if route.target == "alarms" { jump(.partner); path = [.setting(.delivery)] }
        else if let page = pages[route.target], route.identifier == nil { jump(page) }
        else { notificationDestination = route }
    }

    func handleDeepLink(_ url: URL) {
        openedLinkAt = .now
        if let route = NotificationRoute(url: url) {
            pendingNotificationRoute=route
            presentPendingNotification()
            return
        }
        guard url.scheme?.lowercased() == "rjlove" else { return }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        switch url.host?.lowercased() {
        case "open": return
        case "poop": jump(.poop)
        case "poop-log": jump(.logPoop)
        case "stop-nearby": nearby.pauseAutomaticSearch(api: api)
        case "cinema", "plex", "youtube": jump(.cinema)
        case "map": jump(.map)
        case "together": jump(.together)
        case "moments", "bereal": jump(.moments)
        case "farts": jump(.studio)
        case "dates": experienceSection = .love; jump(.experience)
        case "record-fart":
            QuickCaptureRequests.enqueue()
            acceptQuickCaptureRequest()
        case "stop-recording":
            studio.finishRecording()
            jump(.studio); quickFartRecording = false; showingFartRecorder = true
        case "funk", "radio": openRadio()
        case "messenger":
            chatStart = query?.first { ["record", "write"].contains($0.name) }?.name
            openChat()
        case "settings": jump(.profile)
        case "health": jump(.health)
        case "sleep": showingSearch = false; notificationDestination = nil; open(AppPlace.sleep)
        case "countdowns": jump(.countdowns)
        case "partner": jump(.partner)
        case "notes", "draw":
            LoveNotesService.shared.composing = url.host?.lowercased() == "draw"; jump(.loveNotes)
        case "timeline":
            jump(.timeline); openedTrip = query?.first { $0.name == "trip" }?.value
        case "update": showingUpdate=true
        case "status": showingStatus=true
        case "diagnosis": showingDiagnosis=true
        case "diary": jump(.diary)
        case "ai", "chat": jump(.aiChat)
        case "group", "groupchat": jump(.groupChat)
        case "home": jump(.home)
        case "search": showingSearch = true
        default: break
        }
    }

    private var partnerNetworkLabel: String? { partner?.presence?.networkType.map { ConnectionLabel.text($0, partner?.presence?.networkDetail) } }
    /// The radio screen brings back the one shared Live Activity without ever adding a second one.
    func showRadioActivity() async {
        // Right after launch the scene needs a moment before iOS accepts a new Live Activity.
        for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(200)) }
        guard phase == .authenticated, !liveActivity.isRunning, UIApplication.shared.applicationState == .active, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if !liveActivity.enabled { UserDefaults.standard.set(true, forKey: "rjlove.live-from-radio") }
        await startLiveActivity()
    }
    /// The switch in the radio. One that only the radio had started goes away with it; your own Live Activity stays.
    func setRadioActivity(_ on: Bool) async {
        LiveActivityService.shared.radioChanged(RadioService.shared.activityState)
        if on { if RadioService.shared.enabled { await showRadioActivity() } }
        else if UserDefaults.standard.bool(forKey: "rjlove.live-from-radio") { UserDefaults.standard.set(false, forKey: "rjlove.live-from-radio"); await liveActivity.stop() }
    }
    var showingRadio = false
    @ObservationIgnored private var openedLinkAt = Date.distantPast
    /// Brings the walkie-talkie back after a transmission or when it was the last open screen.
    func returnToRadio() async {
        for _ in 0..<40 where phase != .authenticated { try? await Task.sleep(for: .milliseconds(250)) }
        guard phase == .authenticated, UIApplication.shared.applicationState == .active, RadioService.shared.shouldOpenScreen() else { return }
        // A tapped notification or link decides itself where to go.
        guard pendingNotificationRoute == nil, notificationDestination == nil, !showingChangelog, Date.now.timeIntervalSince(openedLinkAt) > 4 else { return }
        openRadio()
    }
    /// Opens the walkie-talkie over whatever is on screen.
    func openRadio() {
        guard phase == .authenticated, !setupJourney.presented, !showingFartRecorder, pendingQuickCapture == nil, !RadioService.shared.screenVisible, !showingRadio else { return }
        showingStatus=false; showingEvening=false; showingSearch=false; notificationDestination=nil
        Task { try? await Task.sleep(for: .milliseconds(350)); showingRadio = true }
    }

    func startLiveActivity() async {
        do {
            try await liveActivity.start(partnerName:partner?.displayName ?? "Schatzi",battery:partner?.presence?.batteryLevel,motion:partner?.presence?.motion ?? "Noch kein Status",mine:myThoughtCount,partner:partnerThoughtCount,updatedAt:partner?.presence?.updatedAt?.rjDate,status:partner?.presence?.visibleStatus,quietUntil:partner?.presence?.dndUntil?.rjDate,network:partnerNetworkLabel)
        }catch {alert=AppAlert(title:"Live-Aktivität",message:error.localizedDescription)}
    }

    private func updateLiveActivity() async {
        if liveActivity.enabled, liveActivity.automaticallyResume, !liveActivity.isRunning, UIApplication.shared.applicationState == .active {
            await startLiveActivity()
        }
        guard liveActivity.isRunning else { return }
        await liveActivity.update(
            battery: partner?.presence?.batteryLevel,
            motion: partner?.presence?.motion ?? "Unbekannt",
            mine: myThoughtCount,
            partner: partnerThoughtCount,
            updatedAt: partner?.presence?.updatedAt?.rjDate,
            status: partner?.presence?.visibleStatus,
            quietUntil: partner?.presence?.dndUntil?.rjDate,
            network: partnerNetworkLabel
        )
    }

    private func synchronizeGeofences() {
        guard let myID = me?.id else { return }
        // From 13.11 the server knows the rules. The iPhone only says that a border was crossed, at every place.
        let all = features?.placesEnabled == true
        let places = geofences.compactMap { record -> MonitoredLovePlace? in
            let payload = record.payload
            guard all || payload.targetID == nil || payload.targetID == myID,
                  let latitude = payload.latitude,
                  let longitude = payload.longitude else { return nil }
            return MonitoredLovePlace(
                id: record.id,
                name: payload.name ?? "Gemeinsamer Ort",
                latitude: latitude,
                longitude: longitude,
                radius: payload.radius ?? 100,
                notifyOnEnter: all || payload.notifyOnEnter ?? true,
                notifyOnExit: all || payload.notifyOnExit ?? true
            )
        }
        location.synchronizeGeofences(places)
    }

    private func apply(_ cached: CachedAppSnapshot) {
        me = cached.me
        LocalFartStore.shared.configure(server:cached.profile.baseURL,userID:cached.me.id)
        partners = cached.partners
        activity = cached.activity ?? [:]
        lastOpened = cached.lastOpened ?? [:]
        records = cached.records
        farts = cached.farts ?? []
        thoughts = cached.localDay == WidgetSharedStore.localDayStamp() ? cached.thoughts : [:]
        storageUsedBytes = cached.storageUsedBytes
        features = cached.features
        lastSync = cached.lastSync
        serverLocalDay = cached.localDay
        synchronizeGeofences()
        updateWidgetSnapshot()
    }

    private func persistCache() {
        guard let profile, let me, let features, let lastSync else { return }
        AppCache.save(
            CachedAppSnapshot(
                farts: farts,
                activity:activity,
                lastOpened:lastOpened,
                profile: profile,
                localDay: serverLocalDay,
                me: me,
                partners: partners,
                records: records.map{r in var r=r;if r.kind == .moment,r.payload.imageBase64 != nil{r.payload.imageBase64=nil;r.payload.legacyImage=true};return r},
                thoughts: thoughts,
                storageUsedBytes: storageUsedBytes,
                features: features,
                lastSync: lastSync
            )
        )
    }

    private var deviceID: String {
        if let existing = UserDefaults.standard.string(forKey: Self.deviceIDKey) { return existing }
        let value = UUID().uuidString
        UserDefaults.standard.set(value, forKey: Self.deviceIDKey)
        return value
    }

    static func normalizedServerURL(_ input: String) -> URL? {
        var value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") { value = "http://\(value)" }
        guard let components = URLComponents(string: value),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              components.host != nil,
              let url = components.url else { return nil }
        return url
    }

    private static func loadProfile() -> ServerProfile? {
        guard let data = UserDefaults.standard.data(forKey: profileKey) else { return nil }
        return try? JSONDecoder().decode(ServerProfile.self, from: data)
    }

    private static func saveProfile(_ profile: ServerProfile) {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: profileKey)
    }
}

#if DEBUG
extension AppState {
    func openFromArguments() {
        for argument in ProcessInfo.processInfo.arguments {
            let value = argument.split(separator: "=", maxSplits: 1).last.map(String.init) ?? ""
            if argument.hasPrefix("--seen="), let minutes = Double(value) { activity["partner"] = PartnerActivity(foregroundAt: Date.now.addingTimeInterval(-minutes * 60).rjISO8601, foregroundEndedAt: minutes < 1 ? nil : Date.now.addingTimeInterval(-minutes * 60 + 1).rjISO8601) }
            if argument.hasPrefix("--open="), let page = HomeQuickAction(rawValue: value) { open(page) }
            if argument.hasPrefix("--setting="), let page = SettingsPage(rawValue: value) { open(.setting(page)) }
            if argument.hasPrefix("--shared"), let tab = ChatDetailsView.Tab.allCases.first(where: { $0.key == value }) { open(.shared(tab)) }
            if argument.hasPrefix("--call=") { CallCenter.shared.app = self; CallCenter.shared.pretend(value) }
            if argument == "--calls" { open(AppPlace.calls) }
            if argument == "--hearts" { open(AppPlace.hearts) }
            if argument == "--places" { open(AppPlace.places) }
            if argument == "--facts" { open(.facts) }
            if argument == "--plans" { open(.plans) }
            if argument == "--surprises" { open(.surprises) }
            if argument == "--server-storage" { open(.serverStorage) }
            if argument == "--compare" { open(.compare) }
            if argument == "--invite" { showingInvite = true }
            if argument.hasPrefix("--search") { showingSearch = true }
        }
    }
    func loadPreview() {
        homeLayout = .standard; homeRevision = 0
        if ProcessInfo.processInfo.arguments.contains("--preview-empty-recorder") { studio.discard() }
        for kind in ["old","future"] where ProcessInfo.processInfo.arguments.contains("--preview-"+kind+"-server") {
            api.configure(baseURL: URL(string: "http://127.0.0.1:8787/"+kind)!,token:nil)
            Task { try? await api.checkCompatibility() }
        }
        if ProcessInfo.processInfo.arguments.contains("--preview-draft") { studio.preparePreviewDraft() }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-server") { profile=ServerProfile(baseURL:"http://127.0.0.1:8787",username:"me");api.configure(baseURL: URL(string: "http://127.0.0.1:8787")!, token: "ui-test-token") }
        phase = .authenticated
        me = UserProfile(id: "me", displayName: "Stern", accent: "cyan", storageLimitMB: 0)
        var presence = PresencePayload()
        presence.batteryLevel = 82; presence.batteryState = "unplugged"; presence.networkType = "cellular"; presence.networkDetail = "5G"
        if ProcessInfo.processInfo.arguments.contains("--preview-permissions") {
            presence.locationSharing = true; presence.latitude = 51.4344; presence.longitude = 6.7623; presence.horizontalAccuracy = 20; presence.locationTimestamp = Date.now.addingTimeInterval(-2400).rjISO8601
            presence.permissions = PhonePermissions(location: "when_in_use", precise: true, backgroundLocation: true, notifications: false, microphone: true, backgroundRefresh: true, radio: true, radioReady: true, closed: true, backgroundStartAt: Date.now.addingTimeInterval(-7200).rjISO8601)
        }
        presence.motion = "Zu Fuß"; presence.statusMessage = "Mit dir ist jeder Tag ein bisschen schöner."
        presence.steps = 6840; presence.sleepMinutes = 462; presence.sleepScore = 96
        presence.updatedAt = Date.now.rjISO8601; presence.healthUpdatedAt = Date.now.rjISO8601
        presence.healthMetrics = ["distance_km": 4.6, "active_kcal": 318, "heart_rate": 72, "resting_heart_rate": 61, "hrv_ms": 48, "exercise_minutes": 24, "flights": 7, "oxygen_percent": 98, "respiratory_rate": 15]
        if ProcessInfo.processInfo.arguments.contains("--preview-rich") { PreviewFixtures.enrich(&presence); var mine=presence; mine.batteryLevel=64;mine.networkType="wifi";mine.networkDetail=nil;mine.lowPowerMode=false;mine.focused=false;mine.radioPauseUntil=nil;mine.motion="Stationär"; myStatus=mine }
        // --stale: everything of the other one is several hours old.
        if ProcessInfo.processInfo.arguments.contains("--stale") { presence.updatedAt = Date.now.addingTimeInterval(-9000).rjISO8601; presence.healthUpdatedAt = Date.now.addingTimeInterval(-30_000).rjISO8601; presence.locationTimestamp = Date.now.addingTimeInterval(-15_600).rjISO8601 }
        if let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--preview-connection=") })?.dropFirst(21) { ConnectionState.shared.pretend(value == "offline" ? .offline : value == "stopped" ? .stopped : .silent) }
        if ProcessInfo.processInfo.arguments.contains("--focus") { presence.focused = true }
        if ProcessInfo.processInfo.arguments.contains("--lab-floor") { presence.ride = nil; presence.speed = 0; presence.motion = "Stationär"; presence.altitude = 46; presence.verticalAccuracy = 3; presence.building = .init(level: 3, height: 9, inside: true, sure: true, source: "sensors") }
        if ProcessInfo.processInfo.arguments.contains("--lab-places") { presence.place = .init(id: "00000000-0000-0000-0000-000000000001", name: "Zuhause", kind: "home", since: Date.now.addingTimeInterval(-5400).rjISO8601) }
        if ProcessInfo.processInfo.arguments.contains("--lab-watch") { presence.locationSharing = true; presence.watch = .init(); presence.watch?.apart = true; presence.watch?.worn = true; presence.watch?.since = Date.now.addingTimeInterval(-900).rjISO8601; presence.watch?.battery = 64; presence.watch?.source = "watch"; presence.watch?.choice = "watch" }
        if let words = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--status=") }) { presence.statusMessage = String(words.dropFirst(9)) }
        if let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--offline") }) { presence.offline = .init(since: Date.now.addingTimeInterval(-1500).rjISO8601, sure: !value.hasSuffix("maybe")) }
        if !ProcessInfo.processInfo.arguments.contains("--no-compare") { PreviewFixtures.surroundings() }
        if ProcessInfo.processInfo.arguments.contains("--quiet") { presence.quiet = .init(label: "Ich schlafe gerade 😴", until: Date.now.addingTimeInterval(19000).rjISO8601) }
        if ProcessInfo.processInfo.arguments.contains("--my-quiet") { var mine = myStatus ?? PresencePayload(); mine.quiet = .init(label: "Ruhezeit", until: Date.now.addingTimeInterval(22000).rjISO8601); mine.statusMessage = "😴 Schlafe gerade"; myStatus = mine }
        partners = [PartnerSnapshot(id: "partner", displayName: ProcessInfo.processInfo.arguments.contains("--long-name") ? "Allerliebster Sonnenschein Maximiliane" : "Sonne", accent: "pink", storageLimitMB: 0, presence: presence)]
        SleepCenter.shared.pretend(self)
        if ProcessInfo.processInfo.arguments.contains("--ui-test-server") {
            Task { if let value = try? await api.preferences() { applyPreferences(value) } }
        }
        if ProcessInfo.processInfo.arguments.contains("--preview-instant-camera") {
            pendingPhotoRequest = SharedRecord(id: "CA82F1DB-2379-4A43-8AD0-24AB34D089CE", kind: .photo_request, ownerID: "partner", payload: RecordPayload(title: "Bitte lächeln · UI", targetID: "me", completed: false), createdAt: Date.now.rjISO8601, updatedAt: Date.now.rjISO8601)
        }
        thoughts = ["me": 4, "partner": 7]; lastSync = .now; connectionMessage = "Vorschau"
        let now = Date.now.rjISO8601
        records = [
            SharedRecord(id: UUID().uuidString, kind: .chat, ownerID: "partner", payload: RecordPayload(text: "Ich freue mich schon auf dich. 💗"), createdAt: now, updatedAt: now),
            SharedRecord(id: UUID().uuidString, kind: .chat, ownerID: "me", payload: RecordPayload(text: "Noch einen Spaziergang zusammen, bevor die Sonne untergeht?"), createdAt: now, updatedAt: now),
            SharedRecord(id: UUID().uuidString, kind: .milestone, ownerID: "me", payload: RecordPayload(title: "Unser nächstes Wochenende", startAt: Date.now.addingTimeInterval(3 * 86400).rjISO8601), createdAt: now, updatedAt: now)
        ]
        if !ProcessInfo.processInfo.arguments.contains("--ui-test-server") {
            records += PreviewFixtures.moments()
            var anniversary=RecordPayload(title:"Unser Jahrestag",startAt:(Calendar.current.date(byAdding:.month,value:-5,to:.now) ?? .now).rjISO8601);anniversary.countdownType="anniversary"
            records.append(SharedRecord(id:UUID().uuidString,kind:.milestone,ownerID:"me",payload:anniversary,createdAt:now,updatedAt:now))
            for index in 0..<2{var p=RecordPayload(title:index==0 ? "Heimathafen":"Königlicher Zwischenstopp",text:"Eine kleine Legende im privaten Thronarchiv.");p.emoji=index==0 ? "💩":"👑";p.duration=7+index;p.rating=4;p.capturedAt=now;p.latitude=51.43+Double(index)*0.03;p.longitude=6.76+Double(index)*0.02;p.location="Ein stilles Örtchen";records.append(SharedRecord(id:UUID().uuidString,kind:.poop,ownerID:index==0 ? "me":"partner",payload:p,createdAt:now,updatedAt:now))}
        }
        if ProcessInfo.processInfo.arguments.contains("--lab-places") {
            features?.placesEnabled = true
            for (index, place) in [("Zuhause", "home", 51.2277, 6.7735, 90.0, "Liefergasse 8"), ("Arbeit", "work", 51.2232, 6.7826, 150, "Königsallee 30"), ("Lieblingscafé", "food", 51.2256, 6.7745, 60, "Mertensgasse 11")].enumerated() {
                var p = RecordPayload(name: place.0, latitude: place.2, longitude: place.3, radius: place.4, notifyOnEnter: false, notifyOnExit: false, location: place.5); p.placeKind = place.1
                records.append(SharedRecord(id: "00000000-0000-0000-0000-00000000000\(index + 1)", kind: .geofence, ownerID: "me", payload: p, createdAt: now, updatedAt: now))
            }
            CareCenter.shared.adopt(CareState(places: [.init(id: "00000000-0000-0000-0000-000000000001", name: "Zuhause", latitude: 51.2277, longitude: 6.7735, rules: ["me": PlaceRule(enter: true, exit: false, days: [1, 2, 3, 4, 5], from: "15:00", to: "22:00")])]))
        }
        farts = [
            FartClip(id: "3D1E7C40-93D7-4947-9C0A-BB8A00110762", ownerID: "partner", title: "Ein Hauch von Wochenende", caption: "Klein, aber mit Persönlichkeit.", category: "Liebeslüftchen", duration: 3.2,
                     waveform: (0..<60).map { i in max(0.03, abs(sin(Double(i) * 0.43)) * exp(-abs(Double(i) - 27) / 18)) }, sizeBytes: 32000, createdAt: now,
                     ratings: [FartRating(userID: "me", overall: 5, power: 3, style: 5, comment: "Ein zartes Meisterwerk. 😂", updatedAt: now)], reactions: [FartReaction(userID: "me", emoji: "❤️"), FartReaction(userID: "partner", emoji: "😂")])
        ]
        for index in 0..<24 {
            let date = Calendar.current.date(byAdding: .day, value: -index*15, to: .now)!
            let categories = FartCategory.allCases
            let point: FartLocation? = index%3 == 0 ? FartLocation(latitude: 51.43+Double(index)*0.0008,longitude:6.76+Double(index)*0.001,accuracy:25,capturedAt:date.rjISO8601) : nil
            farts.append(FartClip(id: UUID().uuidString,ownerID:index%2 == 0 ? "me" : "partner",title:["Ein Hauch von Sonntag","Ninja im Flur","Kleines Abendkonzert","Donner überm Sofa"][index%4],caption:"Ein kleiner Insider für uns zwei.",category:categories[index%categories.count].rawValue,duration:Double(index%8+1),waveform:(0..<35).map { abs(sin(Double($0)*0.4)) },sizeBytes:24000,createdAt:date.rjISO8601,ratings:[],reactions:[],recordedAt:date.rjISO8601,location:point,situation:FartSituation.allCases[index%8].rawValue))
        }
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--preview-fart-") }) { jump(.studio) }
        records.append(SharedRecord(id: UUID().uuidString, kind: .coupon, ownerID: "partner", payload: RecordPayload(title: "Eine Massage nur für dich", text: "Mit ganz viel Liebe und ohne auf die Uhr zu schauen.", targetID: "me", completed: false), createdAt: now, updatedAt: now))
        records.append(SharedRecord(id: UUID().uuidString, kind: .gratitude, ownerID: "partner", payload: RecordPayload(title: "Heute mag ich an dir …", text: "Dass ich mit dir über jeden Quatsch lachen kann."), createdAt: now, updatedAt: now))
        if ProcessInfo.processInfo.arguments.contains("--preview-hub") { jump(.together) }
        openFromArguments()
        if ProcessInfo.processInfo.arguments.contains("--preview-chattab") { openChat() }
        if ProcessInfo.processInfo.arguments.contains("--preview-farts") { jump(.studio) }
        if ProcessInfo.processInfo.arguments.contains("--preview-love") { experienceSection = .love; jump(.experience) }
    }
}
#endif


