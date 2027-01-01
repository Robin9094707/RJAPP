import SwiftUI
import WatchKit
import WidgetKit

extension ChatAccess.Account: Equatable { static func == (a: Self, b: Self) -> Bool { a.base == b.base && a.token == b.token && a.userID == b.userID } }

/// One line of the conversation on the watch.
struct WatchRow: Identifiable, Equatable {
    enum Kind: Equatable { case day(String), message(ChatMessage), event(ChatEvent), outgoing(WatchOutgoing) }
    let id: String
    let kind: Kind
    var last = true
    var status: String?
}

struct WatchPage: Decodable {
    struct People: Decodable { let me: UserProfile; let partners: [PartnerSnapshot] }
    struct Activity: Decodable { let activity: [String: PartnerActivity] }
    struct Surprises: Decodable { let mine: [ChatSurprise]; let waiting: [ChatSurprise.Waiting] }
    struct Live: Decodable {
        var people: People?, presence: PresencePayload?, mine: PresencePayload?, activity: Activity?, surprises: Surprises?, farts: String?, rest: String?, care: CareState?, sleep: SleepState?
        enum Key: String, CodingKey { case people, presence, mine, activity, surprises, farts, rest, care, sleep }
        /// One unexpected value must never stop the messages.
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            people = try? box.decodeIfPresent(People.self, forKey: .people); presence = try? box.decodeIfPresent(PresencePayload.self, forKey: .presence); mine = try? box.decodeIfPresent(PresencePayload.self, forKey: .mine)
            activity = try? box.decodeIfPresent(Activity.self, forKey: .activity); surprises = try? box.decodeIfPresent(Surprises.self, forKey: .surprises)
            farts = try? box.decodeIfPresent(String.self, forKey: .farts); rest = try? box.decodeIfPresent(String.self, forKey: .rest); care = try? box.decodeIfPresent(CareState.self, forKey: .care)
            sleep = try? box.decodeIfPresent(SleepState.self, forKey: .sleep)
        }
    }
    let messages: [ChatMessage]
    var replies: [ChatMessage]?, events: [ChatEvent]?
    var seq: Int
    var more: Bool?, reset: Bool?, hasOlder: Bool?, typing: String?, state: String?, unread: Int?, theme: ChatTheme?, live: Live?, liveMarks: [String: String]?, call: CallHint?
    enum CodingKeys: String, CodingKey { case messages, replies, events, seq, more, reset, typing, state, unread, theme, live, call; case hasOlder = "has_older", liveMarks = "live_marks" }
}
/// The parts of the general comparison the watch needs. Everything may be missing.
struct WatchStart: Decodable {
    var me: UserProfile?, partners: [PartnerSnapshot]?, mine: PresencePayload?, thoughts: [String: Int]?, features: ServerFeatures?, farts: [FartClip]?, activity: [String: PartnerActivity]?, localDay: String?
    enum Key: String, CodingKey { case me, partners, thoughts, features, farts, activity; case mine = "my_presence", localDay = "local_day" }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        me = try? box.decodeIfPresent(UserProfile.self, forKey: .me); partners = try? box.decodeIfPresent([PartnerSnapshot].self, forKey: .partners); mine = try? box.decodeIfPresent(PresencePayload.self, forKey: .mine)
        thoughts = try? box.decodeIfPresent([String: Int].self, forKey: .thoughts); features = try? box.decodeIfPresent(ServerFeatures.self, forKey: .features); farts = try? box.decodeIfPresent([FartClip].self, forKey: .farts)
        activity = try? box.decodeIfPresent([String: PartnerActivity].self, forKey: .activity); localDay = try? box.decodeIfPresent(String.self, forKey: .localDay)
    }
}

enum WatchPlace: Hashable { case chat, partner, care, farts, record, status, surprise, info }

struct WatchMoment: Equatable { let key: String, mark: String; var trip: String? = nil; let stage: FestivalStage.Moment }

@MainActor @Observable final class WatchModel {
    static let shared = WatchModel()
    private(set) var account = ChatAccess.load()
    /// The iPhone could not be asked for the sign-in.
    private(set) var phoneMissing = false
    var path: [WatchPlace] = []
    var notice: String?

