import Foundation

enum RecordKind: String, Codable, CaseIterable, Sendable {
    case note
    case reminder
    case moment
    case geofence
    case calendar
    case chat, wish, milestone, checkin, coupon, gratitude, album, instant, photo_request, ritual, poop, diary, group
}

struct UserProfile: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let accent: String
    let storageLimitMB: Int
    /// Changes with every new picture. Missing on older servers and without a picture.
    var avatar: String? = nil
    var avatarSuggestion: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, accent, avatar
        case avatarSuggestion = "avatar_suggestion"
        case displayName = "display_name"
        case storageLimitMB = "storage_limit_mb"
    }
}

/// What kind of place it is, for its picture.
enum PlaceKind: String, CaseIterable, Identifiable {
    case home, work, school, family, shop, sport, food, heart, other
    init(_ value: String?) { self = value.flatMap(PlaceKind.init(rawValue:)) ?? .other }
    var id: String { rawValue }
    var title: String { switch self { case .home: "Zuhause"; case .work: "Arbeit"; case .school: "Schule"; case .family: "Familie"; case .shop: "Einkaufen"; case .sport: "Sport"; case .food: "Essen"; case .heart: "Lieblingsort"; case .other: "Ort" } }
    var symbol: String { switch self { case .home: "house.fill"; case .work: "briefcase.fill"; case .school: "graduationcap.fill"; case .family: "figure.2.and.child.holdinghands"; case .shop: "cart.fill"; case .sport: "figure.run"; case .food: "fork.knife"; case .heart: "heart.fill"; case .other: "mappin" } }
}

