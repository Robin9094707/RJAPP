import Foundation
import Intents

/// "Schreib …, dass ich gleich da bin" to Siri (13.7). RJ Love has exactly one person to write to, so the name is enough.
enum SiriPeople {
    struct Person: Codable, Equatable { var id: String; var name: String; var names: [String] }
    private static let key = "rjlove.siri-person"
    private static var store: UserDefaults { UserDefaults(suiteName: ChatAccess.group) ?? .standard }
    static var partner: Person? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(Person.self, from: $0) } }
    /// The name of the account and the nickname somebody gave. Both are what one says out loud.
    static func know(id: String, name: String, other: String?) {
        let fresh = Person(id: id, name: name, names: [name, other ?? ""].filter { !$0.isEmpty })
        guard fresh != partner, let data = try? JSONEncoder().encode(fresh) else { return }
        store.set(data, forKey: key)
        #if os(iOS)
        teach()
        #endif
    }
    #if os(iOS)
    /// Siri hears these names better once it knows them. Only possible after Siri was allowed.
    static func teach() {
        guard INPreferences.siriAuthorizationStatus() == .authorized, let names = partner?.names else { return }
        INVocabulary.shared().setVocabularyStrings(NSOrderedSet(array: names), of: .contactName)
    }
    #endif
    static func person(_ value: Person) -> INPerson {
        INPerson(personHandle: INPersonHandle(value: value.id, type: .unknown), nameComponents: nil, displayName: value.name, image: nil, contactIdentifier: nil, customIdentifier: value.id)
    }
    /// Tells iOS that somebody writes here. After a while Siri suggests RJ Love for this person by itself. The words stay out of it.
    static func donate() {
        guard let partner, Date.now.timeIntervalSince(store.object(forKey: "rjlove.siri-donated") as? Date ?? .distantPast) > 600 else { return }
        store.set(Date.now, forKey: "rjlove.siri-donated")
        let intent = INSendMessageIntent(recipients: [person(partner)], outgoingMessageType: .outgoingMessageText, content: nil, speakableGroupName: nil, conversationIdentifier: "rjlove-" + partner.id, serviceName: "RJ Love", sender: nil, attachments: nil)
        let interaction = INInteraction(intent: intent, response: nil); interaction.direction = .outgoing; interaction.donate(completion: nil)
    }
    static func fits(_ spoken: INPerson, _ partner: Person) -> Bool {
        if spoken.customIdentifier == partner.id || spoken.personHandle?.value == partner.id { return true }
        return fits(spoken.displayName, partner)
    }
    static func fits(_ spoken: String, _ partner: Person) -> Bool {
        let said = plain(spoken)
        guard !said.isEmpty else { return false }
        for known in partner.names {
            let name = plain(known)
            guard !name.isEmpty else { continue }
            if name == said || first(name) == said || first(said) == name { return true }
        }
        return false
    }
    private static func first(_ text: String) -> String { text.split(separator: " ").first.map(String.init) ?? text }
    private static func plain(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).trimmingCharacters(in: .whitespacesAndNewlines) }
}

final class SiriMessageHandler: NSObject, INSendMessageIntentHandling {
    /// Puts the words into the outbox of this device and says whether they left already.
    @MainActor static var post: (String) async -> Bool = { _ in false }
    private let own: (@MainActor (String) async -> Bool)?
    init(_ own: (@MainActor (String) async -> Bool)? = nil) { self.own = own; super.init() }

    func resolveRecipients(for intent: INSendMessageIntent) async -> [INSendMessageRecipientResolutionResult] {
        guard let partner = SiriPeople.partner else { return [INSendMessageRecipientResolutionResult.unsupported()] }
        let person = SiriPeople.person(partner)
        guard let said = intent.recipients, !said.isEmpty else { return [INSendMessageRecipientResolutionResult.success(with: person)] }
        // An unknown name is never simply taken for the other one: Siri asks first.
        return said.map { SiriPeople.fits($0, partner) ? .success(with: person) : .confirmationRequired(with: person) }
    }
    func resolveContent(for intent: INSendMessageIntent) async -> INStringResolutionResult {
        guard let words = intent.content?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return .needsValue() }
        return .success(with: words)
    }
    func confirm(intent: INSendMessageIntent) async -> INSendMessageIntentResponse { INSendMessageIntentResponse(code: ChatAccess.load() == nil ? .failureRequiringAppLaunch : .ready, userActivity: nil) }
    func handle(intent: INSendMessageIntent) async -> INSendMessageIntentResponse {
        guard ChatAccess.load() != nil, let words = intent.content?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return INSendMessageIntentResponse(code: .failureRequiringAppLaunch, userActivity: nil) }
        // Kept safely in the outbox either way, so a missing connection only delays it.
        let left = if let own { await own(words) } else { await Self.post(words) }
        return INSendMessageIntentResponse(code: left ? .success : .inProgress, userActivity: nil)
    }
}