    private(set) var me: UserProfile?
    private(set) var partner: PartnerSnapshot?
    private(set) var presence: PresencePayload?
    private(set) var mine: PresencePayload?
    private(set) var features: ServerFeatures?
    private(set) var active = false
    private(set) var care: CareState?
    private(set) var sleep: SleepState?
    var moment: WatchMoment?
    private(set) var weather: Festival?
    private(set) var rows: [WatchRow] = []
    private(set) var theme = ChatTheme()
    private(set) var typing: String?
    private(set) var unread = 0
    private(set) var hasOlder = false
    private(set) var clips: [FartClip] = []
    private(set) var waiting: [ChatSurprise.Waiting] = []
    private(set) var prepared: [ChatSurprise] = []
    private(set) var glance = WatchGlance.load()
    private(set) var online = true
    private(set) var loaded = false
    /// Falls over the chat once when a message with an effect arrives.
    /// The effect that is to play over the chat.
    var show: ChatEffectShow?
    /// One's own effects and the favourites, as they were marked on the iPhone.
    private(set) var shelf = UserDefaults.standard.data(forKey: "rjlove.watch.effects").flatMap { try? JSONDecoder().decode(EffectShelf.self, from: $0) } ?? EffectShelf()
    @ObservationIgnored private var awaiting = false
    @ObservationIgnored private var greeted: Set<String> = []

    @ObservationIgnored private var messages: [ChatMessage] = []
    @ObservationIgnored private var events: [String: ChatEvent] = [:]
    @ObservationIgnored private var quoted: [String: ChatMessage] = [:]
    @ObservationIgnored private var marks: [String: String] = [:]
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var state = ""
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var compared = Date.distantPast
    @ObservationIgnored private var fartMark: String?
    @ObservationIgnored private var restMark: String?
    @ObservationIgnored private var faceStamp: String?
    @ObservationIgnored private var watching = false
    @ObservationIgnored private var paging = false
    @ObservationIgnored private var rebuilt = Date.distantPast
    @ObservationIgnored private var kept: [ChatMessage] = []
    @ObservationIgnored private var keeping: Task<Void, Never>?
    /// The call that is ringing right now, as the server says.
    @ObservationIgnored private(set) var ringing: String?
    @ObservationIgnored private var readUpTo: String?

    var api: WatchAPI? { WatchAPI(account) }
    var name: String { partner?.displayName ?? glance.name }
    var chatOpen: Bool { path.last == .chat }

    @ObservationIgnored private static let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("chat.json")
    private init() {
        #if DEBUG
        // Only for the test server on this Mac: --lab-account=address|token|user
        if let lab = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-account=http://127.0.0.1:") })?.dropFirst(14).split(separator: "|").map(String.init), lab.count == 3 { let test = ChatAccess.Account(base: lab[0], token: lab[1], userID: lab[2]); ChatAccess.save(test); account = test }
        #endif
        guard account != nil else { return }
        if let data = try? Data(contentsOf: Self.cache), let list = try? JSONDecoder().decode([ChatMessage].self, from: data) { messages = list; rebuild() }
        unread = glance.unread
    }

    // MARK: Sign-in