struct PresencePayload: Codable, Hashable, Sendable {
    var latitude: Double?
    var longitude: Double?
    var horizontalAccuracy: Double?
    var altitude: Double?
    /// From 13.11: how exact the height is, the floor, and the name you gave the place.
    var verticalAccuracy: Double?
    var building: Building?
    var place: Spot?
    var speed: Double?
    var course: Double?
    var locationTimestamp: String?
    var batteryLevel: Int?
    var batteryState: String?
    var lowPowerMode: Bool?
    var networkType: String?
    /// "5G", "4G" … on a mobile connection.
    var networkDetail: String?
    var wifiName: String?
    var motion: String?
    var motionConfidence:String?
    var motionUpdatedAt:String?
    var steps: Int?
    var sleepMinutes: Int?
    var sleepScore: Int?
    var healthMetrics: [String: Double]?
    var healthMetricDates:[String:String]?
    var sleepSummary:SleepSummary?
    var healthUpdatedAt: String?
    var locationSharing: Bool?
    var permissions: PhonePermissions?
    var statusMessage: String?
    var appState: String?
    var statusExpiresAt: String?
    var dndUntil: String?
    /// A running quiet time, also one from a plan. Sent from server 13.0.3 on.
    var quiet: Quiet?
    struct Quiet: Codable, Hashable, Sendable { var label: String?; var until: String? }
    /// Somebody lies down for a while, or the Apple Watch noticed that they sleep. Sent from server 13.16.0 on.
    var nap: Nap?
    /// The own watch may say by itself when somebody falls asleep and wakes up.
    var napAuto: Bool?
    struct Nap: Codable, Hashable, Sendable {
        /// nap, rest, or sleep when only the watch says so.
        var kind: String; var since: String; var until: String; var quiet: Bool?; var source: String?; var asleep: Bool?
        /// "phone" when only an iPhone that lies still says so. That is a guess.
        var by: String? = nil
        /// Who or what began it, and noticed the sleep: hand, wrist, watch or phone. From server 13.18.0 on.
        var startedBy: String? = nil, asleepAt: String? = nil, asleepBy: String? = nil
        enum CodingKeys: String, CodingKey { case kind, since, until, quiet, source, asleep, by; case startedBy = "started_by", asleepAt = "asleep_at", asleepBy = "asleep_by" }
        var start: Date { since.rjDate ?? .now }
        var end: Date { until.rjDate ?? .distantPast }
        var byWatch: Bool { source == "watch" }
        var emoji: String { kind == "rest" && asleep != true ? "🛋️" : "😴" }
        private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        /// For the small line under the name.
        var line: String { byWatch ? (by == "phone" ? "schläft wohl seit " : "schläft seit ") + clock(start) : kind == "rest" && asleep != true ? "ruht sich aus bis " + clock(end) : "schläft bis " + clock(end) }
        var title: String { byWatch || asleep == true ? "schläft gerade" : kind == "rest" ? "ruht sich aus" : "macht ein Nickerchen" }
        /// For the bubble beside the picture.
        var bubble: String { emoji + " " + (byWatch ? (by == "phone" ? "Schläft wohl seit " : "Schläft seit ") + clock(start) : (kind == "rest" && asleep != true ? "Ruht" : "Schläft") + " bis " + clock(end)) }
    }
    /// Messages arrive without a sound right now: because of a quiet time or a Focus, and whether an urgent one rings. Sent from server 13.10.1 on.
    var hush: Hush?
    struct Hush: Codable, Hashable, Sendable { var by: String?; var urgent: Bool? }
    /// No connection at all, as far as the server can tell. Sent from server 13.1.0 on.
    var offline: Offline?
    struct Offline: Codable, Hashable, Sendable { var since: String?; var sure: Bool?; var reason: String?; var empty: Bool { reason == "battery" } }
    /// A drive that is certain and still going on. Sent from server 13.5.0 on.
    var driving: Driving?
    struct Driving: Codable, Hashable, Sendable { var tripID: String?; var since: String?; enum CodingKeys: String, CodingKey { case since, tripID = "trip_id" } }
    /// The same with everything that is known about it: car, bus, tram or train. Sent from server 13.6.0 on.
    var ride: Ride?
    struct Ride: Codable, Hashable, Sendable {
        /// car, bus, tram, train, or unknown while the timetable is still being asked.
        var tripID: String?; var since: String?; var vehicle: String?; var standing: Bool?; var distance: Double?; var speed: Double?
        var line: String?; var destination: String?; var stop: String?; var platform: String?; var delay: Int?; var nextStop: String?; var lastStop: String?
        /// Set once it is over, for the one who drove only.
        var arrived: String?
        /// RJ Love was closed over there in the middle of the ride. From server 13.18.0 on.
        var paused: Bool?
        /// Whether the own iPhone shall show it as a Live Activity.
        var activity: Bool?
        enum CodingKeys: String, CodingKey { case since, vehicle, standing, speed, line, destination, stop, platform, delay, arrived, paused, activity; case tripID = "trip_id", distance = "distance_m", nextStop = "next_stop", lastStop = "last_stop" }
    }
    /// What to show: the newer words, or what a server from 13.5 knows.
    var onTheRoad: Ride? { ride ?? driving.map { Ride(tripID: $0.tripID, since: $0.since, vehicle: "car") } }
    /// Somebody runs right now, with the newest pulse if it is shared. Sent from server 13.6.0 on.
    var run: Run?
    struct Run: Codable, Hashable, Sendable { var since: String?; var pulse: Int?; var pulseAt: String?; enum CodingKeys: String, CodingKey { case since, pulse, pulseAt = "pulse_at" }; var words: String { "rennt gerade" + (pulse.map { " · Puls \($0)" } ?? "") } }
    /// The iPhone does not answer, but the watch does.
    var watchOnly: Bool { offline != nil && watch?.only == true }
    /// What the Apple Watch reports about itself. Sent from server 13.4.0 on.
    var watch: Watch?
    struct Spot: Codable, Hashable, Sendable {
        var id: String?
        var name: String
        var kind: String?
        var since: String?
        var symbol: String { PlaceKind(kind).symbol }
    }
    /// Measured by the iPhone. `height` counts from the entrance, `level` is only there when the metres fit a storey.
    struct Building: Codable, Hashable, Sendable {
        var level: Int?
        var height: Double?
        var inside: Bool?
        var sure: Bool?
        var source: String?
        static func floor(_ level: Int) -> String { level == 0 ? "Erdgeschoss" : level > 0 ? "\(level). Stock" : level == -1 ? "Untergeschoss" : "\(-level). Untergeschoss" }
        /// "2. Stock", or careful words when it is not certain.
        var floorWords: String? { level.map { (sure == true ? "" : "vermutlich ") + Self.floor($0) } }
        var heightWords: String? {
            guard source != "venue", let height, abs(height) >= 2 else { return nil }
            return "ca. \(Int(abs(height).rounded())) m " + (height > 0 ? "über" : "unter") + " dem Eingang"
        }
        var words: String { floorWords ?? heightWords ?? "Im Gebäude" }
    }
    struct Watch: Codable, Hashable, Sendable {
        var apart: Bool?; var worn: Bool?; var since: String?; var battery: Int?
        /// Where the shown place comes from, and what the one who looks has chosen: auto, watch or phone.
        var source: String?; var choice: String?
        /// From server 13.4.1 on: the last sign of life, and what is allowed on the watch.
        var seen: String?; var check: Check?
        /// From server 13.5.0 on: RJ Love is open on the watch, how it reaches the server, and whether only the watch still answers.
        var online: Bool?; var network: String?; var only: Bool?
        var networkWords: String? { switch network { case "cellular": "LTE"; case "wifi": "WLAN"; case "phone": "über iPhone"; default: nil } }
        var networkSymbol: String { network == "cellular" ? "antenna.radiowaves.left.and.right" : network == "phone" ? "iphone" : "wifi" }
        struct Check: Codable, Hashable, Sendable {
            var notifications, location, motion, microphone: String?
            var version, system: String?
            var battery: Int?; var charging: Bool?
            struct Right: Identifiable { let id: String; let symbol: String; let answer: String?; let need: String
                var fine: Bool { answer == "yes" }
                var words: String { switch answer { case "yes": "Erlaubt"; case "inUse": "Nur beim Benutzen"; case "no": "Nicht erlaubt"; case "none": "Gibt es dort nicht"; case "open": "Noch nicht gefragt"; default: "Unbekannt" } }
            }
            var rights: [Right] { [
                Right(id: "Mitteilungen", symbol: "bell.fill", answer: notifications, need: "Nachrichten kommen auch ohne iPhone an"),
                Right(id: "Standort", symbol: "location.fill", answer: location, need: "Die Uhr übernimmt den Ort, wenn das iPhone nicht dabei ist"),
                Right(id: "Bewegung", symbol: "figure.walk", answer: motion, need: "Erkennt, ob die Uhr getragen wird"),
                Right(id: "Mikrofon", symbol: "mic.fill", answer: microphone, need: "Sprachnachrichten und Notfallfurz")] }
            /// Without the battery, which changes all the time.
            var mark: String { [notifications, location, motion, microphone, version, system].map { $0 ?? "" }.joined(separator: "|") }
        }
        var alone: Bool { apart == true && worn == true }
        var leftBehind: Bool { apart == true && worn != true }
        var symbol: String { apart != true || online == true ? "applewatch" : alone ? "applewatch.radiowaves.left.and.right" : "applewatch.slash" }
        var words: String { apart != true ? "Apple Watch verbunden" : alone ? "Nur mit der Uhr unterwegs" : "Ohne Uhr unterwegs" }
    }
    /// Radio break of up to eight hours, with the words for the other person.
    var radioPauseUntil: String?
    var radioPauseMessage: String?
    /// An iOS Focus is switched on. iOS never tells which one.
    var focused: Bool?
    var audio: AudioPresence?
    var music: MusicPresence?
    var deviceName: String?
    var appVersion: String?
    /// From server 13.2.0 on.
    var iosVersion: String?
    var thermal: String?
    /// From server 13.2.1 on: minimal, moderate or good, as iOS judges it.
    var linkQuality: String?
    var reportedAt: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case latitude, longitude, altitude, speed, course, steps, motion, building, place
        case verticalAccuracy = "vertical_accuracy"
        case motionConfidence="motion_confidence",motionUpdatedAt="motion_updated_at"
        case horizontalAccuracy = "horizontal_accuracy"
        case locationTimestamp = "location_timestamp"
        case batteryLevel = "battery_level"
        case batteryState = "battery_state"
        case lowPowerMode = "low_power_mode"
        case networkType = "network_type"
        case networkDetail = "network_detail"
        case wifiName = "wifi_name"
        case sleepMinutes = "sleep_minutes"
        case sleepScore = "sleep_score"
        case healthMetrics = "health_metrics"
        case healthMetricDates="health_metric_dates",sleepSummary="sleep_summary"
        case healthUpdatedAt = "health_updated_at"
        case locationSharing = "location_sharing", permissions
        case statusMessage = "status_message"
        case appState = "app_state"
        case statusExpiresAt = "status_expires_at", dndUntil = "dnd_until", focused, audio, music, quiet, nap, napAuto = "nap_auto", hush, offline, watch, driving, ride, run
        case radioPauseUntil = "radio_pause_until", radioPauseMessage = "radio_pause_message"
        case deviceName = "device_name"
        case appVersion = "app_version", iosVersion = "ios_version", thermal, linkQuality = "link_quality"
        case reportedAt = "reported_at"
        case updatedAt = "updated_at"
    }
}

