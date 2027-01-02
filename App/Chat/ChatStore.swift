import SwiftUI
import WidgetKit

struct ChatPage: Decodable {
    let messages: [ChatMessage]
    var events: [ChatEvent]?
    var replies: [ChatMessage]?
    var hasOlder: Bool?
    var hasNewer: Bool?
    var more: Bool?
    var reset: Bool?
    let seq: Int
    let serverTime: String
    var typing: String?
    var theme: ChatTheme?
    var pinned: [String]?
    var state: String?
    var unread: Int?
    var hearing: ChatHearing?
    var call: CallHint?
    /// The server is shutting down right now.
    var stoppingAt: String?
    var offline: PresencePayload.Offline?
    var supers: [ChatSuper]?
    var live: ChatLiveParts?
    var liveMarks: [String: String]?
    enum CodingKeys: String, CodingKey {
        case messages, events, replies, seq, more, reset, typing, theme, pinned, state, unread, offline, supers, live, hearing, call
        case liveMarks = "live_marks", stoppingAt = "stopping_at"
        case hasOlder = "has_older", hasNewer = "has_newer", serverTime = "server_time"
    }
}
/// A big reaction of the other one that was not on this screen yet.
struct ChatSuper: Decodable, Equatable { let recordID: String; let emoji: String; let at: String; var key: String { recordID + at }; enum CodingKeys: String, CodingKey { case emoji, at; case recordID = "record_id" } }
struct ChatFindings: Decodable { let messages: [ChatMessage]; let hasMore: Bool; enum CodingKeys: String, CodingKey { case messages; case hasMore = "has_more" } }
private struct ChatAnswer: Decodable { let message: ChatMessage; let serverTime: String; enum CodingKeys: String, CodingKey { case message; case serverTime = "server_time" } }

extension APIClient {
    func chat<T: Decodable>(_ path: String = "", _ query: [String: String] = [:], as type: T.Type, session custom: URLSession? = nil) async throws -> T {
        var call = try request(path: "/v1/chat" + path, method: "GET")
        var parts = URLComponents(url: call.url!, resolvingAgainstBaseURL: false)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus sign in a search would otherwise arrive as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        call.url = parts.url
        return try await execute(call, as: type, over: custom)
    }
    func chatPost<T: Decodable>(_ path: String, _ body: [String: Any], as type: T.Type) async throws -> T {
        try await execute(try request(path: "/v1/chat" + path, method: "POST", body: JSONSerialization.data(withJSONObject: body)), as: type)
    }
}

/// One line of the conversation as it is drawn.
final class ChatRow: Identifiable, Equatable {
    enum Kind: Equatable { case day(Date), message, event }
    struct Outgoing: Equatable { var failure: String?; var hasFiles: Bool }
    let id: String
    let kind: Kind
    let message: ChatMessage?
    let event: ChatEvent?
    let first: Bool
    let last: Bool
    let outgoing: Outgoing?
    let status: String?

    // Keep an immutable row shared by the bubble, its gestures and any lifted copy.
    init(id: String, kind: Kind, message: ChatMessage? = nil, event: ChatEvent? = nil,
         first: Bool = true, last: Bool = true, outgoing: Outgoing? = nil, status: String? = nil) {
        self.id = id; self.kind = kind; self.message = message; self.event = event
        self.first = first; self.last = last; self.outgoing = outgoing; self.status = status
    }
    static func == (a: ChatRow, b: ChatRow) -> Bool {
        a === b || (a.id == b.id && a.kind == b.kind && a.first == b.first && a.last == b.last
            && a.status == b.status && a.outgoing == b.outgoing && a.message == b.message && a.event == b.event)
    }
}

/// The conversation on this iPhone: a window into the history on the server.
@MainActor @Observable final class ChatStore {
    static let shared = ChatStore()
    private(set) var rows: [ChatRow] = []
    private(set) var hasOlder = false
    private(set) var hasNewer = false
    private(set) var loading = false
    private(set) var online = true
    private(set) var typing: String?
    /// The song the other one is playing in the chat right now.
    private(set) var hearing: ChatHearing?
    private(set) var theme = ChatTheme()
    private(set) var pinned: [String] = []
    private(set) var unread = 0
    /// What the icon shows. Only told when it is certain, so a start without a connection clears nothing.
    private func count(_ value: Int) { if unread != value { unread = value }; if badge != value { badge = value; AppBadge.set(value) } }
    @ObservationIgnored private var badge: Int?
    /// Counts what arrived while the reader was further up.
    private(set) var arrivals = 0
    private(set) var legacy = false
    /// A full-screen effect to play now.
    var effect: ChatEffectShow?
    /// A big reaction to play now.
    private(set) var burst: (key: String, emoji: String, caption: String)?
    @ObservationIgnored private var waitingSupers: [ChatSuper] = []
    @ObservationIgnored private var playedSupers: Set<String> = []
    @ObservationIgnored private var supersLater: Task<Void, Never>?
    /// All pinned messages, also those far up in the conversation.
    private(set) var pinnedMessages: [ChatMessage] = []
    var guards: Bool { !legacy && (scope == "preview" || app?.features?.guardedEnabled == true) }
    var supers: Bool { !legacy && (scope == "preview" || app?.features?.superReactionsEnabled == true) }
    var features: ServerFeatures? { app?.features }
    /// Looks for single words (13.16).
    var formats: Bool { !legacy && (scope == "preview" || app?.features?.formatsEnabled == true) }
    var colors: Bool { !legacy && (scope == "preview" || app?.features?.messageColorEnabled == true) }
    var error: String?

