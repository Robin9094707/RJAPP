import SwiftUI

/// Everything around the messages that the one waiting request brings as soon as it changes (13.3).
/// Only parts that really changed arrive; each carries a mark that is sent along with the next request.
struct ChatLiveParts: Decodable {
    struct People: Decodable { let me: UserProfile; let partners: [PartnerSnapshot] }
    struct Activity: Decodable { let activity: [String: PartnerActivity]; let lastOpened: [String: String]; enum CodingKeys: String, CodingKey { case activity; case lastOpened = "last_opened" } }
    struct Surprises: Decodable { let mine: [ChatSurprise]; let waiting: [ChatSurprise.Waiting] }
    var people: People?
    var presence: PresencePayload?
    var mine: PresencePayload?
    var activity: Activity?
    var storage: [String: Int]?
    var plans: [ChatPlan]?
    var surprises: Surprises?
    var farts: String?
    var rest: String?
    var care: CareState?
    var duet: DuetState?
    var notice: ChatNotices?
    var effects: EffectShelf?
    var sleep: SleepState?
    var homes: HomeShareState?
    var server: ConnectionState.Server?
    enum CodingKeys: String, CodingKey { case people, presence, mine, activity, storage, plans, surprises, farts, rest, care, duet, notice, effects, sleep, homes, server }
    /// One unexpected value must never stop the messages.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        people = try? box.decodeIfPresent(People.self, forKey: .people); presence = try? box.decodeIfPresent(PresencePayload.self, forKey: .presence); mine = try? box.decodeIfPresent(PresencePayload.self, forKey: .mine)
        activity = try? box.decodeIfPresent(Activity.self, forKey: .activity); storage = try? box.decodeIfPresent([String: Int].self, forKey: .storage)
        server = try? box.decodeIfPresent(ConnectionState.Server.self, forKey: .server)
        homes = try? box.decodeIfPresent(HomeShareState.self, forKey: .homes)
        sleep = try? box.decodeIfPresent(SleepState.self, forKey: .sleep)
        plans = try? box.decodeIfPresent([ChatPlan].self, forKey: .plans); surprises = try? box.decodeIfPresent(Surprises.self, forKey: .surprises)
        farts = try? box.decodeIfPresent(String.self, forKey: .farts); rest = try? box.decodeIfPresent(String.self, forKey: .rest); care = try? box.decodeIfPresent(CareState.self, forKey: .care); duet = try? box.decodeIfPresent(DuetState.self, forKey: .duet); notice = try? box.decodeIfPresent(ChatNotices.self, forKey: .notice); effects = try? box.decodeIfPresent(EffectShelf.self, forKey: .effects)
    }
}

/// Where a recording of one's own stands. Nothing is claimed for recordings from before 13.3.
enum FartState: Equatable {
    case sent, delivered, heard(Date)
    init?(_ clip: FartClip) {
        if let heard = clip.heardAt?.rjDate { self = .heard(heard) }
        else if clip.tracked != true { return nil }
        else { self = clip.deliveredAt != nil ? .delivered : .sent }
    }
    var symbol: String { switch self { case .sent: "checkmark"; case .delivered: "checkmark.circle"; case .heard: "ear.fill" } }
    @MainActor var words: String { switch self { case .sent: "Gesendet"; case .delivered: "Zugestellt"; case .heard(let date): "Angehört " + ChatStore.when(date) } }
}
struct FartStateLine: View {
    let clip: FartClip
    let mine: Bool
    var body: some View {
        if mine, let state = FartState(clip) {
            Label(state.words, systemImage: state.symbol).font(.caption2.weight(.medium)).opacity(0.75).contentTransition(.opacity).animation(.smooth(duration: 0.3), value: state).accessibilityIdentifier("fart-state")
        }
    }
}

/// "Angehört" counts only once the recording could really be heard, and is told until the server knows it.
@MainActor enum FartEars {
    private static let key = "rjlove.farts-heard"
    static func heard(_ id: String) {
        guard let app, app.features?.fartStatusEnabled == true, let me = app.me?.id, let clip = app.farts.first(where: { $0.id == id }) ?? ChatStore.shared.clip(id), clip.ownerID != me, clip.heardAt == nil else { return }
        var list = UserDefaults.standard.stringArray(forKey: key) ?? []
        if !list.contains(id) { list.append(id); UserDefaults.standard.set(list, forKey: key) }
        tell()
    }
    static weak var app: AppState?
    private static var telling = false
    static func tell() {
        guard !telling, let app, app.features?.fartStatusEnabled == true, let list = UserDefaults.standard.stringArray(forKey: key), !list.isEmpty else { return }
        telling = true
        Task {
            defer { telling = false }
            for id in list {
                do { let _: FartClip = try await app.api.execute(try app.api.request(path: "/v1/farts/\(id)/heard", method: "POST", body: Data("{}".utf8)), as: FartClip.self) }
                catch APIClientError.server(let status, _) where [400, 403, 404].contains(status) {}
                catch { return }
                UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: key) ?? []).filter { $0 != id }, forKey: key)
            }
        }
    }
}
