import Foundation
import Observation

struct ProfileRefreshAnswer: Decodable { let asked: Bool; let cursor: String?; let reachable: Bool }
extension APIClient {
    func refreshPartnerProfile(_ part: DataPart? = nil) async throws -> ProfileRefreshAnswer {
        let body = try JSONSerialization.data(withJSONObject: part.map { ["parts": [$0.rawValue]] } ?? [:])
        return try await execute(try request(path: "/v1/presence/refresh", method: "POST", body: body), as: ProfileRefreshAnswer.self)
    }
}

/// "Live aktualisieren": asks the other iPhone for everything at once and shows it as it comes in.
@MainActor @Observable final class ProfileRefresh {
    enum State: Equatable { case idle, asking, fresh(Date), silent }
    private(set) var state = State.idle
    private var task: Task<Void, Never>?

    func start(app: AppState) {
        guard state != .asking else { return }
        state = .asking; task?.cancel()
        task = Task {
            let asked = Date.now
            do {
                let answer = try await app.api.refreshPartnerProfile()
                _ = try? await app.api.liveLocation(true, once: true)
                var cursor = answer.cursor
                while Date.now.timeIntervalSince(asked) < 25, !Task.isCancelled {
                    let next = try await app.api.partnerPresence(after: cursor, wait: 8)
                    if let presence = next.presence {
                        app.receivePartnerPresence(presence)
                        if let date = presence.updatedAt?.rjDate, date > asked.addingTimeInterval(-3) {
                            _ = await app.syncNow(showErrors: false)
                            state = .fresh(.now); Haptics.success(); return
                        }
                    }
                    cursor = next.cursor ?? cursor
                    if next.presence == nil { try await Task.sleep(for: .milliseconds(400)) }
                }
                if !Task.isCancelled { state = .silent }
            } catch { if !Task.isCancelled { state = .silent } }
        }
    }
    func stop() { task?.cancel(); task = nil; if state == .asking { state = .idle } }

    /// The other side of it: this iPhone was asked. Health, position, battery and permissions go out together.
    static func answer(_ parts: Set<String> = ["all"]) async {
        PhoneReport.notePush()
        let all = parts.isEmpty || parts.contains("all")
        DeviceStatusService.shared.start()
        if !all, parts == ["battery"] { await PresenceReporter.send(); return }
        if all || parts.contains("location") { LocationService.shared.answerRequest(until: nil) }
        await NotificationCoordinator.shared.refreshStatus()
        if all || parts.contains("health"), HealthService.shared.sharingEnabled {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await HealthService.shared.refresh(force: true) }
                group.addTask { try? await Task.sleep(for: .seconds(6)) }
                await group.next(); group.cancelAll()
            }
        }
        await PresenceReporter.send()
        guard all || parts.contains("location") else { return }
        // Stay awake until a precise position had its chance.
        try? await Task.sleep(for: .seconds(8))
    }
}