/// What an iPhone allows RJ Love. Every value is optional so older versions stay compatible.
struct PhonePermissions: Codable, Hashable, Sendable {
    var location: String?
    var precise: Bool?
    var backgroundLocation: Bool?
    var notifications: Bool?
    var microphone: Bool?
    var backgroundRefresh: Bool?
    var radio: Bool?
    var radioReady: Bool?
    var closed: Bool?
    var focusAllowed: Bool?
    /// Media volume of the iPhone, 0...1.
    var outputVolume: Double?
    var backgroundStartAt: String?
    var pushReceivedAt: String?
    enum CodingKeys: String, CodingKey {
        case location, precise, notifications, microphone, radio, closed
        case backgroundLocation = "background_location", backgroundRefresh = "background_refresh"
        case focusAllowed = "focus_allowed", outputVolume = "output_volume"
        case radioReady = "radio_ready", backgroundStartAt = "background_start_at", pushReceivedAt = "push_received_at"
    }
}

struct PartnerSnapshot: Codable, Identifiable, Hashable, Sendable {
    let id: String
    /// The nickname when this person gave one, otherwise the name of the account.
    var displayName: String
    let accent: String
    let storageLimitMB: Int
    /// Only there while a nickname takes its place (13.2).
    var realName: String? = nil
    var presence: PresencePayload?
    var avatar: String? = nil
    var avatarSuggestion: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, accent, presence, avatar
        case avatarSuggestion = "avatar_suggestion", realName = "real_name"
        case displayName = "display_name"
        case storageLimitMB = "storage_limit_mb"
    }
}

