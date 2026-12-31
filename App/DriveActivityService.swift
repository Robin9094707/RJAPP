import ActivityKit
import Foundation
import UIKit

/// Exactly one Live Activity for the own ride. iOS lets an app begin one only while it is open, so in the pocket the server asks Apple to.
@MainActor final class DriveActivityService {
    static let shared = DriveActivityService()
    typealias Ride = Activity<DriveActivityAttributes>
    private var watched: [String: [Task<Void, Never>]] = [:], started = false, ending: Set<String> = []
    private var startToken: String?
    private let defaults = UserDefaults.standard
    /// Whoever swipes it away does not want it back for this ride.
    private var refused: String? { get { defaults.string(forKey: "rjlove.drive-refused") } set { defaults.set(newValue, forKey: "rjlove.drive-refused") } }
    private var told: String? { get { defaults.string(forKey: "rjlove.drive-token") } set { defaults.set(newValue, forKey: "rjlove.drive-token") } }

    /// At every start, also when iOS only woke the app: that is how the address for the next start arrives.
    func start() {
        guard !started, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        started = true
        Task { for await token in Ride.pushToStartTokenUpdates { startToken = token.map { String(format: "%02x", $0) }.joined(); await tellStart() } }
        Task { for await activity in Ride.activityUpdates { follow(activity) } }
        for activity in Ride.activities { follow(activity) }
    }
    /// The server forgets the address when somebody signs out, so it is told again now and then.
    func tellStart(force: Bool = false) async {
        guard let startToken, let api = APIClient.saved(), force || told != startToken + api.mark else { return }
        if await send(api, ["kind": "start", "token": startToken]) { told = startToken + api.mark }
    }
    private func send(_ api: APIClient, _ values: [String: Any]) async -> Bool {
        let body = values.merging(["environment": SigningProfile.current.pushEnvironment]) { a, _ in a }
        // Servers before 13.6 do not know this address. Then only the start inside the open app works.
        guard let data = try? JSONSerialization.data(withJSONObject: body), let call = try? api.request(path: "/v1/drive-activity", method: "POST", body: data) else { return false }
        return (try? await api.execute(call, as: EmptyResponse.self)) != nil
    }
    private func follow(_ activity: Ride) {
        guard watched[activity.id] == nil else { return }
        // Two of them can only happen when the app and the server began at the same moment: the newer one stays.
        for old in Ride.activities where old.id != activity.id && old.activityState == .active { ending.insert(old.id); Task { await old.end(nil, dismissalPolicy: .immediate) } }
        let id = activity.id, trip = activity.attributes.tripID
        watched[id] = [Task { for await token in activity.pushTokenUpdates { if let api = APIClient.saved() { _ = await send(api, ["kind": "update", "token": token.map { String(format: "%02x", $0) }.joined(), "activity_id": id, "trip_id": trip]) } } },
                       Task { for await state in activity.activityStateUpdates where state == .dismissed || state == .ended {
                           if state == .dismissed, !ending.contains(id), activity.content.state.arrived == nil { refused = trip }
                           watched[id]?.first?.cancel(); watched[id] = nil; return
                       } }]
    }

    /// What the server answered to the last position. nil: no ride at all.
    func update(_ ride: PresencePayload.Ride?) async {
        await tellStart()   // also after a server that did not know this yet
        let running = Ride.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        guard let ride, ride.activity != false, let trip = ride.tripID else { for old in running { ending.insert(old.id); await old.end(nil, dismissalPolicy: .immediate) }; return }
        let state = DriveActivityAttributes.ContentState(ride), content = ActivityContent(state: state, staleDate: .now.addingTimeInterval(900), relevanceScore: 90)
        if ride.arrived != nil {
            for old in running { ending.insert(old.id); await old.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(600))) }
            return
        }
        if let current = running.last { if current.content.state != state { await current.update(content) }; return }
        guard refused != trip, UIApplication.shared.applicationState == .active, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = DriveActivityAttributes(tripID: trip, since: ride.since?.rjDate ?? .now)
        // Without a push address the ride would still be shown, only its end could come late.
        if let new = (try? Ride.request(attributes: attributes, content: content, pushType: .token)) ?? (try? Ride.request(attributes: attributes, content: content)) { follow(new) }
    }
    func stop() async { for old in Ride.activities { ending.insert(old.id); await old.end(nil, dismissalPolicy: .immediate) }; told = nil }
}
