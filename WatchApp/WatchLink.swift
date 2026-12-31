import Foundation
import WatchConnectivity
import WatchKit
import WidgetKit

/// Gets the sign-in, the picture and what only the iPhone knows (distance, special days).
final class WatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = WatchLink()
    private var tasks: [WKWatchConnectivityRefreshBackgroundTask] = []

    func start() {
        #if DEBUG
        if let path = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-wire=") })?.dropFirst(11), let data = try? Data(contentsOf: URL(fileURLWithPath: String(path))), let answer = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] { receive(answer) }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        if WCSession.default.activationState != .activated { WCSession.default.activate() }
    }
    func hold(_ task: WKWatchConnectivityRefreshBackgroundTask) { start(); DispatchQueue.main.async { self.tasks.append(task); self.finish() } }
    private func finish() { if !WCSession.default.hasContentPending { tasks.forEach { $0.setTaskCompletedWithSnapshot(true) }; tasks = [] } }

    /// Asks the iPhone for the sign-in. iOS starts RJ Love there for it when needed.
    func ask() {
        let session = WCSession.default
        guard session.activationState == .activated else { start(); return }
        guard session.isReachable else { later(); return }
        session.sendMessage([WatchWire.ask: WatchWire.account], replyHandler: { self.receive($0) }, errorHandler: { _ in self.later() })
    }
    /// Without a direct way the question waits; the iPhone answers as soon as it can.
    private func later() {
        let session = WCSession.default
        if session.outstandingUserInfoTransfers.isEmpty { session.transferUserInfo([WatchWire.ask: WatchWire.account]) }
        Task { @MainActor in WatchModel.shared.phoneAway() }
    }
    func receive(_ answer: [String: Any]) {
        let account = (answer[WatchWire.account] as? Data).flatMap { try? JSONDecoder().decode(ChatAccess.Account.self, from: $0) }
        let face = answer[WatchWire.face] as? Data, news = answer[WatchWire.snapshot] as? Data
        Task { @MainActor in
            WatchModel.shared.signIn(account)
            if account != nil, let face { try? face.write(to: WatchGlance.face, options: .atomic); AvatarStore.shared.load() }
            WatchModel.shared.adopt(news)
        }
    }
    private func take(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        let stamp = context[WatchWire.stamp] as? String, news = context[WatchWire.snapshot] as? Data
        Task { @MainActor in
            WatchModel.shared.adopt(news)
            // An empty fingerprint means: signed out on the iPhone. Another one: the sign-in changed.
            if stamp?.isEmpty == true { WatchModel.shared.signOut() }
            else if let stamp, WatchModel.shared.account.map(WatchWire.stamp) != stamp { self.ask() }
            self.finish()
        }
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        take(session.receivedApplicationContext)
        Task { @MainActor in if WatchModel.shared.account == nil { self.ask() }; if WKApplication.shared().applicationState == .active { WatchReach.shared.look() } }
    }
    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { take(context) }
    func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) { if info[WatchWire.account] != nil { receive(info); DispatchQueue.main.async { self.finish() } } else { take(info) } }
    func session(_ session: WCSession, didFinish transfer: WCSessionUserInfoTransfer, error: Error?) {
        let test = transfer.userInfo[WatchWire.ping] != nil, arrived = error == nil
        Task { @MainActor in if arrived { WatchReach.shared.met() } else if test { WatchReach.shared.missed() } }
    }
    func sessionReachabilityDidChange(_ session: WCSession) { Task { @MainActor in WatchReach.shared.look() }; if session.isReachable { Task { @MainActor in if WatchModel.shared.account == nil { self.ask() } } } }
    func sessionCompanionAppInstalledDidChange(_ session: WCSession) {}
}