struct MomentComment: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var authorID: String
    var authorName: String
    var text: String
    var createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, text
        case authorID = "author_id"
        case authorName = "author_name"
        case createdAt = "created_at"
    }
}

struct MomentReaction: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(authorID)-\(emoji)" }
    var authorID: String
    var emoji: String

    enum CodingKeys: String, CodingKey {
        case emoji
        case authorID = "author_id"
    }
}

struct RecordPayload: Codable, Hashable, Sendable {
    var notificationPriority:String? = nil
    var title: String?
    var text: String?
    var message: String?
    var dueAt: String?
    var targetID: String?
    var alarmEnabled: Bool?
    var completed: Bool?
    var caption: String?
    var imageBase64: String?
    var mimeType: String?
    var comments: [MomentComment]?
    var reactions: [MomentReaction]?
    var name: String?
    var latitude: Double?
    var longitude: Double?
    var radius: Double?
    var placeKind: String? = nil
    var notifyOnEnter: Bool?
    var notifyOnExit: Bool?
    var startAt: String?
    var endAt: String?
    var notes: String?
    var location: String?
    var assetIDs: [String]? = nil
    var mediaKind: String? = nil
    var albumID: String? = nil
    var capturedAt: String? = nil
    var posterBase64: String? = nil
    var autoplay: Bool? = nil
    var urgency: Double? = nil
    var referenceID: String? = nil
    var recurrence: String? = nil
    var reminderSync: Bool? = nil
    var calendarSync: Bool? = nil
    var requestID: String? = nil
    var countdownType: String? = nil
    var day: String? = nil
    var legacyImage:Bool? = nil
    var duration:Int? = nil
    var rating:Int? = nil
    var emoji:String? = nil
    /// 8.0 diary: "personal" (one author) or "together" (a shared page both partners may continue).
    var entryType:String? = nil
    var aiAssisted:Bool? = nil
    /// 9.0 diary context and group chat.
    var tags:String? = nil
    var template:String? = nil
    var context:String? = nil
    var ai:Bool? = nil
    var model:String? = nil
    var requestedBy:String? = nil
    var sources:String? = nil
    var audioSeconds:Double? = nil

