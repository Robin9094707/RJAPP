import AVFoundation
import CoreBluetooth
import DeviceActivity
import FamilyControls
import Foundation
import Network
import NetworkExtension
import SwiftUI

// MARK: What is shared

struct NearbyThing: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var kind: String
    var strength: Int?
    var connected: Bool?
    var detail: String?
    var id: String { name + kind }
}
struct SurroundingsReport: Codable, Equatable, Sendable {
    struct Bluetooth: Codable, Equatable, Sendable { var devices: [NearbyThing]; var unnamed: Int?; var updatedAt: String? = nil; enum CodingKeys: String, CodingKey { case devices, unnamed; case updatedAt = "updated_at" } }
    struct Network: Codable, Equatable, Sendable { var wifi: String?; var type: String?; var devices: [NearbyThing]; var updatedAt: String? = nil; enum CodingKeys: String, CodingKey { case wifi, type, devices; case updatedAt = "updated_at" } }
    struct Day: Codable, Equatable, Sendable { var day: String; var seconds: Int }
    struct Screen: Codable, Equatable, Sendable {
        var days: [Day]; var updatedAt: String? = nil
        enum CodingKeys: String, CodingKey { case days; case updatedAt = "updated_at" }
    }
    var bluetooth: Bluetooth?
    var network: Network?
    var screen: Screen?
    var newest: Date? { [bluetooth?.updatedAt, network?.updatedAt, screen?.updatedAt].compactMap { $0?.rjDate }.max() }
}
struct SurroundingsPair: Codable, Equatable, Sendable { var mine = SurroundingsReport(); var partner = SurroundingsReport() }
private struct SurroundingsQuestion: Decodable { let asked: Bool }

extension APIClient {
    func surroundings() async throws -> SurroundingsPair { try await execute(try request(path: "/v1/surroundings", method: "GET"), as: SurroundingsPair.self) }
    func send(surroundings body: Data) async throws -> SurroundingsPair { try await execute(try request(path: "/v1/surroundings", method: "POST", body: body), as: SurroundingsPair.self) }
    fileprivate func askSurroundings() async throws -> SurroundingsQuestion { try await execute(try request(path: "/v1/surroundings/refresh", method: "POST", body: Data("{}".utf8)), as: SurroundingsQuestion.self) }
}

enum SurroundingsPart: String, CaseIterable, Identifiable {
    case screen, bluetooth, network
    var id: String { rawValue }
    var title: String { switch self { case .screen: "Bildschirmzeit"; case .bluetooth: "Bluetooth in der Nähe"; case .network: "WLAN & Netzwerk" } }
    var detail: String {
        switch self {
        case .screen: "Nur die Summe pro Tag und Woche. Nie, welche Apps du benutzt."
        case .bluetooth: "Welche Geräte um dich herum sind, mit Namen und Entfernung."
        case .network: "Name deines WLANs und welche Geräte darin zu finden sind."
        }
    }
    var symbol: String { switch self { case .screen: "hourglass"; case .bluetooth: "dot.radiowaves.left.and.right"; case .network: "wifi" } }
    var tint: Color { switch self { case .screen: LovePalette.violet; case .bluetooth: LovePalette.blue; case .network: LovePalette.cyan } }
    var key: String { "rjlove.surroundings." + rawValue }
}

// MARK: Collecting and sharing

/// The small nerd corner. Everything is off until somebody chooses it in the app; only then iOS asks for its permission.
@MainActor @Observable final class SurroundingsService {
    static let shared = SurroundingsService()
    enum State: Equatable { case idle, working, fresh, silent }
    private(set) var pair = SurroundingsPair()
    private(set) var sharing = Set<SurroundingsPart>()
    private(set) var state = State.idle
    private(set) var starting: SurroundingsPart?
    /// Why a part stays empty, in plain words.
    private(set) var trouble: [SurroundingsPart: String] = [:]
    @ObservationIgnored private var collecting: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var sentAt: Date?
    /// Once Apple lets RJ Love read the screen time, everybody is asked again, also those who tried before.
    static let askedKey = ScreenTimeReader.unlocked ? "rjlove.surroundings.asked-screen" : "rjlove.surroundings.asked"
    /// Somebody wanted to share the screen time while iOS still blocked it.
    static let wishKey = "rjlove.surroundings.wish-screen"
    static var wished: Bool { UserDefaults.standard.bool(forKey: wishKey) }
    private static let cacheKey = "rjlove.surroundings.last"

