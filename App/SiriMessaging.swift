// The way Siri finds chat apps from iOS 27 on. Older tools do not know these parts, so they skip the file.
#if compiler(>=6.4)
import AppIntents
import CoreSpotlight
import GeoToolbox
import LinkPresentation
import UniformTypeIdentifiers

@available(iOS 27.0, *) @AppEnum(schema: .messages.messageType)
enum ChatMessageType: String {
    case unspecified
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.unspecified: "Nachricht"]
}
@available(iOS 27.0, *) @AppEnum(schema: .messages.messageAttribute)
enum ChatMessageAttribute: String {
    case flagged
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.flagged: "Angeheftet"]
}
@available(iOS 27.0, *) @AppEnum(schema: .messages.conversationAttribute)
enum ChatConversationAttribute: String {
    case pinned
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.pinned: "Angeheftet"]
}
@available(iOS 27.0, *) @AppEnum(schema: .messages.messageEffect)
enum ChatMessageEffect: String {
    case hearts
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.hearts: "Herzen"]
}

/// The one person RJ Love writes to.
@available(iOS 27.0, *) @AppEntity(schema: .messages.messagePerson)
struct ChatPersonEntity: IndexedEntity {
    static let defaultQuery = PersonFinder()
    let id: String
    var person: IntentPerson
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", image: .init(systemName: "heart.fill")) }
    private var name: String { if case .displayName(let words) = person.name { words } else { "Schatzi" } }

    init(_ value: SiriPeople.Person) {
        id = value.id
        person = IntentPerson(identifier: .applicationDefined(value.id), name: .displayName(value.name), handle: .init(applicationDefined: value.id), aliases: value.names.map { .init(applicationDefined: $0) }, image: nil)
    }
    static var partner: Self? { SiriPeople.partner.map(Self.init) }

    struct PersonFinder: EntityStringQuery {
        func entities(for identifiers: [String]) async throws -> [ChatPersonEntity] { [ChatPersonEntity.partner].compactMap { $0 }.filter { identifiers.contains($0.id) } }
        func suggestedEntities() async throws -> [ChatPersonEntity] { [ChatPersonEntity.partner].compactMap { $0 } }
        /// Only the known names. A stranger's name must never end up in this chat.
        func entities(matching string: String) async throws -> [ChatPersonEntity] {
            guard let partner = SiriPeople.partner, SiriPeople.fits(string, partner) else { return [] }
            return [ChatPersonEntity(partner)]
        }
    }
}
@available(iOS 27.0, *) @AppEntity(schema: .messages.conversation)
struct ChatConversationEntity: IndexedEntity {
    static let defaultQuery = ConversationFinder()
    let id: String
    var recipients: [ChatPersonEntity]
    var displayName: String
    var previewText: AttributedString
    var conversationName: String?
    var isRead: Bool
    var attributes: Set<ChatConversationAttribute>
    var dateLastActive: Date?
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(displayName)", image: .init(systemName: "message.fill")) }

    init(_ value: SiriPeople.Person) {
        id = "rjlove-" + value.id; recipients = [ChatPersonEntity(value)]; displayName = value.name; previewText = ""; conversationName = nil; isRead = true; attributes = []; dateLastActive = nil
    }
    static var ours: Self? { SiriPeople.partner.map(Self.init) }

    struct ConversationFinder: EntityStringQuery {
        func entities(for identifiers: [String]) async throws -> [ChatConversationEntity] { [ChatConversationEntity.ours].compactMap { $0 }.filter { identifiers.contains($0.id) } }
        func suggestedEntities() async throws -> [ChatConversationEntity] { [ChatConversationEntity.ours].compactMap { $0 } }
        func entities(matching string: String) async throws -> [ChatConversationEntity] {
            guard let partner = SiriPeople.partner, SiriPeople.fits(string, partner) else { return [] }
            return [ChatConversationEntity(partner)]
        }
    }
}
@available(iOS 27.0, *) @AppEntity(schema: .messages.customAttachment)
struct ChatOtherAttachment {
    static let defaultQuery = OtherFinder()
    let id: String
    var sourceName: AttributedString?
    var description: AttributedString?
    var displayRepresentation: DisplayRepresentation { "Anhang" }
    struct OtherFinder: EntityQuery { func entities(for identifiers: [String]) async throws -> [ChatOtherAttachment] { [] } }
}
@available(iOS 27.0, *) @UnionValue enum ChatReadReaction { case attributedString(AttributedString) }