    enum CodingKeys: String, CodingKey {
        case notificationPriority="notification_priority"
        case title, text, message, completed, caption, comments, reactions, name
        case latitude, longitude, radius, notes, location, placeKind = "place_kind"
        case dueAt = "due_at"
        case targetID = "target_id"
        case alarmEnabled = "alarm_enabled"
        case imageBase64 = "image_base64"
        case mimeType = "mime_type"
        case notifyOnEnter = "notify_on_enter"
        case notifyOnExit = "notify_on_exit"
        case assetIDs = "asset_ids", mediaKind = "media_kind", albumID = "album_id", capturedAt = "captured_at", posterBase64 = "poster_base64", autoplay, urgency, referenceID = "reference_id", recurrence, reminderSync = "reminder_sync", calendarSync = "calendar_sync", requestID = "request_id"
        case countdownType = "countdown_type", day, duration, rating, emoji
        case legacyImage="legacy_image"
        case entryType="entry_type", aiAssisted="ai_assisted"
        case tags, template, context, ai, model, sources
        case requestedBy="requested_by", audioSeconds="audio_seconds"
        case startAt = "start_at"
        case endAt = "end_at"
    }

    init(
        title: String? = nil,
        text: String? = nil,
        message: String? = nil,
        dueAt: String? = nil,
        targetID: String? = nil,
        alarmEnabled: Bool? = nil,
        completed: Bool? = nil,
        caption: String? = nil,
        imageBase64: String? = nil,
        mimeType: String? = nil,
        comments: [MomentComment]? = nil,
        reactions: [MomentReaction]? = nil,
        name: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        radius: Double? = nil,
        notifyOnEnter: Bool? = nil,
        notifyOnExit: Bool? = nil,
        startAt: String? = nil,
        endAt: String? = nil,
        notes: String? = nil,
        location: String? = nil
    ) {
        self.title = title
        self.text = text
        self.message = message
        self.dueAt = dueAt
        self.targetID = targetID
        self.alarmEnabled = alarmEnabled
        self.completed = completed
        self.caption = caption
        self.imageBase64 = imageBase64
        self.mimeType = mimeType
        self.comments = comments
        self.reactions = reactions
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.notifyOnEnter = notifyOnEnter
        self.notifyOnExit = notifyOnExit
        self.startAt = startAt
        self.endAt = endAt
        self.notes = notes
        self.location = location
    }
}