    @ObservationIgnored private(set) var messages: [ChatMessage] = []
    // A replacement or a prepend invalidates the index. Ordinary delivery receipts and
    // reactions keep the same slots. Appending a message adds a single entry.
    @ObservationIgnored private var slots: [String: Int] = [:]
    private func replaceMessages(_ page: [ChatMessage]) {
        messages = page
        indexMessages()
    }
    private func indexMessages() {
        slots.removeAll(keepingCapacity: true)
        slots.reserveCapacity(messages.count)
        for i in messages.indices { slots[messages[i].id] = i }
    }
    private func appendMessage(_ message: ChatMessage) {
        slots[message.id] = messages.count
        messages.append(message)
    }
    // Only an explicit local send can interrupt reading further up.
    private(set) var localSend = 0
    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private var navigation = 0
    @ObservationIgnored private var events: [String: ChatEvent] = [:]
    /// Groups of cards this person does not want to see in the conversation.
    private(set) var hiddenEvents = Set(UserDefaults.standard.stringArray(forKey: ChatStore.hiddenKey) ?? [])
    static let hiddenKey = "rjlove.chat-events-hidden"
    @ObservationIgnored private var onlookers = 0
    @ObservationIgnored private var quoted: [String: ChatMessage] = [:]
    @ObservationIgnored private var seq = 0
    @ObservationIgnored private var state = ""
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private weak var app: AppState?
    @ObservationIgnored private var scope = ""
    @ObservationIgnored private var clockOffset: TimeInterval = 0
    @ObservationIgnored private var saver: Task<Void, Never>?
    @ObservationIgnored private var paging = false
    @ObservationIgnored private var lastTyping = Date.distantPast
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var played: Set<String> = []
    /// A bubble whose own effect should play as soon as it is on the screen.
    @ObservationIgnored var landing: String?
    /// The conversation is what somebody looks at right now, not only something below another page.
    var seen: Bool { isVisible && UIApplication.shared.applicationState == .active && (app?.chatOnTop ?? true) }
    @ObservationIgnored private var generation = 0
    /// The conversation shows only its end. What lies before this message is already here, but costs nothing until somebody scrolls there.
    @ObservationIgnored private var from: String?
    /// There is more on the server than what is loaded.
    @ObservationIgnored private(set) var olderOnServer = false
    /// The end of the conversation, kept up to date while a page from far back is on the screen. So the way back needs no connection and no waiting.
    @ObservationIgnored private var parked: (messages: [ChatMessage], older: Bool)?
    static let shownAtOnce = 60
    /// How many older messages wait next to the screen, and appear together once the list rests.
    static let ahead = 120
    /// Older servers only: words on their way, and the row a sent message keeps so that it does not blink.
    @ObservationIgnored private var underway: [ChatMessage] = []
    @ObservationIgnored private var shownAs: [String: String] = [:]
    /// The server answers this line only when something happens, so it may stay silent for 25 seconds. A dead connection is reported at once.
    private static let line: URLSession = { let setup = URLSessionConfiguration.default; setup.timeoutIntervalForRequest = 40; setup.timeoutIntervalForResource = 60; setup.waitsForConnectivity = false; return URLSession(configuration: setup) }()
    static let editSeconds: TimeInterval = 3600

