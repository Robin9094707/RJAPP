import SwiftUI
import WatchConnectivity

/// The way to the watch. The sign-in is only given to RJ Love on the own paired watch, and only when it asks for it.
@MainActor @Observable final class PhoneWatchLink {
    static let shared = PhoneWatchLink()
    enum Stage { case none, paired, installed }
    fileprivate(set) var stage = Stage.none
    fileprivate(set) var reachable = false
    @ObservationIgnored private let line = PhoneWatchLine()
    @ObservationIgnored private var told: (stamp: String?, battery: Int?, thoughts: Int)?

    func start() {
        #if DEBUG
        // The simulator cannot connect the two. For a check on this Mac the answer goes into a file, as a property list like on the way to the watch.
        if let path = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--lab-wire=") })?.dropFirst(11) {
            Task { try? await Task.sleep(for: .seconds(4)); try? PropertyListSerialization.data(fromPropertyList: Self.answer([WatchWire.ask: WatchWire.account]), format: .binary, options: 0).write(to: URL(fileURLWithPath: String(path))) }
        }
        #endif
        guard WCSession.isSupported() else { return }; WCSession.default.delegate = line; WCSession.default.activate()
    }

    /// After signing in or out and whenever the widgets get something new.
    func tell(urgent: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let news = Self.news(), snapshot = WidgetSharedStore.loadSnapshot(), stamp = news[WatchWire.stamp] as? String
        try? session.updateApplicationContext(news)
        // Apple allows some fifty of these a day; they refresh the watch face at once.
        let old = told; told = (stamp, snapshot.partnerBattery, snapshot.partnerThoughts)
        let jump = old.map { abs(($0.battery ?? 0) - (snapshot.partnerBattery ?? 0)) >= 10 || $0.stamp != stamp || $0.thoughts != snapshot.partnerThoughts } ?? true
        if urgent || jump, session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 5 { session.transferCurrentComplicationUserInfo(news) }
    }
    nonisolated static func answer(_ message: [String: Any]) -> [String: Any] {
        guard message[WatchWire.ask] as? String == WatchWire.account else { return [:] }
        var answer = news()
        if let account = ChatAccess.load(), let data = try? JSONEncoder().encode(account) { answer[WatchWire.account] = data }
        // One answer may be 64 KB at most, so a large picture is left out: the watch loads it from the server.
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: ChatAccess.group), let face = try? Data(contentsOf: folder.appendingPathComponent("avatar-partner.jpg")), face.count < 40_000 { answer[WatchWire.face] = face }
        return answer
    }
    nonisolated static func news() -> [String: Any] {
        var value: [String: Any] = [WatchWire.stamp: ChatAccess.load().map(WatchWire.stamp) ?? ""]
        if let data = try? JSONEncoder().encode(WidgetSharedStore.loadSnapshot()) { value[WatchWire.snapshot] = data }
        return value
    }
}

private final class PhoneWatchLine: NSObject, WCSessionDelegate, @unchecked Sendable {
    private func look(_ session: WCSession) {
        let stage: PhoneWatchLink.Stage = !session.isPaired ? .none : session.isWatchAppInstalled ? .installed : .paired, reachable = session.isReachable
        Task { @MainActor in PhoneWatchLink.shared.stage = stage; PhoneWatchLink.shared.reachable = reachable; if stage == .installed { PhoneWatchLink.shared.tell() } }
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { if state == .activated { look(session) } }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Another watch is worn now.
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func sessionWatchStateDidChange(_ session: WCSession) { look(session) }
    func sessionReachabilityDidChange(_ session: WCSession) { let now = session.isReachable; Task { @MainActor in PhoneWatchLink.shared.reachable = now } }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) { replyHandler(PhoneWatchLink.answer(message)) }
    /// The watch asked while this iPhone was out of reach. The answer waits the same way until the watch is there.
    func session(_ session: WCSession, didReceiveUserInfo info: [String: Any]) {
        let answer = PhoneWatchLink.answer(info)
        if answer[WatchWire.account] != nil, session.outstandingUserInfoTransfers.isEmpty { session.transferUserInfo(answer) }
    }

}

/// "Apple Watch" in the settings.
struct WatchSettingsView: View {
    @Environment(AppState.self) private var app
    private var link: PhoneWatchLink { .shared }
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: link.stage == .none ? "applewatch.slash" : "applewatch").font(.system(size: 34)).foregroundStyle(LovePalette.pink).frame(width: 50)
                    VStack(alignment: .leading, spacing: 3) { Text(title).font(.headline); Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }.padding(.vertical, 6).accessibilityElement(children: .combine).accessibilityIdentifier("watch-state")
            }
            if app.features?.watchEnabled == true {
                if link.stage != .none || app.myStatus?.watch != nil { Section("Deine Uhr") { WatchCheckRows(watch: app.myStatus?.watch, mine: true) } }
                Section(app.partner?.displayName ?? "Schatzi") { WatchCheckRows(watch: app.partner?.presence?.watch, mine: false) }
            }
            Section("Auf der Uhr") {
                row("message.fill", "Chat", "Lesen, sprechen, schreiben, reagieren und Bilder ansehen")
                row("mic.fill", "Sprachnachrichten", "Aufnehmen und anhören, auch über den Lautsprecher der Uhr")
                row("wind", "Notfallfurz", "Vom Zifferblatt aus sofort aufnehmen")
                row("heart.fill", "Herz und Überraschungen", "Mit einem Tipp senden oder ansehen")
                row("location.fill", "Lieblingsmensch", "Akku, Ort, Status und Bewegung")
                row("antenna.radiowaves.left.and.right", "Ohne iPhone", "Mit WLAN oder Mobilfunk der Uhr läuft RJ Love allein weiter, auch die Mitteilungen")
                row("applewatch.radiowaves.left.and.right", "Getrennt unterwegs", "Ein kleines Symbol zeigt es euch beiden. Teilst du deinen Standort, kommt er dann von der Uhr")
            }
            Section { Text("Die Uhr-App ist freiwillig. Sie nutzt die Anmeldung dieses iPhones; meldest du dich hier ab, ist auch die Uhr abgemeldet. Live-Funk, Kino und Videos bleiben auf dem iPhone.").font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Apple Watch").navigationBarTitleDisplayMode(.inline)
    }
    private var title: String { switch link.stage { case .none: "Keine Apple Watch gekoppelt"; case .paired: "Noch nicht auf der Uhr"; case .installed: "RJ Love ist auf deiner Uhr" } }
    private var detail: String { switch link.stage { case .none: "Mit einer Uhr ab watchOS 26 erscheint RJ Love auch am Handgelenk."; case .paired: "Öffne die Watch-App auf dem iPhone, suche unten RJ Love und tippe auf Installieren."; case .installed: link.reachable ? "Gerade verbunden" : "Verbindet sich, sobald du sie dort öffnest" } }
    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View { HStack(spacing: 13) { Image(systemName: symbol).foregroundStyle(LovePalette.pink).frame(width: 26); VStack(alignment: .leading, spacing: 1) { Text(title); Text(detail).font(.caption).foregroundStyle(.secondary) } }.accessibilityElement(children: .combine) }
}