    private init() {
        let store = UserDefaults.standard
        sharing = Set(SurroundingsPart.allCases.filter { store.bool(forKey: $0.key) })
        if let data = store.data(forKey: Self.cacheKey), let known = try? JSONDecoder().decode(SurroundingsPair.self, from: data) { pair = known }
    }
    static var asked: Bool { get { UserDefaults.standard.bool(forKey: askedKey) } set { UserDefaults.standard.set(newValue, forKey: askedKey) } }
    static var preview: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--preview")
        #else
        false
        #endif
    }
    private func keep(_ value: SurroundingsPair) {
        if value != pair { withAnimation(.smooth(duration: 0.35)) { pair = value } }
        if !Self.preview, let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
    }
    func signOut() {
        collecting?.cancel(); asking?.cancel(); pair = SurroundingsPair(); sharing = []; trouble = [:]; sentAt = nil; state = .idle
        for key in SurroundingsPart.allCases.map(\.key) + ["rjlove.surroundings.asked", Self.askedKey, Self.wishKey, Self.cacheKey] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Switching on asks iOS and reports at once. Switching off removes everything from the server at once.
    func set(_ part: SurroundingsPart, _ on: Bool, app: AppState) async {
        let was = sharing.contains(part)
        if on { sharing.insert(part) } else { sharing.remove(part) }
        trouble[part] = nil
        if Self.preview { return }
        UserDefaults.standard.set(on, forKey: part.key)
        if part == .screen { UserDefaults.standard.set(on, forKey: Self.wishKey) }
        if on {
            starting = part; defer { starting = nil }
            if part == .screen, let problem = await ScreenTimeReader.ask() {
                // Refused: then the switch goes back, nothing pretends to be shared.
                trouble[part] = problem; sharing.remove(part); UserDefaults.standard.set(false, forKey: part.key); return
            }
            await collect(app: app, only: [part], first: true)
        } else {
            do { keep(try await app.api.send(surroundings: Data("{\"\(part.rawValue)\":null}".utf8))) }
            catch {
                // Nobody may believe it is off while the other one still sees it.
                if was { sharing.insert(part); UserDefaults.standard.set(true, forKey: part.key) }
                app.alert = AppAlert(title: "Noch nicht ausgeschaltet", message: "Ohne Verbindung bleibt dein letzter Stand sichtbar. Versuch es gleich noch einmal.")
            }
        }
    }
    func load(app: AppState) async {
        guard !Self.preview, app.features?.surroundingsEnabled == true else { return }
        if let value = try? await app.api.surroundings() { keep(value) }
    }
    /// Now and then while the app is open, so there is a recent state to look at.
    func whenActive(app: AppState) {
        guard !Self.preview, app.features?.surroundingsEnabled == true, !sharing.isEmpty, collecting == nil, sentAt.map({ Date.now.timeIntervalSince($0) > 900 }) ?? true else { return }
        collecting = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await collect(app: app) }; collecting = nil }
    }

    private func collect(app: AppState, only: Set<SurroundingsPart>? = nil, first: Bool = false) async {
        guard let body = await gather((only ?? Set(SurroundingsPart.allCases)).intersection(sharing), first: first) else { return }
        do { keep(try await app.api.send(surroundings: body)); if only == nil { sentAt = .now } } catch {}
    }
    /// The other one wants to see the latest. In the background iOS allows no free Bluetooth search, so that part keeps its last state.
    func answer() async {
        // iOS may have started the app just for this question; then nobody has signed in yet.
        guard !sharing.isEmpty, let bytes = UserDefaults.standard.data(forKey: AppState.profileKey), let profile = try? JSONDecoder().decode(ServerProfile.self, from: bytes),
              let url = AppState.normalizedServerURL(profile.baseURL), let token = KeychainStore.get(AppState.tokenKey) else { return }
        let api = APIClient(background: true); api.configure(baseURL: url, token: token)
        guard let body = await gather(sharing, first: false) else { return }
        _ = try? await api.send(surroundings: body)
    }
    private struct Body: Encodable { var bluetooth: SurroundingsReport.Bluetooth?; var network: SurroundingsReport.Network?; var screen: SurroundingsReport.Screen? }
    private func gather(_ parts: Set<SurroundingsPart>, first: Bool) async -> Data? {
        let open = UIApplication.shared.applicationState != .background
        async let air = parts.contains(.bluetooth) && open ? BluetoothScan().run(first: first) : nil
        async let net = parts.contains(.network) ? NetworkScan().run(first: first) : nil
        async let time = parts.contains(.screen) ? ScreenTimeReader.days() : nil
        let (bluetooth, network, screen) = await (air, net, time)
        var body = Body()
        switch bluetooth { case .success(let value)?: body.bluetooth = value; trouble[.bluetooth] = nil; case .failure(let problem)?: trouble[.bluetooth] = problem.words; case nil: break }
        if let network { body.network = network.report; trouble[.network] = network.denied ? "Lokales Netzwerk ist für RJ Love ausgeschaltet. Deshalb steht hier nur dein WLAN." : nil }
        switch screen { case .success(let value)?: body.screen = value; trouble[.screen] = nil; case .failure(let problem)?: trouble[.screen] = trouble[.screen] ?? problem.words; case nil: break }
        guard body.bluetooth != nil || body.network != nil || body.screen != nil, !Task.isCancelled else { return nil }
        return try? JSONEncoder().encode(body)
    }

    /// Both sides at once: this iPhone looks around, the other one is asked and gets a little time.
    func refresh(app: AppState) {
        guard state != .working else { return }
        withAnimation(.smooth) { state = .working }
        asking = Task {
            #if DEBUG
            if Self.preview { try? await Task.sleep(for: .seconds(1.5)); withAnimation { state = .fresh }; return }
            #endif
            let before = pair.partner.newest
            async let own: Void = collect(app: app)
            var found = false
            if (try? await app.api.askSurroundings()) != nil {
                for _ in 0..<9 {
                    try? await Task.sleep(for: .seconds(3)); if Task.isCancelled { return }
                    await load(app: app)
                    if let now = pair.partner.newest, now != before { found = true; break }
                }
            }
            await own
            withAnimation(.smooth) { state = found ? .fresh : .silent }
            if found { Haptics.success() }
            try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { withAnimation(.smooth) { state = .idle } }
        }
    }
    #if DEBUG
    func pretend(_ value: SurroundingsPair, sharing: Set<SurroundingsPart>) { pair = value; self.sharing = sharing }
    #endif
}