struct SharedRecord: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: RecordKind
    let ownerID: String
    var payload: RecordPayload
    let createdAt: String
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, kind, payload
        case ownerID = "owner_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct RemoteCommand: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let ownerID: String
    let targetID: String
    let kind: String
    let payload: CommandPayload
    let dueAt: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id, kind, payload
        case ownerID = "owner_id"
        case targetID = "target_id"
        case dueAt = "due_at"
        case createdAt = "created_at"
    }
}

struct CommandPayload: Codable, Hashable, Sendable {
    let message: String
    var transport: String? = nil
    /// Falls into the receiver's quiet time and must not ring.
    var quiet: Bool? = nil
}

struct RemoteEvent: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let kind: String
    let title: String
    let body: String
    var externalDelivery: Bool? = nil
    let createdAt: String
    var payload: Extra? = nil
    struct Extra: Codable, Hashable, Sendable { var silent: Bool? }
    var silent: Bool { payload?.silent == true }

    enum CodingKeys: String, CodingKey {
        case id, kind, title, body, payload
        case externalDelivery = "external_delivery"
        case createdAt = "created_at"
    }
}

struct ServerFeatures: Codable, Hashable, Sendable {
    let audioStudioEnabled: Bool?
    let apnsEnabled: Bool
    let lowBatteryThreshold: Int
    let maxRequestMB: Int
    var journeyEnabled: Bool? = nil
    var messengerEnabled: Bool? = nil
    var chatEventsEnabled: Bool? = nil, searchEnabled: Bool? = nil
    var speechEnabled: Bool? = nil, speechReady: Bool? = nil
    var loveNotesEnabled: Bool? = nil
    /// From 13.0.1: profile pictures, "sendet Foto …" and topics.
    var avatarEnabled: Bool? = nil, sendingEnabled: Bool? = nil, tagsEnabled: Bool? = nil
    /// From 13.0.3: quiet time of any kind is seen by both and can be changed for once.
    var quietEnabled: Bool? = nil
    /// From 13.1.0: offline detection and what is around both iPhones.
    var surroundingsEnabled: Bool? = nil
    /// From 13.2.0: big reactions, coloured messages and nicknames.
    var superReactionsEnabled: Bool? = nil, messageColorEnabled: Bool? = nil, nicknameEnabled: Bool? = nil
    var profileRefreshEnabled: Bool? = nil
    /// From 13.3.0.
    var liveEnabled: Bool? = nil, silentEnabled: Bool? = nil, scheduledEnabled: Bool? = nil, surprisesEnabled: Bool? = nil
    var fartStatusEnabled: Bool? = nil, storageEnabled: Bool? = nil, localTranscriptEnabled: Bool? = nil
    /// From 13.4.0: the watch without the iPhone.
    var watchEnabled: Bool? = nil
    /// From server 13.10.1 on: the watch can be asked for its place.
    var watchLocateEnabled: Bool? = nil
    /// From 13.11.0: shared places with rules for days and hours.
    var placesEnabled: Bool? = nil
    /// From 13.6.0: bus and train, corrections, the ride as a Live Activity, and how far somebody listened.
    var rideFinishEnabled: Bool? = nil
    /// From 13.18.0: the batteries over time, and figures about the conversation.
    var batteryHistoryEnabled: Bool? = nil, chatNumbersEnabled: Bool? = nil
    var rideEnabled: Bool? = nil, voiceHeardEnabled: Bool? = nil
    /// From 13.7.0: place alerts, rules, birthdays and the company on the way.
    var careEnabled: Bool? = nil
    /// From 13.8.0.
    var duetEnabled: Bool? = nil
    /// From 13.9.0: which song the other one is playing, and the collection of stickers.
    var hearingEnabled: Bool? = nil, stickersEnabled: Bool? = nil
    /// From 13.10.0: voice calls, protected pictures, and dictating shown as such.
    var callsEnabled: Bool? = nil, guardedEnabled: Bool? = nil, dictatingEnabled: Bool? = nil, formatsEnabled: Bool? = nil, napEnabled: Bool? = nil, sleepEnabled: Bool? = nil, homeShareEnabled: Bool? = nil
    /// From 13.13.0: notes that open over the chat, topics that can be renamed and deleted, the album page by page.
    var noticeEnabled: Bool? = nil, topicsEditable: Bool? = nil, loveNotesPaged: Bool? = nil, effectsEnabled: Bool? = nil
    /// From 13.20.0: late data, single refresh, goodbye of the server, days of the timeline.
    var pulseEnabled: Bool? = nil
    var latestAppVersion: String? = nil
    var widgetURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case superReactionsEnabled = "super_reactions_enabled", messageColorEnabled = "message_color_enabled", formatsEnabled = "formats_enabled", napEnabled = "nap_enabled", sleepEnabled = "sleep_enabled", homeShareEnabled = "home_share_enabled", nicknameEnabled = "nickname_enabled"
        case liveEnabled = "live_enabled", silentEnabled = "silent_enabled", scheduledEnabled = "scheduled_enabled", surprisesEnabled = "surprises_enabled"
        case fartStatusEnabled = "fart_status_enabled", storageEnabled = "storage_enabled", localTranscriptEnabled = "local_transcript_enabled"
        case quietEnabled = "quiet_enabled", surroundingsEnabled = "surroundings_enabled"
        case avatarEnabled = "avatar_enabled", sendingEnabled = "sending_enabled", tagsEnabled = "tags_enabled"
        case speechEnabled = "speech_enabled", speechReady = "speech_ready"
        case chatEventsEnabled = "chat_events_enabled", searchEnabled = "search_enabled"
        case messengerEnabled = "messenger_enabled", journeyEnabled = "journey_enabled", loveNotesEnabled = "love_notes_enabled", profileRefreshEnabled = "profile_refresh_enabled"
        case watchEnabled = "watch_enabled", watchLocateEnabled = "watch_locate_enabled", placesEnabled = "places_enabled", rideEnabled = "ride_enabled", rideFinishEnabled = "ride_finish_enabled", batteryHistoryEnabled = "battery_history_enabled", chatNumbersEnabled = "chat_numbers_enabled", voiceHeardEnabled = "voice_heard_enabled", careEnabled = "care_enabled", duetEnabled = "duet_enabled", hearingEnabled = "hearing_enabled", callsEnabled = "calls_enabled", guardedEnabled = "guarded_enabled", dictatingEnabled = "dictating_enabled", stickersEnabled = "stickers_enabled"
        case pulseEnabled = "pulse_enabled", noticeEnabled = "notice_enabled", topicsEditable = "topics_editable", loveNotesPaged = "love_notes_paged", effectsEnabled = "effects_enabled"
        case latestAppVersion = "latest_app_version", widgetURL = "widget_url"
        case audioStudioEnabled = "audio_studio_enabled"
        case apnsEnabled = "apns_enabled"
        case lowBatteryThreshold = "low_battery_threshold"
        case maxRequestMB = "max_request_mb"
    }
}