    var me: String { app?.me?.id ?? "" }
    /// Server time: a wrong clock on the iPhone neither extends nor shortens the hour.
    var now: Date { .now.addingTimeInterval(clockOffset) }
    func changeable(_ message: ChatMessage) -> Bool { !legacy && message.ownerID == me && !message.deleted && now.timeIntervalSince(message.date) < Self.editSeconds }
    func message(_ id: String) -> ChatMessage? { slots[id].map { messages[$0] } ?? quoted[id] ?? pinnedMessages.first { $0.id == id } }
    var isVisible: Bool { watchers > 0 }
    func event(_ id: String) -> ChatEvent? { events[id] }
    private var wantsEvents: Bool { app?.features?.chatEventsEnabled == true }
    @ObservationIgnored private var askedLive: Bool?
    private func asking(_ query: [String: String], live: Bool = false) -> [String: String] {
        var query = query
        if wantsEvents { query["events"] = "1" }
        if live { askedLive = app?.features?.liveEnabled }
        if live, app?.features?.liveEnabled == true { query["live"] = marks.isEmpty ? "1" : marks.map { $0.key + "." + $0.value }.sorted().joined(separator: ",") }
        return query
    }
    @ObservationIgnored private var marks: [String: String] = [:]
    /// The waiting request stands and brings everything that changes. The general comparison may then rest longer.
    var lineStands: Bool { online && loop != nil && !marks.isEmpty && Date.now.timeIntervalSince(lastAnswer) < 40 }
    @ObservationIgnored private var lastAnswer = Date.distantPast
    @ObservationIgnored private var goodbye = false
    @ObservationIgnored private var hurry = false
    /// Planned messages and prepared surprises of this person.
    private(set) var plans: [ChatPlan] = []
    private(set) var surprises: [ChatSurprise] = []
    var planCount: Int { plans.count + ChatSender.shared.items.filter { $0.plan != nil }.count }
    func clip(_ id: String) -> FartClip? { events.values.first { $0.details.clip?.id == id }?.details.clip }
    /// Back in the app or in another network: the old connection may be dead without knowing it. A new one asks at once.
    func reconnect() {
        guard loop != nil, scope != "preview", !legacy, Date.now.timeIntervalSince(lastAnswer) > 2 else { return }
        loop?.cancel(); hurry = true; loop = Task { [weak self] in await self?.listen() }
    }
    private func adopt(_ live: ChatLiveParts, _ fresh: [String: String]) {
        guard let app else { return }
        let first = marks.isEmpty; marks = fresh
        if let value = live.plans, value != plans { withAnimation(.smooth(duration: 0.3)) { plans = value } }
        if let value = live.surprises { if value.mine != surprises { withAnimation(.smooth(duration: 0.3)) { surprises = value.mine } }; SurpriseStage.shared.expect(value.waiting) }
        withAnimation(.smooth(duration: 0.3)) { app.adopt(live, first: first) }
    }
    func adopt(_ plan: ChatPlan) { withAnimation(.smooth(duration: 0.3)) { plans.removeAll { $0.id == plan.id }; plans.append(plan); plans.sort { ($0.nextAt ?? "") < ($1.nextAt ?? "") } } }
    func dropPlan(_ id: String) { withAnimation(.smooth(duration: 0.3)) { plans.removeAll { $0.id == id } } }
    func adopt(_ surprise: ChatSurprise) { withAnimation(.smooth(duration: 0.3)) { if let index = surprises.firstIndex(where: { $0.id == surprise.id }) { surprises[index] = surprise } else { surprises.insert(surprise, at: 0) } } }
    func dropSurprise(_ id: String) { withAnimation(.smooth(duration: 0.3)) { surprises.removeAll { $0.id == id } } }
    /// A message that went out from the list of plans.
    func arrived(_ message: ChatMessage) { if hasNewer { park([message]) } else { merge([message], live: false); rebuild(); save() } }
    /// What a message answers: another message or a card.
    func answered(_ message: ChatMessage) -> ChatMessage? {
        message.payload.replyTo.flatMap(self.message) ?? message.payload.replyEvent.flatMap { events[$0] }?.quote(partner: app?.partner?.displayName ?? "Schatzi", me: me)
    }
    func show(_ group: ChatEventGroup, _ on: Bool) { if on { hiddenEvents.remove(group.rawValue) } else { hiddenEvents.insert(group.rawValue) }; UserDefaults.standard.set(hiddenEvents.sorted(), forKey: Self.hiddenKey); rebuild() }
    func reloadPreferences() { hiddenEvents = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []); rebuild() }
    /// A page that shows "schreibt …" listens along without counting as reading.
    func watch(_ app: AppState) { attach(app); onlookers += 1; if scope != "preview" { decide() } }
    func unwatch() { onlookers = max(0, onlookers - 1); if watchers + onlookers == 0 { loop?.cancel(); loop = nil; typing = nil; hearing = nil } }

    // MARK: Lifecycle

    /// Once per sign-in: brings back the last conversation at once, also without a connection.
    func attach(_ app: AppState) {
        self.app = app
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview"), !ProcessInfo.processInfo.arguments.contains("--ui-test-server") { if scope.isEmpty { scope = "preview"; loadPreview() }; return }
        #endif
        guard let profile = app.profile, let me = app.me?.id else { return }
        let account = profile.baseURL + "|" + me
        guard scope != account else { return }
        reset(); scope = account
        if let cached = ChatArchive.load(account) {
            replaceMessages(cached.messages); for event in cached.events ?? [] { events[event.id] = event }; seq = cached.events == nil && app.features?.chatEventsEnabled != false ? 0 : cached.seq; theme = cached.theme ?? ChatTheme(); pinned = cached.pinned; olderOnServer = true
            for message in cached.quoted { quoted[message.id] = message }
            if messages.count > Self.shownAtOnce { from = messages[messages.count - Self.shownAtOnce].id }
        }
        let sender = ChatSender.shared
        sender.changed = { [weak self] in self?.rebuild(); self?.announceSending() }
        sender.sent = { [weak self] item, message in if item.plan == nil { self?.arrived(item, message) } }
        sender.connected = { [weak self] in self?.reconnect() }
        sender.start()
        rebuild()
    }
    private func reset() {
        generation += 1; navigation += 1; parked = nil
        reading.removeAll(); pinnedMessages = []; underway = []; shownAs = [:]
        loop?.cancel(); loop = nil; saver?.cancel(); sending?.cancel(); replaceMessages([]); events = [:]; quoted = [:]; seq = 0; state = ""; theme = ChatTheme(); pinned = []; olderOnServer = false; hasOlder = false; from = nil; hasNewer = false; unread = 0; arrivals = 0; rows = []; scope = ""; typing = nil; hearing = nil; marks = [:]; plans = []; surprises = []; SurpriseStage.shared.reset(); NoticeCenter.shared.reset(); EffectCenter.shared.reset(); DuetCenter.shared.reset()
    }
    /// Signing out removes the copy on this iPhone, never anything on the server.
    func signOut() { ChatAudio.shared.stop(); reset(); badge = nil; AppBadge.set(0); ChatArchive.clear(); ChatMedia.shared.clear(); ChatAccess.save(nil); PhoneWatchLink.shared.tell(urgent: true); for item in ChatSender.shared.items { ChatSender.shared.discard(item.id) } }

    func appear(_ app: AppState) {
        attach(app); watchers += 1
        guard scope != "preview" else { rebuild(); return }
        decide()
    }
    /// The server can be older than this app, and it can be updated while the chat is open. Then the chat changes over by itself.
    private func decide() {
        if let features = app?.features {
            if features.messengerEnabled != true { loop?.cancel(); loop = nil; legacy = true; loading = false; typing = nil; adoptLegacy(); return }
            if legacy { legacy = false; replaceMessages([]); seq = 0; state = ""; olderOnServer = false; ChatSender.shared.kick() }
        }
        // The waiting request began before it was known what this server can do (first sign-in, server just updated): ask again, with everything.
        if loop != nil, let now = app?.features?.liveEnabled, now != askedLive { loop?.cancel(); loop = nil; hurry = true; askedLive = now }
        if watchers + onlookers > 0, loop == nil { loop = Task { [weak self] in await self?.listen() } }
    }
    func disappear() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        if onlookers == 0 { loop?.cancel(); loop = nil; typing = nil; hearing = nil }
        stopTyping()
        if hasNewer { Task { await showNewest() } }
    }
    /// A short look without waiting, used by the regular sync so the chat is already there when it opens.
    func refresh() async {
        if !scope.isEmpty, scope != "preview" { decide() }
        guard loop == nil, !scope.isEmpty, scope != "preview", app?.features?.messengerEnabled == true else { return }
        _ = try? await pull(wait: 0)
        ChatSender.shared.kick()
    }
    private func listen() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                loading = messages.isEmpty && seq == 0   // an empty chat is no longer loading once the server has answered
                let quick = failures > 0 || seq == 0 || hurry; hurry = false
                try await pull(wait: quick ? 0 : 25)
                guard !Task.isCancelled else { return }
                if !online { ChatSender.shared.kick() }
                online = true; loading = false; failures = 0
                // It answers a few more times while it goes down. Asking at once again would only hold it up.
                if goodbye { try? await Task.sleep(for: .seconds(4)) }
            } catch {
                if Task.isCancelled { return }
                failures += 1
                // The first failure is often only an old connection that iOS closed meanwhile. The next try follows at once.
                if failures > 1 { online = false; app?.lineBroke(); ConnectionState.shared.failed(error) }
                loading = false; typing = nil; if failures > 2 { hearing = nil }
                try? await Task.sleep(for: .seconds(failures == 1 ? 0.2 : min(12, 1.5 * Double(failures - 1))))
            }
        }
    }
    @discardableResult private func pull(wait: Int) async throws -> Bool {
        guard let app else { return false }
        let run = generation
        if seq == 0 {
            let page = try await app.api.chat("", asking(["limit": "50"], live: true), as: ChatPage.self, session: Self.line)
            guard run == generation, !Task.isCancelled else { return false }
            parked = nil; replaceMessages(page.messages); from = nil; events = [:]; olderOnServer = page.hasOlder ?? false; hasNewer = false
            absorb(page, replacing: true); return true
        }
        let page = try await app.api.chat("", asking(["after": String(seq), "wait": String(wait), "state": wait > 0 ? state : ""], live: true), as: ChatPage.self, session: Self.line)
        guard run == generation, !Task.isCancelled else { return false }
        if page.reset == true { seq = 0; return try await pull(wait: 0) }
        merge(page.messages, live: true); absorb(page)
        if page.more == true { try await pull(wait: 0) }
        return true
    }
    private func absorb(_ page: ChatPage, position: Bool = true, replacing: Bool = false) {
        let previousStatus = undeliveredStatus
        let changed = position && page.seq != seq || !page.messages.isEmpty || page.events?.isEmpty == false || page.replies?.isEmpty == false || page.pinned.map { $0 != pinned } ?? false
        if let date = ChatClock.date(page.serverTime) { clockOffset = date.timeIntervalSinceNow }
        lastAnswer = .now; goodbye = page.stoppingAt != nil
        if !goodbye { ConnectionState.shared.good(certain: true) }
        if let date = page.stoppingAt?.rjDate { ConnectionState.shared.stopping(date) }
        if hearing != page.hearing { withAnimation(.smooth(duration: 0.35)) { hearing = page.hearing } }
        if let live = page.live, let fresh = page.liveMarks { adopt(live, fresh) }
        for message in page.replies ?? [] { quoted[message.id] = message }
        take(page.events); app?.partnerOffline(page.offline)
        if position { seq = page.seq; state = page.state ?? "" }
        let look = page.theme ?? ChatTheme(), restyled = look != theme
        if restyled { withAnimation(.easeInOut(duration: 0.6)) { theme = look } }
        if let ids = page.pinned, pinned != ids { pinned = ids }
        if let value = page.unread { count(seen ? 0 : value) }  // whoever looks at the chat has read it
        if typing != nil, page.typing == nil, page.messages.contains(where: { $0.ownerID != me }) {
            // The words take the place of the dots at once. Animated, both need room for a moment and the list jumps up and back.
            var swap = Transaction(); swap.disablesAnimations = true
            withTransaction(swap) { typing = nil; rebuild() }
        } else {
            if typing != page.typing { withAnimation(.smooth(duration: 0.3)) { typing = page.typing } }
            // Typing, battery and location updates need no new chat rows.
            if replacing || changed || previousStatus != undeliveredStatus || page.live?.people != nil { rebuild() }
        }
        // The server also answers every 25 seconds when nothing happened. Then there is nothing to write down.
        if changed || restyled { save() }
        CallCenter.shared.hint(page.call)
        if let list = page.supers { waitingSupers = list; playSupers() }
    }
    private func take(_ incoming: [ChatEvent]?) {
        for event in incoming ?? [] { if event.deleted { events[event.id] = nil } else if event.seq >= events[event.id]?.seq ?? 0 { events[event.id] = event } }
        if let clips = incoming?.filter({ !$0.deleted }).compactMap(\.details.clip), !clips.isEmpty { app?.adopt(clips: clips) }
    }
    private func merge(_ incoming: [ChatMessage], live: Bool) {
        guard !incoming.isEmpty else { return }
        if hasNewer { park(incoming) }
        var needsSort = false
        let oldest = messages.first, fresh = messages.last
        for message in incoming {
            if let old = quoted[message.id], message.seq >= old.seq { quoted[message.id] = message }
            if let index = pinnedMessages.firstIndex(where: { $0.id == message.id }), message.seq >= pinnedMessages[index].seq { pinnedMessages[index] = message }
            if let index = slots[message.id] {
                if message.seq >= messages[index].seq {
                    if message.createdAt != messages[index].createdAt { needsSort = true }
                    messages[index] = message
                }
            }
            else if let oldest, message < oldest, olderOnServer { continue }  // arrives with its page when somebody scrolls there
            else if live, hasNewer, let fresh, fresh < message { arrivals += 1 }
            else {
                if let last = messages.last, message < last { needsSort = true }
                appendMessage(message)
                if live, message.ownerID != me, !message.deleted, isVisible { arrivals += 1; if message.payload.silent != true { Haptics.impact(.soft) } }
            }
        }
        if needsSort { messages.sort(by: <); indexMessages() }
        if live { greet(after: 0) }
    }
    private func arrived(_ item: OutboxItem, _ message: ChatMessage) {
        if item.payload.guarded == nil { ChatMedia.shared.adopt(item, as: message) }  // a protected one leaves no copy here
        // The live feed counts arrivals while reading a search result. Only the original
        // send may ask to return to the latest page, never a delayed acknowledgement.
        guard !hasNewer else { park([message]); return }
        merge([message], live: false); save()
    }
    /// Keeps the waiting end up to date: changes, and everything after its first message.
    private func park(_ incoming: [ChatMessage]) {
        guard var end = parked?.messages, let first = end.first else { return }
        var added = false
        for message in incoming {
            if let index = end.lastIndex(where: { $0.id == message.id }) { if message.seq >= end[index].seq { end[index] = message } }
            else if first < message { end.append(message); added = true }
        }
        if added { end.sort(by: <) }
        parked?.messages = end
    }
    /// The end is here already: back to it at once. False when it has to be asked for.
    func returnToEnd() -> Bool {
        guard hasNewer, let end = parked else { return !hasNewer }
        navigation += 1; parked = nil; hasNewer = false; arrivals = 0; olderOnServer = end.older
        replaceMessages(end.messages); from = end.messages.count > Self.shownAtOnce ? end.messages[end.messages.count - Self.shownAtOnce].id : nil
        rebuild(); save(); return true
    }

    // MARK: Pages

    /// How many older messages are loaded but not on the screen yet.
    var olderHere: Int { from.flatMap { id in slots[id] } ?? 0 }
    /// Puts older messages on the screen. Only while the list rests, see `fillUp`.
    func showOlder() {
        let next = max(0, olderHere - Self.ahead)
        from = next == 0 ? nil : messages[next].id; rebuild()
    }
    /// Gets one more page from the server without changing what is on the screen. False without an answer.
    func fetchOlder() async -> Bool {
        guard !paging, olderOnServer, !legacy, let app, let first = messages.first else { return false }
        paging = true; defer { paging = false }
        let run = generation, request = navigation
        guard let page = try? await app.api.chat("", asking(["before": first.id, "limit": "50"]), as: ChatPage.self), run == generation, request == navigation, messages.first?.id == first.id else { return false }
        for message in page.replies ?? [] { quoted[message.id] = message }
        take(page.events)
        let older = page.messages.filter { slots[$0.id] == nil }
        if from == nil, !older.isEmpty { from = first.id }
        replaceMessages(older + messages)
        olderOnServer = page.hasOlder ?? false
        if older.isEmpty { rebuild() }
        return !older.isEmpty || !olderOnServer
    }
    func loadNewer() async {
        guard hasNewer, !paging, let app, let last = messages.last else { return }
        paging = true; defer { paging = false }
        let run = generation, request = navigation
        guard let page = try? await app.api.chat("", asking(["newer": last.id, "limit": "50"]), as: ChatPage.self), run == generation, request == navigation, hasNewer, messages.last?.id == last.id else { return }
        for message in page.replies ?? [] { quoted[message.id] = message }
        hasNewer = page.hasNewer ?? false; if !hasNewer { arrivals = 0; parked = nil }
        take(page.events)
        merge(page.messages, live: false); rebuild()
    }
    /// Makes a message visible that may be years away. Returns false when it no longer exists.
    func bring(_ id: String) async -> Bool {
        navigation += 1
        let request = navigation
        if rows.contains(where: { $0.id == id }) { return true }
        if let index = slots[id] { let next = max(0, index - 20); from = next == 0 ? nil : messages[next].id; rebuild(); return true }
        guard let app, !legacy, let page = try? await app.api.chat("", asking(["around": id, "limit": "40"]), as: ChatPage.self), request == navigation, !Task.isCancelled, page.messages.contains(where: { $0.id == id }) else { return false }
        for message in page.replies ?? [] { quoted[message.id] = message }
        if !hasNewer, page.hasNewer == true, !messages.isEmpty { parked = (Array(messages.suffix(250)), olderOnServer || messages.count > 250) }
        take(page.events); replaceMessages(page.messages); from = nil; olderOnServer = page.hasOlder ?? false; hasNewer = page.hasNewer ?? false; rebuild()
        return true
    }
    /// Back at the end and out of sight: the long way that was scrolled up is put away again.
    func trim() {
        guard !hasNewer, messages.count > Self.shownAtOnce else { return }
        let next = messages[messages.count - Self.shownAtOnce].id
        if from != next { from = next; rebuild() }
    }
    /// A conversation never gets heavier the longer somebody scrolls: what lies far away from the place being read is put away again.
    /// The end stays at hand, so the way back needs no connection.
    static let most = 700
    func lighten(around id: String?) {
        guard !paging, !legacy, messages.count > Self.most, let id, let index = slots[id] else { return }
        let low = max(0, min(index - Self.most / 2, messages.count - Self.most)), high = min(messages.count, low + Self.most)
        if high < messages.count, messages.count - high > 100 {
            if !hasNewer { parked = (Array(messages.suffix(250)), true) }
            replaceMessages(Array(messages[..<high])); hasNewer = true
        }
        if low > 100 { if let from, let at = slots[from], at <= low { self.from = nil }; replaceMessages(Array(messages[low...])); olderOnServer = true }
        if let first = messages.first?.date, let last = messages.last?.date { events = events.filter { $0.value.date >= first && (!hasNewer || $0.value.date <= last) } }
        rebuild()
    }
    func showNewest() async {
        navigation += 1
        let request = navigation
        if returnToEnd() { return }
        guard let app, hasNewer, let page = try? await app.api.chat("", asking(["limit": "50"]), as: ChatPage.self),
              request == navigation, !Task.isCancelled, hasNewer else { return }
        replaceMessages(page.messages); from = nil; olderOnServer = page.hasOlder ?? false; hasNewer = false; arrivals = 0; absorb(page, position: false, replacing: true)
    }
    func seenNewest() { if arrivals != 0, !hasNewer { arrivals = 0 } }

    /// Offline or back again can also arrive with a normal sync; the line under the last message follows.
    func partnerReachabilityChanged() { rebuild() }

    // MARK: Rows

    private var undeliveredStatus: String {
        guard let partner = app?.partner, partner.presence?.offline != nil, partner.presence?.watchOnly != true else { return "Gesendet" }
        return "Eingereiht · wartet auf \(partner.displayName)"
    }
    private func rebuild() {
        let calendar = Calendar.current, me = self.me
        let sender = ChatSender.shared
        // Older compilers trip over a local name that is also used in the lines before it, hence `all`.
        let all: [ChatMessage] = self.messages
        var start = 0
        if let from { start = slots[from] ?? 0 }
        let messages: ArraySlice<ChatMessage> = all[start...]
        let hasOlder: Bool = olderOnServer || start > 0
        if self.hasOlder != hasOlder { self.hasOlder = hasOlder }
        var list: [(ChatMessage, ChatRow.Outgoing?)] = messages.map { ($0, nil) }
        if !hasNewer {
            for item in sender.items where item.plan == nil && slots[item.id] == nil { list.append((ChatMessage(id: item.id, ownerID: me, date: item.date.addingTimeInterval(clockOffset), payload: item.payload), .init(failure: item.failure, hasFiles: !item.files.isEmpty))) }
        }
        if legacy { list += underway.map { ($0, .init(failure: nil, hasFiles: false)) } }
        let previous = rows
        var result: [ChatRow] = []; result.reserveCapacity(list.count + 20)
        // Cards from pages that are not loaded wait until somebody scrolls there.
        let earliest: Date = hasOlder ? messages.first?.date ?? .distantPast : .distantPast
        let latest: Date = hasNewer ? messages.last?.date ?? .distantFuture : .distantFuture
        let open: [ChatEvent] = events.values.filter { event in
            guard !event.deleted, !event.refs.isEmpty, !hiddenEvents.contains(event.group.rawValue) else { return false }
            return event.date >= earliest && event.date <= latest
        }
        var waiting: [ChatEvent] = open.sorted { $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date }
        func between(_ start: Date?, _ end: Date?) -> Bool { waiting.last.map { event in event.date < end ?? .distantFuture } ?? false }
        var shown: Date?
        func place(before end: Date?) {
            while let event = waiting.last, end == nil || event.date < end! {
                waiting.removeLast()
                if shown.map({ !calendar.isDate($0, inSameDayAs: event.date) || event.date.timeIntervalSince($0) > 6 * 3600 }) ?? true { result.append(ChatRow(id: "day-" + event.id, kind: .day(event.date))) }
                result.append(ChatRow(id: event.id, kind: .event, event: event)); shown = event.date
            }
        }
        let lastRead = list.last { $0.0.ownerID == me && !$0.0.deleted && $0.0.readAt != nil }?.0.id
        let lastMine = list.last { $0.0.ownerID == me && !$0.0.deleted && $0.1 == nil }?.0
        for (index, entry) in list.enumerated() {
            let (message, outgoing) = entry
            let interrupted = between(nil, message.date); place(before: message.date)
            let before = index > 0 ? list[index - 1].0 : nil, after = index + 1 < list.count ? list[index + 1].0 : nil
            // shown is the preceding message or the last intervening card.
            let gap = shown.map { message.date.timeIntervalSince($0) } ?? .infinity
            let pause = gap > 1800 || (shown.map { !calendar.isDate($0, inSameDayAs: message.date) } ?? true)
            if pause { result.append(ChatRow(id: "day-" + message.id, kind: .day(message.date))) }
            let ends = after.map { $0.ownerID != message.ownerID || $0.date.timeIntervalSince(message.date) > 120 || !calendar.isDate($0.date, inSameDayAs: message.date) || between(message.date, $0.date) } ?? true
            let id = shownAs[message.id] ?? message.id
            let first = pause || interrupted || before?.ownerID != message.ownerID || gap > 120
            var status: String?
            if message.id == lastRead, let read = message.readAt.flatMap(ChatClock.date) { status = "Gelesen " + Self.when(read) }
            else if message.id == lastMine?.id { status = message.deliveredAt != nil ? "Zugestellt" : undeliveredStatus }
            if result.count < previous.count, previous[result.count].id == id,
               previous[result.count].first == first, previous[result.count].last == ends,
               previous[result.count].outgoing == outgoing, previous[result.count].status == status,
               previous[result.count].message == message {
                result.append(previous[result.count])
            } else {
                result.append(ChatRow(id: id, kind: .message, message: message, first: first, last: ends, outgoing: outgoing, status: status))
            }
            shown = message.date
        }
        if !hasNewer { place(before: nil) }
        #if DEBUG
        assert(slots.count == self.messages.count && self.messages.indices.allSatisfy { slots[self.messages[$0].id] == $0 })
        #endif
        if result != previous { rows = result }
    }
    static func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return time }
        if Calendar.current.isDateInYesterday(date) { return "gestern, " + time }
        return date.formatted(.dateTime.day().month().hour().minute())
    }

    // MARK: Sending and changing

    /// Kept in the outbox until the server has it, then on the server until its time. It never shows up as a message before.
    func plan(_ payload: ChatPayload, drafts: [ChatDraft] = [], at time: ChatPlanTime, shrink: Bool = ChatShrink.on) -> Bool {
        do { try ChatSender.shared.add(payload, drafts: drafts, plan: time, shrink: shrink); lastTyping = .distantPast; return true }
        catch { self.error = "Die Nachricht konnte nicht vorbereitet werden: " + error.localizedDescription; return false }
    }
    func send(_ payload: ChatPayload, drafts: [ChatDraft] = [], shrink: Bool = ChatShrink.on) {
        if legacy { Task { await sendLegacy(payload, drafts) }; return }
        #if DEBUG
        if scope == "preview" { let sent = ChatMessage(id: UUID().uuidString, ownerID: me, date: .now, payload: payload); if hasNewer { park([sent]) } else { appendMessage(sent) }; rebuild(); localSend += 1; effect = ChatEffectShow(sent.id, payload); return }
        #endif
        do {
            let item = try ChatSender.shared.add(payload, drafts: drafts, shrink: shrink)
            localSend += 1
            lastTyping = .distantPast
            if payload.effect != nil { played.insert(item.id); if let show = ChatEffectShow(item.id, payload) { effect = show } }
        } catch { self.error = "Die Nachricht konnte nicht vorbereitet werden: " + error.localizedDescription }
    }
    private func change(_ call: () async throws -> ChatAnswer) async -> Bool {
        do { let answer = try await call(); withAnimation(.spring(duration: 0.4, bounce: 0.25)) { merge([answer.message], live: false); rebuild() }; save(); return true }
        catch { self.error = error.localizedDescription; Haptics.warning(); return false }
    }
    func edit(_ message: ChatMessage, text: String, looks: [TextSpan] = []) async -> Bool {
        guard let app else { return false }
        return await change {
            var body: [String: Any] = ["text": text]
            if formats { body["formats"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(looks)) }
            return try await app.api.chatPost("/messages/\(message.id)/edit", body, as: ChatAnswer.self)
        }
    }
    func delete(_ message: ChatMessage) async -> Bool {
        guard let app else { return false }
        if legacy { return await app.deleteRecord(SharedRecord(id: message.id, kind: .chat, ownerID: message.ownerID, payload: RecordPayload(), createdAt: message.createdAt, updatedAt: message.updatedAt)) }
        let done = await change { try await app.api.execute(try app.api.request(path: "/v1/chat/messages/\(message.id)", method: "DELETE"), as: ChatAnswer.self) }
        if done { ChatMedia.shared.forget(message) }
        return done
    }
    func transcribe(_ message: ChatMessage) async {
        guard let app, !legacy else { return }
        if SpeechEngine.chosen == .openai, app.features?.speechReady != true { error = "Auf eurem Server fehlt noch der OpenAI-Schlüssel. Du kannst Aufnahmen auch direkt auf diesem iPhone umwandeln: Einstellungen, „Sprachnachrichten & Text“."; Haptics.warning(); return }
        guard SpeechEngine.chosen == .device else { _ = await change { try await app.api.chatPost("/messages/\(message.id)/transcribe", [:], as: ChatAnswer.self) }; return }
        // The recording is turned into words here. If that fails it stays without words; it is never sent somewhere else instead.
        guard let item = message.payload.items.first(where: { $0.kind == .audio }) else { return }
        do {
            let words = try await LocalSpeech.shared.words(of: ChatMedia.shared.file(item, api: app.api))
            _ = await change { try await app.api.chatPost("/messages/\(message.id)/transcript", ["text": words.isEmpty ? "(Keine Worte erkannt)" : words], as: ChatAnswer.self) }
        } catch { self.error = error.localizedDescription; Haptics.warning() }
    }
    func react(_ message: ChatMessage, _ emoji: String?, big: Bool = false) {
        if legacy { error = "Reaktionen brauchen das neue Server-Update. Danach geht es sofort."; return }
        guard let app, !legacy else { return }
        if big, let emoji { burst = (UUID().uuidString, emoji, "") }  // the sender sees what the other one will get
        guard let index = slots[message.id] else {
            // A pinned message from far up, shown without its neighbours.
            Task { _ = await change { try await app.api.chatPost("/messages/\(message.id)/react", ["emoji": emoji ?? NSNull(), "super": big], as: ChatAnswer.self) } }
            return
        }
        // Visible at once; the server's answer replaces it.
        withAnimation(.spring(duration: 0.4, bounce: 0.45)) {
            messages[index].reactions.removeAll { $0.userID == me }
            if let emoji { messages[index].reactions.append(ChatReaction(userID: me, emoji: emoji, big: big ? true : nil)) }
            rebuild()
        }
        Haptics.impact(.light)
        guard scope != "preview" else { return }
        Task {
            let done = await change { try await app.api.chatPost("/messages/\(message.id)/react", ["emoji": emoji ?? NSNull(), "super": big], as: ChatAnswer.self) }
            if !done, let index = slots[message.id] { messages[index].reactions = message.reactions; rebuild() }
        }
    }
    func pin(_ message: ChatMessage, _ on: Bool) async { guard let app else { return }; if await change({ try await app.api.chatPost("/messages/\(message.id)/pin", ["pinned": on], as: ChatAnswer.self) }) { pinned.removeAll { $0 == message.id }; if on { pinned.insert(message.id, at: 0) } } }
    func setTheme(_ value: ChatTheme) async -> Bool {
        guard let app else { return false }
        let old = theme
        withAnimation(.easeInOut(duration: 0.4)) { theme = value }
        guard scope != "preview" else { return true }
        do {
            guard let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any] else { return false }
            struct Answer: Decodable { let theme: ChatTheme? }
            theme = try await app.api.chatPost("/theme", body, as: Answer.self).theme ?? value; save(); return true
        } catch { theme = old; self.error = error.localizedDescription; return false }
    }
    func readThrough() async {
        greet()
        guard let app, !legacy, seen, !hasNewer, let last = messages.last(where: { $0.ownerID != me && !$0.deleted }), last.readAt == nil else { return }
        let run = generation
        guard reading.insert(last.id).inserted else { return }
        defer { if run == generation { reading.remove(last.id) } }
        for message in messages where message.ownerID != me && message.payload.autoplay == true { UserDefaults.standard.set(true, forKey: "rjlove.opened." + message.id) }
        struct Answer: Decodable { let read: Int }
        if (try? await app.api.chatPost("/read", ["through": last.id], as: Answer.self)) != nil, run == generation { count(0) }
    }
    var topics: Bool { !legacy && app?.features?.tagsEnabled == true }
    func type(_ kind: String = "text") {
        guard let app, !legacy, sending == nil, scope != "preview", Date.now.timeIntervalSince(lastTyping) > 3 else { return }
        lastTyping = .now
        Task { _ = try? await app.api.chatPost("/typing", ["active": true, "kind": kind == "dictate" && app.features?.dictatingEnabled != true ? "text" : kind], as: EmptyResponse.self) }
    }
    func stopTyping() {
        guard let app, !legacy, sending == nil, lastTyping != .distantPast else { return }
        lastTyping = .distantPast
        Task { _ = try? await app.api.chatPost("/typing", ["active": false], as: EmptyResponse.self) }
    }

    /// "sendet Foto …" under the own name on the other iPhone, for as long as a file is on its way.
    private func announceSending() {
        guard sending == nil, let app, !legacy, scope != "preview", app.features?.sendingEnabled == true, ChatSender.shared.sendingKind != nil else { return }
        sending = Task { [weak self] in
            // Small files are there before anyone could read the line.
            try? await Task.sleep(for: .milliseconds(350))
            while !Task.isCancelled, let kind = ChatSender.shared.sendingKind {
                _ = try? await app.api.chatPost("/typing", ["active": true, "kind": kind], as: EmptyResponse.self)
                for _ in 0..<16 where ChatSender.shared.sendingKind == kind { try? await Task.sleep(for: .milliseconds(250)) }
            }
            _ = try? await app.api.chatPost("/typing", ["active": false], as: EmptyResponse.self)
            self?.sending = nil; self?.lastTyping = .distantPast
        }
    }

    // MARK: Effects

    /// The newest unread effect plays once, and only when the chat can really be seen: right away, or later when somebody comes back to it.
    func greet(after delay: Double = 0.4) {
        guard seen else { return }
        playSupers()
        let waiting = messages.filter { $0.ownerID != me && $0.readAt == nil && $0.payload.effect != nil && !$0.deleted && !played.contains($0.id) }
        guard let message = waiting.last, message.payload.playable != nil else { return }
        let ids = Set(waiting.map(\.id)); played.formUnion(ids)
        let play = { [self] in
            if let show = ChatEffectShow(message.id, message.payload) { effect = show } else { landing = message.id; NotificationCenter.default.post(name: .chatEffectLanded, object: message.id) }
        }
        guard delay > 0 else { play(); return }
        Task { try? await Task.sleep(for: .seconds(delay)); if seen { play() } else { played.subtract(ids) } }
    }

    /// One after the other, oldest first, and only while the chat can really be seen. Until then they wait on the server.
    private func playSupers() {
        guard seen, burst == nil, let next = waitingSupers.last(where: { !playedSupers.contains($0.key) }) else { return }
        // A page or sheet lies above the conversation: it plays as soon as that is gone.
        guard uncovered else {
            guard supersLater == nil else { return }
            supersLater = Task { try? await Task.sleep(for: .milliseconds(700)); supersLater = nil; playSupers() }
            return
        }
        playedSupers.insert(next.key)
        let words = message(next.recordID).map { $0.payload.effect == "ink" ? "Geheimtinte" : $0.payload.summary } ?? ""
        let name = app?.partner?.displayName ?? "Schatzi"
        burst = (next.key, next.emoji, words.isEmpty ? "Super-Reaktion von \(name)" : "\(name) zu „\(words.prefix(60))“")
        guard let app, scope != "preview" else { return }
        struct Answer: Decodable { let seen: Bool }
        Task { _ = try? await app.api.chatPost("/messages/\(next.recordID)/super-seen", ["at": next.at], as: Answer.self) }
    }
    /// Nothing lies above the conversation or the start page.
    var uncovered: Bool {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return window?.rootViewController?.presentedViewController == nil && NoticeCenter.shared.showing == nil && !NapCenter.shared.asking
    }
    var playing: Bool { burst != nil || effect != nil }
    func burstEnded() { burst = nil; Task { try? await Task.sleep(for: .milliseconds(250)); playSupers() } }
    #if DEBUG
    func previewBurst(_ emoji: String) { burst = (UUID().uuidString, emoji, "Sonne zu „Bis später“") }
    #endif

    func loadPinned() async {
        guard scope != "preview" else { pinnedMessages = messages.filter { pinned.contains($0.id) }; return }
        let known = pinned.compactMap(message)
        if known.count == pinned.count { pinnedMessages = known; return }
        if pinnedMessages.isEmpty { pinnedMessages = known }
        guard let app, !legacy, let page = try? await app.api.chat("/shared", ["kind": "pinned", "offset": "0"], as: ChatFindings.self) else { return }
        pinnedMessages = page.messages
    }

    // MARK: Older servers

    private func adoptLegacy() {
        guard let app else { return }
        replaceMessages(app.records.filter { $0.kind == .chat }.compactMap { record in
            guard let data = try? JSONEncoder().encode(record), var message = try? JSONDecoder().decode(ChatMessage.self, from: data) else { return nil }
            message.hasPoster = record.payload.posterBase64 != nil
            if let id = message.payload.items.first?.assetID, let poster = record.payload.posterBase64.flatMap({ Data(base64Encoded: $0) }), let image = UIImage(data: poster) { ChatMedia.shared.keep(image, for: id) }
            return message
        }.sorted(by: <))
        olderOnServer = false; rebuild()
    }
    private func sendLegacy(_ payload: ChatPayload, _ drafts: [ChatDraft]) async {
        guard let app else { return }
        guard drafts.isEmpty, payload.place == nil else { error = "Anhänge brauchen das neue Server-Update 13.0.0."; return }
        var old = RecordPayload(text: payload.text); old.referenceID = payload.referenceID; old.notificationPriority = payload.notificationPriority
        // Visible at once, not only after the answer of the server.
        let id = "local-" + UUID().uuidString, message = ChatMessage(id: id, ownerID: me, date: .now, payload: payload)
        underway.append(message); localSend += 1; rebuild()
        let saved = await app.saveRecord(kind: .chat, payload: old)
        underway.removeAll { $0.id == id }
        if let saved { shownAs[saved.id] = id; adoptLegacy() }
        else {
            rebuild()
            DraftText.shared.set([payload.text ?? "", DraftText.shared.text].filter { !$0.isEmpty }.joined(separator: "\n"))
        }
    }

    private func save() {
        guard scope != "preview", !hasNewer else { return }
        saver?.cancel()
        saver = Task { try? await Task.sleep(for: .seconds(0.8)); guard !Task.isCancelled else { return }
            let recent = Array(messages.suffix(250)), needed = Set(recent.compactMap(\.payload.replyTo))
            ChatArchive.save(.init(scope: scope, messages: recent, quoted: quoted.values.filter { needed.contains($0.id) }, events: wantsEvents ? events.values.filter { $0.date >= recent.first?.date ?? .distantPast || recent.count < 250 } : nil, seq: seq, theme: theme, pinned: pinned)); WidgetCenter.shared.reloadTimelines(ofKind: LoveWidgetLink.chatKind) }
    }
    #if DEBUG
    /// Everything that can happen to the list while somebody types, for the stress test.
    func disturb(_ step: Int) {
        switch step % 5 {
        case 0: withAnimation(.smooth(duration: 0.3)) { typing = typing == nil ? "text" : nil }
        case 1: typing = nil; appendMessage(ChatMessage(id: UUID().uuidString, ownerID: step % 2 == 0 ? me : "partner", date: .now, payload: { var p = ChatPayload(); p.text = String(repeating: "Hallo du ", count: step % 13 + 1); return p }())); rebuild()
        case 2: let first = messages.first?.date ?? .now; messages = (0..<50).map { n in ChatMessage(id: UUID().uuidString, ownerID: n % 3 == 0 ? me : "partner", date: first.addingTimeInterval(-Double(50 - n) * 300), payload: { var p = ChatPayload(); p.text = String(repeating: "Früher war das so ", count: n % 9 + 1); return p }()) } + messages; indexMessages(); rebuild()
        case 3: if let index = messages.indices.last { messages[index].reactions = [ChatReaction(userID: me, emoji: "❤️")]; rebuild() }
        default: if messages.count > 900 { messages.removeFirst(messages.count - 60); indexMessages(); rebuild() }
        }
    }
    /// Like a search result far back: what is newest is not here.
    func pretendFar(_ on: Bool = true) {
        if on { parked = (messages, olderOnServer); hasNewer = true; replaceMessages(Array(messages.prefix(40))); from = nil; rebuild() } else { _ = returnToEnd() }
    }
    func pretendTyping(_ kind: String) { typing = kind; rebuild() }
    func loadPreview() { let sample = ChatSamples.make(); replaceMessages(sample.messages); for event in ChatSamples.events() { events[event.id] = event }; theme = sample.theme; typing = ProcessInfo.processInfo.arguments.contains("--typing") ? "text" : nil; pinned = sample.pinned; rebuild() }
    #endif
}

/// The last messages for reading without a connection.
enum ChatArchive {
    struct Content: Codable, Sendable { let scope: String; let messages: [ChatMessage]; let quoted: [ChatMessage]; let events: [ChatEvent]?; let seq: Int; let theme: ChatTheme?; let pinned: [String] }
    private static let queue = DispatchQueue(label: "de.rj.love.chat-archive", qos: .utility)
    private static var file: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RJLove/chat-v1.json") }
    static func load(_ scope: String) -> Content? {
        guard let data = try? Data(contentsOf: file), let content = try? JSONDecoder().decode(Content.self, from: data), content.scope == scope else { return nil }
        return content
    }
    static func save(_ content: Content) {
        queue.async {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(content).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
    static func clear() { queue.sync { try? FileManager.default.removeItem(at: file) } }
}

extension Notification.Name { static let chatEffectLanded = Notification.Name("rjlove.chat-effect-landed") }