struct SurroundingsProblem: Error { let words: String }

// MARK: Bluetooth

/// Listens for a few seconds. Only names, kind and strength leave this class, never an identifier.
@MainActor private final class BluetoothScan: NSObject, @preconcurrency CBCentralManagerDelegate {
    private var center: CBCentralManager?
    private var ready: CheckedContinuation<CBManagerState, Never>?
    private var found: [UUID: NearbyThing] = [:]
    private var silent = Set<UUID>()
    private static let services = ["180A", "180F", "1812", "180D", "FE2C"].map { CBUUID(string: $0) }

    func run(first: Bool) async -> Result<SurroundingsReport.Bluetooth, SurroundingsProblem>? {
        guard first || CBCentralManager.authorization != .notDetermined else { return nil }
        let state: CBManagerState = await withCheckedContinuation { ready = $0; center = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false]) }
        guard let center else { return nil }
        switch state {
        case .poweredOn: break
        case .unauthorized: return .failure(.init(words: "Bluetooth ist für RJ Love in den iPhone-Einstellungen ausgeschaltet."))
        case .poweredOff: return .failure(.init(words: "Bluetooth ist gerade ausgeschaltet."))
        default: return .failure(.init(words: "Bluetooth ist auf diesem Gerät nicht verfügbar."))
        }
        for device in center.retrieveConnectedPeripherals(withServices: Self.services) {
            if let name = Self.tidy(device.name) { found[device.identifier] = NearbyThing(name: name, kind: ThingKind.guess(name), connected: true) }
        }
        center.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        try? await Task.sleep(for: .seconds(8))
        center.stopScan(); center.delegate = nil
        var things = Array(found.values)
        // Classic headphones do not show up in the search, but the iPhone knows where its sound goes.
        for output in AVAudioSession.sharedInstance().currentRoute.outputs where [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains(output.portType) {
            things.removeAll { $0.name == output.portName }
            things.append(NearbyThing(name: output.portName, kind: ThingKind.guess(output.portName, otherwise: "headphones"), connected: true))
        }
        // The same thing under several addresses appears once, as near as it was heard.
        var best: [String: NearbyThing] = [:]
        for thing in things { if let known = best[thing.name], known.connected == true || (known.strength ?? -200) >= (thing.strength ?? -200) && thing.connected != true { continue }; best[thing.name] = thing }
        let sorted = best.values.sorted { ($0.connected == true ? 1 : 0, $0.strength ?? -200, $1.name) > ($1.connected == true ? 1 : 0, $1.strength ?? -200, $0.name) }
        return .success(.init(devices: Array(sorted.prefix(40)), unnamed: silent.subtracting(found.keys).count))
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // While iOS still shows its question the state is unknown.
        guard central.state != .unknown, central.state != .resetting else { return }
        ready?.resume(returning: central.state); ready = nil
    }
    func centralManager(_ central: CBCentralManager, didDiscover device: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        guard let name = Self.tidy(advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? device.name) else { silent.insert(device.identifier); return }
        let strength = rssi.intValue > 20 || rssi.intValue < -127 ? nil : rssi.intValue
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let connected = found[device.identifier]?.connected
        found[device.identifier] = NearbyThing(name: name, kind: ThingKind.guess(name, otherwise: services.contains(CBUUID(string: "180D")) ? "health" : services.contains(CBUUID(string: "1812")) ? "keyboard" : "other"), strength: strength, connected: connected)
    }
    private static func tidy(_ name: String?) -> String? {
        let words = name?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) ?? ""
        return words.count < 2 ? nil : String(words.prefix(60))
    }
}