#if !os(watchOS)
struct BootstrapResponse: Codable, Sendable {
    let farts: [FartClip]?
    let serverTime: String
    let localDay: String
    let me: UserProfile
    let partners: [PartnerSnapshot]
    let myPresence: PresencePayload?
    let thoughts: [String: Int]
    let records: [SharedRecord]
    let commands: [RemoteCommand]
    let events: [RemoteEvent]
    let storageUsedBytes: Int
    var deletedRecordIDs:[String]? = nil
    var storageByUser: [String:Int]? = nil
    var thoughtHistory: [ThoughtEvent]? = nil
    var lastOpened: [String:String]? = nil
    var openedRecords: [OpenedRecord]? = nil
    var preferences: UserPreferences? = nil
    var activity: [String:PartnerActivity]? = nil
    var walkieUnplayed: Int? = nil
    var dailyQuestion: DailyQuestionState? = nil
    let features: ServerFeatures

    enum CodingKeys: String, CodingKey {
        case me, partners, thoughts, records, commands, events, features, farts, preferences, activity
        case serverTime = "server_time"
        case localDay = "local_day"
        case myPresence = "my_presence"
        case deletedRecordIDs = "deleted_record_ids"
        case walkieUnplayed = "walkie_unplayed", dailyQuestion = "daily_question"
        case storageUsedBytes = "storage_used_bytes", storageByUser = "storage_by_user", thoughtHistory = "thought_history", lastOpened = "last_opened", openedRecords = "opened_records"
    }
}
#endif

