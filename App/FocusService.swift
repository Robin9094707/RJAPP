import Intents
import UIKit

/// Whether an iOS Focus is on. iOS only answers after the person allowed it, and never says which Focus it is.
@MainActor final class FocusService: ObservableObject {
    static let shared = FocusService()
    @Published private(set) var status = INFocusStatusCenter.default.authorizationStatus
    @Published private(set) var focused: Bool?
    /// Each person decides whether the other sees it.
    @Published var sharing = UserDefaults.standard.object(forKey: "rjlove.focus-sharing") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sharing, forKey: "rjlove.focus-sharing"); refresh() }
    }
    /// The question of iOS is about to appear or already on screen. It does not make the app inactive.
    private(set) var asking = false
    private init() { refresh() }
    var allowed: Bool { status == .authorized }

    @discardableResult func refresh() -> Bool? {
        status = INFocusStatusCenter.default.authorizationStatus
        let value = sharing && status == .authorized ? INFocusStatusCenter.default.focusStatus.isFocused : nil
        if value != focused { focused = value }
        return value
    }
    func request(after pause: Double = 0) async {
        // iOS answers on a private queue; ask only while the app is on screen.
        guard status == .notDetermined, !asking else { return }
        asking = true; defer { asking = false }
        if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
        _ = await withCheckedContinuation { (done: CheckedContinuation<INFocusStatusAuthorizationStatus, Never>) in
            INFocusStatusCenter.default.requestAuthorization { done.resume(returning: $0) }
        }
        refresh()
    }
    /// iOS reports a change by itself while RJ Love is allowed to share the Focus.
    func changed(_ value: Bool?) { if sharing, value != focused { focused = value } }
}

/// iOS hands a changed Focus to this handler, also while the app is in the background.
final class FocusStatusHandler: NSObject, INShareFocusStatusIntentHandling {
    func handle(intent: INShareFocusStatusIntent, completion: @escaping (INShareFocusStatusIntentResponse) -> Void) {
        let value = intent.focusStatus?.isFocused
        Task { @MainActor in
            FocusService.shared.changed(value)
            await PresenceReporter.send()
            completion(INShareFocusStatusIntentResponse(code: .success, userActivity: nil))
        }
    }
}