// MARK: Network

/// Devices introduce themselves in the network (AirPlay, printers, lamps …). Nothing is scanned or contacted.
@MainActor private final class NetworkScan {
    private static let services: [(type: String, kind: String, does: String)] = [
        ("_airplay._tcp", "tv", "AirPlay"), ("_raop._tcp", "speaker", "AirPlay-Ton"), ("_googlecast._tcp", "tv", "Google Cast"), ("_sonos._tcp", "speaker", "Sonos"),
        ("_spotify-connect._tcp", "speaker", "Spotify Connect"), ("_amzn-wplay._tcp", "tv", "Fire TV"), ("_companion-link._tcp", "other", "Apple-Gerät"),
        ("_hap._tcp", "home", "HomeKit"), ("_matter._tcp", "home", "Matter"), ("_hue._tcp", "light", "Hue"), ("_shelly._tcp", "home", "Shelly"), ("_esphomelib._tcp", "home", "ESPHome"), ("_home-assistant._tcp", "home", "Home Assistant"),
        ("_ipp._tcp", "printer", "Drucken"), ("_ipps._tcp", "printer", "Drucken"), ("_printer._tcp", "printer", "Drucken"),
        ("_smb._tcp", "computer", "Dateifreigabe"), ("_ssh._tcp", "computer", "Fernzugriff"), ("_nvstream._tcp", "game", "Spiele-Streaming"), ("_http._tcp", "other", "Weboberfläche")
    ]
    private var found: [String: (thing: NearbyThing, does: [String])] = [:]
    private var denied = false