struct LoginResponse: Codable, Sendable {
    let token: String
    let expiresAt: String
    let user: UserProfile
    let serverVersion: String

    enum CodingKeys: String, CodingKey {
        case token, user
        case expiresAt = "expires_at"
        case serverVersion = "server_version"
    }
}

struct ThoughtResponse: Codable, Sendable {
    let day: String
    let count: Int
    var id:String? = nil
    var occurredAt:String? = nil
    var receivedAt:String? = nil
    enum CodingKeys:String,CodingKey {case day,count,id;case occurredAt="occurred_at",receivedAt="received_at"}
}

struct CreatedCommandResponse: Codable, Sendable {
    let id: String
}

struct APIErrorEnvelope: Codable, Sendable {
    let error: String
    let message: String
}

struct EmptyResponse: Codable, Sendable {}

extension ISO8601DateFormatter {
    static let rjLove: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let rjLoveBasic: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

extension String {
    var rjDate: Date? {
        ISO8601DateFormatter.rjLove.date(from: self) ?? ISO8601DateFormatter.rjLoveBasic.date(from: self)
    }
}

extension Date {
    var rjISO8601: String {
        ISO8601DateFormatter.rjLove.string(from: self)
    }
}

// The deadline is authoritative even if the other phone has not synced again.
extension PresencePayload {
    var visibleStatus: String? {
        if let end=statusExpiresAt?.rjDate, end <= .now { return nil }
        return statusMessage?.isEmpty == false ? statusMessage : nil
    }
    /// Something somebody really wrote, not the greeting every new account starts with.
    var ownWords: String? { visibleStatus.flatMap { $0 == "Bin für dich da 💗" ? nil : $0 } }
    struct Rest: Equatable { let label: String?; let until: Date }
    /// A nap that still goes on.
    var napping: Nap? { nap.flatMap { $0.end > .now ? $0 : nil } }
    /// Quiet time of any kind, for showing it.
    var rest: Rest? {
        if let until = quiet?.until?.rjDate, until > .now { return Rest(label: quiet?.label, until: until) }
        return dndUntil?.rjDate.flatMap { $0 > .now ? Rest(label: nil, until: $0) : nil }
    }
    var isQuiet: Bool { (dndUntil?.rjDate ?? .distantPast) > .now }
    var radioPause: Date? { radioPauseUntil?.rjDate.flatMap { $0 > .now ? $0 : nil } }
}

struct PartnerActivity:Codable,Hashable,Sendable {
    var foregroundAt:String?
    var foregroundEndedAt:String?
    var backgroundSyncAt:String?
    var backgroundSource:String?
    /// Said by the server while the waiting request stands (13.3); then no clock has to be compared.
    var online:Bool?
    enum CodingKeys:String,CodingKey {case online,foregroundAt="foreground_at",foregroundEndedAt="foreground_ended_at",backgroundSyncAt="background_sync_at",backgroundSource="background_source"}
    func recentlyActive(at now:Date)->Bool {
        if let online {return online}
        guard let date=foregroundAt?.rjDate,now.timeIntervalSince(date)<45 else{return false}
        return (foregroundEndedAt?.rjDate ?? .distantPast)<date
    }
}