    func signIn(_ new: ChatAccess.Account?) {
        guard let new else { phoneMissing = false; return }
        phoneMissing = false
        guard new != account else { return }
        if account?.userID != new.userID { forget() }
        ChatAccess.save(new); account = new
        glance.signedIn = true; glance.save(); WidgetCenter.shared.reloadAllTimelines()
        if watching { stop(); start() }
        Task { await WatchPush.register(); if WKApplication.shared().applicationState == .active { await WatchPush.start() } }
    }
    func signOut() { guard account != nil else { return }; ChatAccess.save(nil); account = nil; stop(false); forget(); path = [] }
    func phoneAway() { if account == nil { phoneMissing = true } }
    private func forget() {
        messages = []; events = [:]; quoted = [:]; marks = [:]; seq = 0; state = ""; rows = []; clips = []; waiting = []; prepared = []; show = nil; shelf = EffectShelf(); UserDefaults.standard.removeObject(forKey: "rjlove.watch.effects"); me = nil; partner = nil; presence = nil; mine = nil; features = nil; unread = 0; loaded = false; theme = ChatTheme()
        readUpTo = nil; faceStamp = nil; kept = []; WatchReach.shared.clear()
        // A copy that is just being written must not outlive the sign-out.
        keeping?.cancel(); let writing = keeping, file = Self.cache; keeping = Task.detached { await writing?.value; try? FileManager.default.removeItem(at: file) }
        try? FileManager.default.removeItem(at: Self.cache); try? FileManager.default.removeItem(at: WatchGlance.face)
        WatchOutbox.shared.clear(); WatchHearts.clear(); WatchMedia.clear()
        glance = WatchGlance(); glance.save(); WidgetCenter.shared.reloadAllTimelines(); AvatarStore.shared.load()
    }
    /// The distance and the special days come from the iPhone.
    func adopt(_ data: Data?) {
        guard account != nil, let data, let news = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return }
        glance = .load()
        glance.meters = news.distanceMeters; glance.metersUntil = news.distanceValidUntil?.rjDate; glance.countdowns = news.countdowns ?? glance.countdowns
        if presence == nil { glance.battery = news.partnerBattery ?? glance.battery; glance.charging = news.partnerBatteryState == "charging" }
        keep()
    }
    private func keep() { glance.signedIn = account != nil; glance.updated = .now; if glance.save() { WidgetCenter.shared.reloadAllTimelines() } }

    // MARK: Live

    func start() {
        watching = true
        guard loop == nil else { return }
        guard account != nil else { WatchLink.shared.ask(); return }
        AvatarStore.shared.load()
        loop = Task { await listen() }
    }
    func stop(_ sleeping: Bool = true) { if sleeping { watching = false }; loop?.cancel(); loop = nil; typing = nil }
    private func listen() async {
        var failures = 0
        Task { await WatchHearts.send(); WatchOutbox.shared.kick() }
        while !Task.isCancelled {
            do {
                try await pull(wait: failures > 0 || seq == 0 ? 0 : 25)
                guard !Task.isCancelled else { return }
                if !online { Task { await WatchHearts.send(); WatchOutbox.shared.kick() } }
                online = true; loaded = true; failures = 0
                // Servers before 13.3 bring no live parts, so the watch compares from time to time.
                if features == nil || Date.now.timeIntervalSince(compared) > (marks.isEmpty ? 40 : 900) { try? await compare() }
            } catch ChatSendError.refused(401, _) { WatchLink.shared.ask(); online = false; try? await Task.sleep(for: .seconds(8)) }
            catch {
                if Task.isCancelled { return }
                failures += 1; if failures > 1 { online = false; typing = nil }
                try? await Task.sleep(for: .seconds(failures == 1 ? 0.3 : min(12, 1.5 * Double(failures))))
            }
        }
    }
    private func pull(wait: Int) async throws {
        guard let api else { return }
        var ask = ["events": "1", "live": marks.isEmpty ? "all" : marks.map { $0.key + "." + $0.value }.joined(separator: ",")]
        if seq == 0 { ask["limit"] = "40" } else { ask["after"] = String(seq); ask["wait"] = String(wait); if wait > 0 { ask["state"] = state } }
        let first = seq == 0, page = try await api.get("/v1/chat", ask, as: WatchPage.self)
        try Task.checkCancellation()
        if page.reset == true { seq = 0; return }
        if first { messages = page.messages; events = [:]; hasOlder = page.hasOlder ?? false } else { merge(page.messages) }
        for message in page.replies ?? [] { quoted[message.id] = message }
        for event in page.events ?? [] { if event.deleted { events[event.id] = nil } else { events[event.id] = event } }
        if let live = page.live { adopt(live, page.liveMarks ?? [:]) }
        seq = page.seq; state = page.state ?? ""
        if theme != page.theme ?? ChatTheme() { theme = page.theme ?? ChatTheme() }
        if typing != page.typing { withAnimation(.smooth(duration: 0.3)) { typing = page.typing } }
        unread = page.unread ?? unread; ringing = page.call?.state == "ringing" ? page.call?.id : nil; WatchCall.shared.hint(page.call)
        if page.more == true { try await pull(wait: 0) }
        // Typing, a new position or battery level change nothing in the list. Only then may the watch rest.
        let touched = first || !page.messages.isEmpty || page.events?.isEmpty == false || page.replies?.isEmpty == false
        if touched || !Calendar.current.isDateInToday(rebuilt) { rebuild() }
        markRead(); store()
    }
    private func adopt(_ live: WatchPage.Live, _ fresh: [String: String]) {
        marks.merge(fresh) { $1 }
        if let people = live.people { me = people.me; if let other = people.partners.first { partner = other } }
        if let value = live.presence { presence = value }
        if let value = live.mine { mine = value; WatchSleep.shared.adopt(value.napAuto == true); WatchReach.shared.sharing = value.locationSharing == true }
        if let activity = live.activity, let id = partner?.id { active = activity.activity[id]?.recentlyActive(at: .now) == true }
        if let value = live.sleep, sleep != value { withAnimation(.smooth(duration: 0.35)) { sleep = value } }
        if let value = live.care { if care != value { withAnimation(.smooth(duration: 0.35)) { care = value } }; celebrate() }
        if let surprises = live.surprises { withAnimation { waiting = surprises.waiting }; prepared = surprises.mine }
        if let mark = live.farts, mark != fartMark { let known = fartMark != nil; fartMark = mark; if known || clips.isEmpty { Task { await loadFarts() } } }
        if let mark = live.rest, mark != restMark { let known = restMark != nil; restMark = mark; if known { Task { try? await compare() } } }
        Task { await loadFace() }
    }
    /// Hearts, abilities of the server and, for older servers, everything about the other one.
    func compare() async throws {
        guard let api else { return }
        compared = .now
        let start = try await api.get("/v1/bootstrap", as: WatchStart.self)
        me = start.me ?? me; partner = start.partners?.first ?? partner; mine = start.mine ?? mine; features = start.features ?? features; WatchCall.shared.attach()
        if marks.isEmpty || presence == nil { presence = partner?.presence ?? presence; if let id = partner?.id { active = start.activity?[id]?.recentlyActive(at: .now) == true } }
        if let farts = start.farts, clips.isEmpty { clips = farts }
        if let thoughts = start.thoughts {
            glance = .load(); glance.heartDay = start.localDay ?? WidgetSharedStore.localDayStamp()
            glance.hearts = (me.flatMap { thoughts[$0.id] } ?? 0) + WatchHearts.waiting; glance.theirHearts = partner.flatMap { thoughts[$0.id] } ?? 0
        }
        store(); await loadFace()
    }
    private func loadFace() async {
        guard let api, let partner, let stamp = partner.avatar, faceStamp != stamp else { return }
        faceStamp = stamp
        guard let data = try? await api.data("GET", "/v1/avatar/" + partner.id) else { faceStamp = nil; return }
        try? data.write(to: WatchGlance.face, options: .atomic); AvatarStore.shared.load(); WidgetCenter.shared.reloadAllTimelines()
    }
    private func merge(_ incoming: [ChatMessage]) {
        for message in incoming {
            if quoted[message.id] != nil { quoted[message.id] = message }
            if let index = messages.firstIndex(where: { $0.id == message.id }) { if message.seq >= messages[index].seq { messages[index] = message } }
            else if let oldest = messages.first, message < oldest, hasOlder { continue }
            else {
                messages.append(message)
                if message.ownerID != account?.userID, !message.deleted {
                    if message.payload.silent != true, chatOpen { WKInterfaceDevice.current().play(.click) }
                    if chatOpen, let next = ChatEffectShow(message.id, message.payload) { greeted.insert(message.id); show = next }
                } else if awaiting, message.payload.effect != nil { awaiting = false; if chatOpen { show = ChatEffectShow(message.id, message.payload) } }
            }
        }
        messages.sort(by: <)
    }
    func arrived(_ message: ChatMessage) { merge([message]); rebuild(); store() }

    private func store() {
        guard let account else { return }
        if let partner { SiriPeople.know(id: partner.id, name: partner.displayName, other: partner.realName) }
        glance.unread = unread; glance.name = partner?.displayName ?? glance.name; glance.partnerID = partner?.id ?? glance.partnerID; glance.meID = account.userID; glance.avatar = partner?.avatar ?? glance.avatar
        glance.take(presence: presence); glance.take(last: messages.last { !$0.deleted }, me: account.userID)
        keep()
        let last = Array(messages.suffix(40)), file = Self.cache
        guard last != kept else { return }
        kept = last
        // One after the other and away from the screen, so that nothing stutters while a message arrives.
        let before = keeping
        keeping = Task.detached(priority: .utility) { await before?.value; guard !Task.isCancelled, let data = try? JSONEncoder().encode(last) else { return }; try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    /// Days, messages, events and what still waits, in the order they are shown.
    func rebuild(animated: Bool = true) {
        rebuilt = .now
        let me = account?.userID, calendar = Calendar.current
        enum Item { case message(ChatMessage), event(ChatEvent)
            var date: Date { switch self { case .message(let m): m.date; case .event(let e): e.date } }
            var owner: String { switch self { case .message(let m): m.ownerID; case .event(let e): "e" + e.id } } }
        let shown = messages.filter { !($0.deleted && $0.payload.words.isEmpty && $0.payload.items.isEmpty) || $0.deleted }
        let first = messages.first?.date ?? .distantPast
        let items = (shown.map(Item.message) + events.values.filter { !hasOlder || $0.date >= first }.map(Item.event)).sorted { $0.date < $1.date }
        let ownLast = shown.last { $0.ownerID == me && !$0.deleted }?.id
        var list: [WatchRow] = []
        for (index, item) in items.enumerated() {
            if index == 0 || !calendar.isDate(items[index - 1].date, inSameDayAs: item.date) { let words = Self.day(item.date); list.append(WatchRow(id: "day" + words, kind: .day(words))) }
            let next = index + 1 < items.count ? items[index + 1] : nil
            let end = next.map { $0.owner != item.owner || $0.date.timeIntervalSince(item.date) > 300 } ?? true
            switch item {
            case .message(let message):
                let status = message.id != ownLast ? nil : message.readAt != nil ? "Gelesen" : message.deliveredAt != nil ? "Zugestellt" : "Gesendet"
                list.append(WatchRow(id: message.id, kind: .message(message), last: end, status: status))
            case .event(let event): list.append(WatchRow(id: event.id, kind: .event(event)))
            }
        }
        let known = Set(messages.map(\.id))
        list += WatchOutbox.shared.items.filter { !$0.fart && !known.contains($0.id) }.map { WatchRow(id: $0.id, kind: .outgoing($0)) }
        if list != rows { withAnimation(rows.isEmpty || !animated ? nil : .smooth(duration: 0.3)) { rows = list } }
    }
    private static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        return calendar.isDateInToday(date) ? "Heute" : calendar.isDateInYesterday(date) ? "Gestern" : date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "de_DE")))
    }
    func quote(_ message: ChatMessage) -> ChatMessage? { message.payload.replyTo.flatMap { id in messages.first { $0.id == id } ?? quoted[id] } }
    func message(_ id: String) -> ChatMessage? { messages.first { $0.id == id } }

    func loadOlder() async {
        guard hasOlder, !paging, let api, let first = messages.first else { return }
        paging = true; defer { paging = false }
        guard let page = try? await api.get("/v1/chat", ["before": first.id, "limit": "30", "events": "1"], as: WatchPage.self), messages.first?.id == first.id else { return }
        for message in page.replies ?? [] { quoted[message.id] = message }
        for event in page.events ?? [] where !event.deleted { events[event.id] = event }
        let known = Set(messages.map(\.id)); messages = page.messages.filter { !known.contains($0.id) } + messages
        hasOlder = page.hasOlder ?? false; rebuild(animated: false)
    }
    /// Opened from a notification: the effect of the newest unread message still plays, once.
    func greet() {
        show = nil
        guard chatOpen || path.last == .chat, let message = messages.last(where: { $0.ownerID != account?.userID && !$0.deleted && $0.readAt == nil && $0.payload.playable?.fullScreen == true }), !greeted.contains(message.id) else { return }
        greeted.insert(message.id)
        Task { try? await Task.sleep(for: .milliseconds(700)); show = ChatEffectShow(message.id, message.payload) }
    }
    /// Only what is really on the lit screen counts as read.
    func markRead() {
        guard chatOpen, watching, WKApplication.shared().applicationState == .active, let api, let last = messages.last(where: { $0.ownerID != account?.userID && !$0.deleted }), last.id != readUpTo, unread > 0 || last.readAt == nil else { return }
        readUpTo = last.id
        Task { do { try await api.post("/v1/chat/read", ["through": last.id]); unread = 0; store() } catch { readUpTo = nil } }
    }

    // MARK: Doing things

    /// Runs one request; a problem is shown in plain words.
    @discardableResult func act(_ work: @escaping (WatchAPI) async throws -> Void) async -> Bool {
        guard let api else { return false }
        do { try await work(api); return true }
        catch { if !(error is CancellationError) { notice = error.localizedDescription == ChatSendError.offline("").localizedDescription ? "Gerade keine Verbindung." : error.localizedDescription; WKInterfaceDevice.current().play(.failure) }; return false }
    }
    func send(_ words: String, replyTo: String? = nil, silent: Bool = false, quick: Bool = false, with pick: EffectPick? = nil) {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines); guard !text.isEmpty else { return }
        var payload = ChatPayload(); payload.text = String(text.prefix(4000)); payload.replyTo = replyTo; if silent, features?.silentEnabled == true { payload.silent = true }
        if let pick { payload.effect = pick.effect.rawValue; payload.customEffect = pick.own?.look; awaiting = pick.effect.fullScreen }
        WKInterfaceDevice.current().play(.click)
        var item = WatchOutgoing(payload: payload); if quick { item.reply = "notification" }
        WatchOutbox.shared.add(item)
    }
    func loadEffects() async {
        guard features?.effectsEnabled == true, let api, let answer = try? await api.get("/v1/chat/effects", as: EffectShelf.self) else { return }
        shelf = answer; if let data = try? JSONEncoder().encode(answer) { UserDefaults.standard.set(data, forKey: "rjlove.watch.effects") }
    }
    func react(_ message: ChatMessage, _ emoji: String, big: Bool = false) {
        let same = message.reactions.contains { $0.userID == account?.userID && $0.emoji == emoji } && !big
        WKInterfaceDevice.current().play(.click)
        var body: [String: Any] = ["emoji": same ? NSNull() : emoji]; if big { body["super"] = true }
        struct Answer: Decodable { let message: ChatMessage }
        Task { await act { api in let answer = try await api.post("/v1/chat/messages/\(message.id)/react", body, as: Answer.self); self.arrived(answer.message) } }
    }
    func delete(_ message: ChatMessage) { Task { if await act({ _ = try await $0.data("DELETE", "/v1/chat/messages/\(message.id)") }) { WKInterfaceDevice.current().play(.success) } } }
    func sendHeart() {
        WKInterfaceDevice.current().play(.success)
        WatchHearts.add(); glance = .load(); WidgetCenter.shared.reloadAllTimelines()
        Task { await WatchHearts.send() }
    }
    func loadFarts() async {
        struct Answer: Decodable { let clips: [FartClip] }
        if let api, let answer = try? await api.get("/v1/farts", ["limit": "40"], as: Answer.self) { clips = answer.clips }
    }
    private func replace(_ clip: FartClip) { if let index = clips.firstIndex(where: { $0.id == clip.id }) { clips[index] = clip } }
    func heard(_ clip: FartClip) {
        guard clip.ownerID != account?.userID, clip.heardAt == nil, features?.fartStatusEnabled == true, let api else { return }
        Task { if let new = try? await api.post("/v1/farts/\(clip.id)/heard", [:], as: FartClip.self) { replace(new) } }
    }
    /// How far a voice message was played here. Servers before 13.6 are not told.
    func listened(_ asset: String, of message: ChatMessage, share: Double) {
        guard message.ownerID != account?.userID, features?.voiceHeardEnabled == true, share >= 0.04, share > message.heard?[asset]?.share ?? 0, let api else { return }
        Task { try? await api.post("/v1/chat/heard", ["id": message.id, "asset_id": asset, "share": min(1, share)]) }
    }
    func react(_ clip: FartClip, _ emoji: String) { WKInterfaceDevice.current().play(.click); Task { await act { self.replace(try await $0.post("/v1/farts/\(clip.id)/reaction", ["emoji": emoji], as: FartClip.self)) } } }
    func rate(_ clip: FartClip, _ stars: Int) {
        let old = clip.ratings.first { $0.userID == account?.userID }
        WKInterfaceDevice.current().play(.click)
        Task { await act { self.replace(try await $0.post("/v1/farts/\(clip.id)/rating", ["overall": stars, "power": old?.power ?? stars, "style": old?.style ?? stars, "comment": old?.comment ?? ""], as: FartClip.self)) } }
    }
    func shareStatus(_ words: String, hours: Int) async -> Bool {
        let rest = mine?.isQuiet == true ? mine?.dndUntil ?? "" : "", text = String(words.prefix(120))
        let done = await act { try await $0.post("/v1/status", ["status_message": text, "status_expires_at": hours > 0 && !text.isEmpty ? Date.now.addingTimeInterval(Double(hours) * 3600).rjISO8601 : "", "dnd_until": rest]) }
        if done { var value = mine ?? PresencePayload(); value.statusMessage = text; mine = value; WKInterfaceDevice.current().play(.success); try? await compare() }
        return done
    }
    // MARK: Looking after each other (13.7)
    var theirsOnTheWay: CareState.Companion? { care?.companions.first { $0.running && $0.userID != account?.userID } }
    var mineOnTheWay: CareState.Companion? { care?.companions.first { $0.running && $0.userID == account?.userID } }
    @discardableResult func look(_ what: String, _ body: [String: Any]) async -> Bool {
        let done = await act { let value = try await $0.post("/v1/care/" + what, body, as: CareState.self); withAnimation(.smooth(duration: 0.35)) { self.care = value } }
        WKInterfaceDevice.current().play(done ? .success : .failure); return done
    }
    /// The great moments: the other one arrived, a new year, a birthday. Each is shown once.
    func celebrate(_ now: Date = .now) {
        guard moment == nil, let me = account?.userID else { return }
        let store = UserDefaults.standard, calendar = Calendar(identifier: .gregorian), day = calendar.dateComponents([.year, .month, .day], from: now), year = day.year ?? 0
        if let trip = care?.companions.first(where: { $0.state == "arrived" && $0.userID != me }), store.string(forKey: "rjlove.arrival-seen") != trip.id { moment = WatchMoment(key: "rjlove.arrival-seen", mark: trip.id, trip: trip.id, stage: .arrived(name: name, toMe: trip.toPartner == true)) }
        else if day.month == 1, (day.day ?? 9) <= 3, store.string(forKey: "rjlove.new-year-seen") != "\(year)" { moment = WatchMoment(key: "rjlove.new-year-seen", mark: "\(year)", stage: .newYear(year)) }
        else if let (who, birthday) = care?.birthdays.compactMap({ id, text in Birthday(text).map { (id, $0) } }).first(where: { $0.1.days(from: now) == 0 && store.string(forKey: "rjlove.birthday-seen-" + ($0.0 == me ? "me" : "them")) != "\(year)" }) {
            moment = WatchMoment(key: "rjlove.birthday-seen-" + (who == me ? "me" : "them"), mark: "\(year)", stage: .birthday(name: name, own: who == me, age: birthday.age(from: now)))
        }
        if moment != nil { WKInterfaceDevice.current().play(.success); return }
        guard let festival = Festival.current(now) else { return }
        let mark = "\(year)-\(day.month ?? 0)-\(day.day ?? 0)"
        guard store.string(forKey: "rjlove.festival-seen") != mark else { return }
        store.set(mark, forKey: "rjlove.festival-seen"); weather = festival
        Task { try? await Task.sleep(for: .seconds(9)); weather = nil }
    }
    func celebrated() {
        guard let done = moment else { return }
        UserDefaults.standard.set(done.mark, forKey: done.key); withAnimation(.easeOut(duration: 0.35)) { moment = nil }
        if let trip = done.trip { Task { if let api { _ = try? await api.post("/v1/care/companion", ["action": "seen", "id": trip], as: CareState.self) } } }
    }
    #if DEBUG
    func preview(_ stage: FestivalStage.Moment) { moment = WatchMoment(key: "rjlove.preview", mark: "x", stage: stage) }
    func preview(_ festival: Festival) { weather = festival }
    #endif

    func choosePlace(_ source: String) { Task { await act { try await $0.post("/v1/presence/source", ["source": source]) } } }
    func rest(until: Date?) async {
        if await act({ try await $0.post("/v1/quiet", ["until": until?.rjISO8601 ?? ""]) }) { WKInterfaceDevice.current().play(.success); try? await compare() }
    }
    /// Lie down or wake up. What the server answers is shown at once.
    func nap(_ what: String, minutes: Int = 0) async {
        struct Answer: Decodable { let mine: PresencePayload.Nap? }
        let body: [String: Any] = what == "start" ? ["kind": "nap", "quiet": true, "until": Date.now.addingTimeInterval(Double(minutes) * 60).rjISO8601] : [:]
        if await act({ let answer = try await $0.post("/v1/chat/nap/" + what, body, as: Answer.self); withAnimation(.smooth(duration: 0.35)) { var value = self.mine ?? PresencePayload(); value.nap = answer.mine; self.mine = value } }) { asked = .now; WKInterfaceDevice.current().play(.success); try? await compare() }
    }
    /// Somebody uses RJ Love on the watch during a nap: then it asks once whether it is over.
    var waking = false
    @ObservationIgnored private var asked: Date?
    func wonder() async {
        try? await Task.sleep(for: .seconds(4))
        guard !Task.isCancelled, watching, WatchCall.shared.phase == .idle, show == nil, let nap = mine?.napping, Date.now.timeIntervalSince(nap.start) > 150, asked.map({ Date.now.timeIntervalSince($0) > 600 }) ?? true else { return }
        asked = .now; waking = true
    }
    func seen(_ surprise: ChatSurprise.Waiting) { withAnimation { waiting.removeAll { $0.id == surprise.id } }; Task { await act { try await $0.post("/v1/chat/surprises/\(surprise.id)/seen", [:]) } } }
    func surprise(_ effect: SurpriseEffect, _ words: String, id: String) async -> Bool { await act { try await $0.post("/v1/chat/surprises", ["id": id, "effect": effect.rawValue, "text": words]) } }

    func open(_ url: URL?) {
        guard let url else { return }
        let target = url.host == "open" ? NotificationTarget.value(url) : url.host ?? ""
        switch target {
        case "chat", "record": path = [.chat]
        case "fart", "farts", "fart-comments": path = [.farts]
        case "recorder": path = [.record]
        case "partner": path = [.partner]
        case "care", "map": path = [.partner, .care]
        default: path = []
        }
    }
    private enum NotificationTarget { static func value(_ url: URL) -> String { URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "target" }?.value ?? "" } }
}

/// The picture of the other one, also for the polaroid of a surprise.
@MainActor @Observable final class AvatarStore {
    static let shared = AvatarStore()
    private(set) var partner: UIImage?
    let mine: UIImage? = nil
    private init() { load() }
    func load() { partner = (try? Data(contentsOf: WatchGlance.face)).flatMap(UIImage.init(data:)) }
}