    func run(first: Bool) async -> (report: SurroundingsReport.Network, denied: Bool)? {
        let type = DeviceStatusService.shared.networkType
        var report = SurroundingsReport.Network(wifi: nil, type: type, devices: [])
        guard type == "wifi" || type == "ethernet" else { return type == "offline" ? nil : (report, false) }
        report.wifi = await NEHotspotNetwork.fetchCurrent()?.ssid ?? DeviceStatusService.shared.wifiName
        let browsers = Self.services.map { service in
            let browser = NWBrowser(for: .bonjourWithTXTRecord(type: service.type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { results, _ in MainActor.assumeIsolated { for result in results { self.add(result, service.kind, service.does) } } }
            browser.stateUpdateHandler = { state in
                MainActor.assumeIsolated {
                    switch state {
                    case .waiting(.dns(let code)), .failed(.dns(let code)): if code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) { self.denied = true }
                    case .ready: self.denied = false
                    default: break
                    }
                }
            }
            browser.start(queue: .main); return browser
        }
        // The very first time iOS asks its question now; the search waits for the answer.
        if first { for _ in 0..<40 where found.isEmpty { try? await Task.sleep(for: .milliseconds(500)) } }
        try? await Task.sleep(for: .seconds(5))
        browsers.forEach { $0.cancel() }
        report.devices = Array(found.values.map { entry in var thing = entry.thing; thing.detail = entry.does.prefix(3).joined(separator: ", "); return thing }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.prefix(60))
        return (report, denied && found.isEmpty)
    }
    private func add(_ result: NWBrowser.Result, _ kind: String, _ does: String) {
        guard case .service(let raw, _, _, _) = result.endpoint else { return }
        var record: [String: String] = [:]
        if case .bonjour(let text) = result.metadata { record = text.dictionary }
        // Some devices only carry a number: then what they are is the better name.
        guard let name = Self.tidy(record["fn"] ?? record["n"] ?? raw).flatMap({ $0.contains("::") || $0.hasPrefix("amzn") ? does : $0 }) else { return }
        let model = record["model"] ?? record["am"] ?? record["md"] ?? "", guess = ThingKind.guess(name + " " + model, otherwise: kind), key = name.lowercased()
        if var known = found[key] {
            if !known.does.contains(does) { known.does.append(does) }
            if known.thing.kind == "other" { known.thing.kind = guess }
            found[key] = known
        } else { found[key] = (NearbyThing(name: name, kind: guess), [does]) }
    }
    /// Without hardware addresses and serial numbers, which some devices carry in their name.
    static func tidy(_ raw: String) -> String? {
        var name = raw.replacingOccurrences(of: "^[0-9A-Fa-f:]{12,17}@", with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "[-_ (]*(?:[0-9A-Fa-f]{2}[:-]){2,7}[0-9A-Fa-f]{2}\\)?", with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: "[-_ ]*\\b(?=[0-9A-Fa-f]*[0-9])[0-9A-Fa-f]{6,}(?:-[0-9A-Fa-f]{4,})*\\b", with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: " #[0-9]+$", with: "", options: .regularExpression)  // the same service several times
        name = name.replacingOccurrences(of: "[-_]+$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.count < 2 ? nil : String(name.prefix(60))
    }
}

enum ThingKind {
    static func guess(_ words: String, otherwise: String = "other") -> String {
        let name = words.lowercased()
        let known: [(String, [String])] = [
            ("tracker", ["airtag", "smarttag", "tile", "find my"]), ("watch", ["watch", "band", "fitbit", "garmin", "amazfit"]),
            ("headphones", ["airpods", "buds", "kopfhörer", "headphone", "headset", "wh-", "wf-", "beats", "bose qc", "earphone", "jabra", "jbl live", "jbl tune", "soundcore"]),
            ("phone", ["iphone", "galaxy", "pixel", "handy", "oneplus", "xiaomi"]), ("tablet", ["ipad", "tablet"]),
            ("computer", ["macbook", "imac", "mac mini", "macmini", "mac studio", "laptop", "notebook", "desktop", "windows", " pc", "pc-", "nas", "synology", "diskstation", "raspberry"]),
            ("tv", ["apple tv", "appletv", "fernseh", " tv", "tv ", "[tv]", "bravia", "chromecast", "fire", "webos"]),
            ("speaker", ["homepod", "audioaccessory", "sonos", "echo", "speaker", "lautsprecher", "soundbar", "flip", "charge", "boom", "megaboom", "google home", "nest mini"]),
            ("light", ["hue", "lamp", "licht", "light", "bulb", "led", "nanoleaf", "govee", "tradfri"]), ("printer", ["drucker", "printer", "laserjet", "officejet", "envy", "epson", "canon", "brother", "deskjet"]),
            ("router", ["fritz", "router", "repeater", "speedport", "access point", "unifi"]), ("camera", ["camera", "kamera", "cam ", "gopro", "insta360"]),
            ("car", ["car", "bmw", "audi", "vw ", "tesla", "mercedes", "opel", "ford", "skoda", "obd"]), ("health", ["scale", "waage", "polar", "zahnbürste", "oral-b", "toothbrush", "sonicare"]),
            ("game", ["controller", "playstation", "xbox", "nintendo", "joy-con", "ps5", "ps4"]), ("keyboard", ["keyboard", "tastatur", "mouse", "maus", "trackpad", "pencil", "mx "]), ("home", ["homekit", "thermo", "plug", "steckdose", "shelly", "eve ", "bridge", "sensor", "ikea"])]
        return known.first { $0.1.contains { name.contains($0) } }?.0 ?? otherwise
    }
    static func symbol(_ kind: String) -> String {
        switch kind {
        case "headphones": "headphones"; case "speaker": "hifispeaker.fill"; case "watch": "applewatch"; case "phone": "iphone"; case "computer": "laptopcomputer"; case "tablet": "ipad"
        case "tv": "tv.fill"; case "light": "lightbulb.fill"; case "home": "house.fill"; case "printer": "printer.fill"; case "car": "car.fill"; case "tracker": "location.circle.fill"
        case "health": "heart.fill"; case "keyboard": "keyboard.fill"; case "game": "gamecontroller.fill"; case "storage": "externaldrive.fill"; case "router": "wifi.router.fill"; case "camera": "camera.fill"
        default: "wave.3.right.circle.fill"
        }
    }
}

// MARK: Screen time

/// Only the sum of every day. Apple allows this in the EU from iOS 26.4 on, after an explicit yes on the iPhone.
@MainActor enum ScreenTimeReader {
    /// iOS lets an app from TestFlight talk to its screen time service only with the right `family-controls`,
    /// and Apple has to grant that one first. Set to true together with that right in `RJLove.entitlements`.
    nonisolated static let unlocked = false
    nonisolated static let waiting = "Apple muss RJ Love dafür erst freischalten. Dein Wunsch ist gemerkt: Sobald es geht, fragt die App dich von selbst noch einmal."
    nonisolated static func reason(_ error: any Error) -> String {
        let plain = error as NSError
        // The sandbox closes the connection before iOS even asks.
        if plain.domain == NSCocoaErrorDomain, (4097...4101).contains(plain.code) { return waiting }
        switch error as? FamilyControlsError {
        case .authorizationCanceled: return "Du hast den Zugriff auf die Bildschirmzeit nicht erlaubt."
        case .authorizationConflict: return "Eine andere App darf schon deine Bildschirmzeit lesen. iOS erlaubt das immer nur einer."
        case .authenticationMethodUnavailable: return "Dafür braucht dein iPhone einen Gerätecode."
        case .networkError: return "Dafür braucht dein iPhone gerade Internet. Versuch es gleich noch einmal."
        case .invalidAccountType: return "Dafür musst du auf dem iPhone mit deinem Apple Account angemeldet sein."
        case .restricted: return "Eine Einschränkung auf deinem iPhone sperrt den Zugriff auf die Bildschirmzeit."
        default: return "iOS gibt die Bildschirmzeit gerade nicht frei (\(plain.domain) \(plain.code))."
        }
    }
    /// Nil when everything is fine, otherwise the reason in plain words.
    static func ask() async -> String? {
        guard #available(iOS 26.4, *) else { return "Dafür braucht dein iPhone mindestens iOS 26.4." }
        let center = AuthorizationCenter.shared
        if center.authorizationStatus == .approvedWithDataAccess { return nil }
        do { try await center.requestAuthorization(for: .individual) } catch {
            DebugLogger.shared.log("Bildschirmzeit: \(error)", category: "Umgebung")
            return reason(error)
        }
        return center.authorizationStatus == .approvedWithDataAccess ? nil : "iOS hat den Zugriff auf die Bildschirmzeit nicht erlaubt."
    }
    static func days() async -> Result<SurroundingsReport.Screen, SurroundingsProblem>? {
        guard #available(iOS 26.4, *), AuthorizationCenter.shared.authorizationStatus == .approvedWithDataAccess else { return .failure(.init(words: "Der Zugriff auf die Bildschirmzeit fehlt. Schalte sie aus und wieder ein.")) }
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        guard let start = calendar.date(byAdding: .day, value: -13, to: today) else { return nil }
        let filter = DeviceActivityFilter(segment: .daily(during: DateInterval(start: start, end: .now)), devices: .init([.iPhone]))
        let sums = Sums()
        let reading = Task { @MainActor in
            do {
                for try await data in DeviceActivityData.activityData(filteredBy: filter, using: .live) {
                    var days: [String: Int] = [:]
                    for await segment in data.activitySegments { days[dayKey(segment.dateInterval.start), default: 0] += Int(segment.totalActivityDuration) }
                    // A later answer for the same device replaces the earlier one.
                    sums.byDevice[(data.device.name ?? "") + (data.user.appleID ?? "")] = days
                }
            } catch { if !(error is CancellationError) { DebugLogger.shared.log("Bildschirmzeit lesen: \(error)", category: "Umgebung"); sums.failed = true } }
            sums.done = true
        }
        for _ in 0..<40 where !sums.done { try? await Task.sleep(for: .milliseconds(250)) }
        reading.cancel()
        guard !sums.byDevice.isEmpty else { return .failure(.init(words: "iOS hat gerade keine Bildschirmzeit geliefert. Ist sie in den iPhone-Einstellungen eingeschaltet?")) }
        var total: [String: Int] = [:]
        for device in sums.byDevice.values { for (day, seconds) in device { total[day, default: 0] += seconds } }
        return .success(.init(days: total.keys.sorted().map { .init(day: $0, seconds: min(86400, max(0, total[$0] ?? 0))) }))
    }
    private final class Sums { var byDevice: [String: [String: Int]] = [:]; var done = false; var failed = false }
    nonisolated static func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    nonisolated static func words(_ seconds: Int) -> String {
        let minutes = seconds / 60
        return minutes < 60 ? "\(minutes) Min." : minutes % 60 == 0 ? "\(minutes / 60) Std." : "\(minutes / 60) Std. \(minutes % 60) Min."
    }
}
extension SurroundingsReport.Screen {
    func seconds(_ key: String) -> Int? { days.first { $0.day == key }?.seconds }
    /// Today and the six days before. Days without a report count as unknown, not as zero.
    static func week(now: Date = .now) -> [(key: String, date: Date)] {
        (0..<7).reversed().compactMap { back in Calendar.current.date(byAdding: .day, value: -back, to: Calendar.current.startOfDay(for: now)).map { (ScreenTimeReader.dayKey($0), $0) } }
    }
    var today: Int? { seconds(ScreenTimeReader.dayKey(.now)) }
    var weekTotal: Int? { let known = Self.week().compactMap { seconds($0.key) }; return known.isEmpty ? nil : known.reduce(0, +) }
    var average: Int? { let known = Self.week().compactMap { seconds($0.key) }; return known.isEmpty ? nil : known.reduce(0, +) / known.count }
}