/// A message somebody just sent by voice. Older words stay in the app and are not handed over.
@available(iOS 27.0, *) @AppEntity(schema: .messages.message)
struct ChatMessageEntity {
    static let defaultQuery = MessageFinder()
    let id: String
    var messageType: ChatMessageType
    var author: ChatPersonEntity
    var isRead: Bool
    var attributes: Set<ChatMessageAttribute>
    var conversation: ChatConversationEntity
    var date: Date
    var subject: AttributedString?
    var body: AttributedString?
    var attachments: [IntentFile]
    var audioMessage: IntentFile?
    var customAttachments: [ChatOtherAttachment]
    var locations: [PlaceDescriptor]
    var links: [LinkMetadata]
    var messageEffect: ChatMessageEffect?
    var reaction: ChatReadReaction?
    var referencedMessage: ChatMessageEntity?
    var notificationIdentifier: String?
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(String((body ?? "").characters))") }

    init(id: String, words: String, to partner: SiriPeople.Person) {
        self.id = id; messageType = .unspecified; isRead = false; attributes = []; conversation = ChatConversationEntity(partner); date = .now; subject = nil; body = AttributedString(words)
        attachments = []; audioMessage = nil; customAttachments = []; locations = []; links = []; messageEffect = nil; reaction = nil; referencedMessage = nil; notificationIdentifier = nil
        var me = ChatPersonEntity(.init(id: "me", name: "Ich", names: [])); me.person.isMe = true; author = me
    }
    struct MessageFinder: EntityQuery { func entities(for identifiers: [String]) async throws -> [ChatMessageEntity] { [] } }
}

@available(iOS 27.0, *) @UnionValue enum ChatDestination {
    case messagePerson(ChatPersonEntity)
    case messagePeople([ChatPersonEntity])
}

@available(iOS 27.0, *) enum ChatIntentError: Error, CustomLocalizedStringResourceConvertible {
    case closed, empty, later
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .closed: "Bitte RJ Love einmal öffnen, dann klappt es."
        case .empty: "Es fehlt noch, was du schreiben möchtest."
        case .later: "Eine Nachricht für später planst du am besten in RJ Love."
        }
    }
}
@available(iOS 27.0, *) enum ChatIntentWords {
    static func joined(_ subject: AttributedString?, _ content: AttributedString?, _ links: [URL], _ locations: [PlaceDescriptor]) -> String {
        var parts: [String] = [subject, content].compactMap { $0.map { String($0.characters) } }
        parts += links.map(\.absoluteString)
        for place in locations { if let spot = place.coordinate { parts.append("https://maps.apple.com/?ll=\(spot.latitude),\(spot.longitude)") } }
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

@available(iOS 27.0, *) @AppIntent(schema: .messages.sendMessage)
struct SendChatMessageIntent {
    var destination: ChatDestination
    var subject: AttributedString?
    var content: AttributedString?
    @Parameter(supportedContentTypes: [.image, .movie, .pdf]) var attachments: [IntentFile]
    @Parameter(supportedContentTypes: [.audio]) var audioMessage: IntentFile?
    var locations: [PlaceDescriptor]
    var links: [URL]
    var scheduledDate: Date?

    @MainActor func perform() async throws -> some ReturnsValue<[ChatMessageEntity]> {
        guard let partner = SiriPeople.partner, ChatAccess.load() != nil else { throw ChatIntentError.closed }
        // Never at once what somebody wanted to send later.
        if let scheduledDate, scheduledDate > .now.addingTimeInterval(30) { throw ChatIntentError.later }
        let words = ChatIntentWords.joined(subject, content, links, locations), files = attachments + [audioMessage].compactMap { $0 }
        guard !words.isEmpty || !files.isEmpty else { throw ChatIntentError.empty }
        let id = try await ChatReplies.siri(words, files: files)
        return .result(value: [ChatMessageEntity(id: id, words: words, to: partner)])
    }
}
@available(iOS 27.0, *) @AppIntent(schema: .messages.draftMessage)
struct DraftChatMessageIntent {
    static var openAppWhenRun: Bool { true }
    var destination: ChatDestination?
    var subject: AttributedString?
    var content: AttributedString?
    @Parameter(supportedContentTypes: [.image, .movie, .pdf]) var attachments: [IntentFile]
    @Parameter(supportedContentTypes: [.audio]) var audioMessage: IntentFile?
    var locations: [PlaceDescriptor]
    var links: [URL]
    var scheduledDate: Date?

    @MainActor func perform() async throws -> some IntentResult {
        ChatReplies.draft(ChatIntentWords.joined(subject, content, links, locations))
        return .result()
    }
}

/// Lets the system know the one name and the one chat. No message ever goes into the search index this way.
@available(iOS 27.0, *) enum ChatIndex {
    static func teach() async {
        guard let person = ChatPersonEntity.partner, let chat = ChatConversationEntity.ours else { return }
        try? await CSSearchableIndex.default().indexAppEntities([person]); try? await CSSearchableIndex.default().indexAppEntities([chat])
    }
}
#endif
