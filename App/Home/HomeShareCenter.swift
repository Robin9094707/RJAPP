import HomeKit
import SwiftUI

/// A home of Apple Home with its devices.
@MainActor struct House: Identifiable {
    let id: String, name: String
    var home: HMHome? = nil
    var devices: [HomeDevice]
    var admin = true, primary = false
}

/// The two homes: whose is whose, what is allowed, and the small bar at the edge. HomeKit runs on this iPhone alone; the server only keeps the permissions.
@MainActor @Observable final class HomeShareCenter {
    static let shared = HomeShareCenter()
    static let stripKey = "rjlove.home.strip", sideKey = "rjlove.home.side", heightKey = "rjlove.home.height"
    private static let mineKey = "rjlove.home.mine", theirsKey = "rjlove.home.theirs", knownKey = "rjlove.home.known", askedKey = "rjlove.home.asked"

    private(set) var state = HomeShareState()
    private(set) var known = false
    private(set) var houses: [House] = []
    /// Chosen on this iPhone: HomeKit gives every iPhone other numbers, so neither belongs into the backup.
    private(set) var mineID = UserDefaults.standard.string(forKey: "rjlove.home.mine") ?? ""
    private(set) var chosenTheirs = UserDefaults.standard.string(forKey: "rjlove.home.theirs") ?? ""
    var panel = false
    /// The camera that goes on in its own little window.
    private(set) var floating: HomeDevice?
    var note: String?
    /// Just hidden by holding it: says where it comes back.
    var stripNote = false
    var problem: String?
    private(set) var busy = false
    private(set) var asked = UserDefaults.standard.bool(forKey: "rjlove.home.asked")
    private(set) var stripOn = UserDefaults.standard.object(forKey: "rjlove.home.strip") as? Bool ?? true
    private(set) var left = UserDefaults.standard.string(forKey: "rjlove.home.side") == "left"
    private(set) var height = UserDefaults.standard.object(forKey: "rjlove.home.height") as? Double ?? 0.42
    @ObservationIgnored weak var app: AppState?
    @ObservationIgnored private var publishing: Task<Void, Never>?
    @ObservationIgnored private var noting: Task<Void, Never>?
    @ObservationIgnored let floatViewer = UUID()
    #if DEBUG
    static let preview = ProcessInfo.processInfo.arguments.contains("--preview") || ProcessInfo.processInfo.arguments.contains("--preview-home")
    #else
    static let preview = false
    #endif

    /// Servers before 13.19.0 keep no permissions; everything else of Apple Home works as before.
    var enabled: Bool { app?.features?.homeShareEnabled == true || Self.preview }
    var name: String { app?.partner?.displayName ?? "Schatzi" }
    var connected: Bool { HomeKitDashboard.shared.enabled || (Self.preview && !houses.isEmpty) }
    var introDue: Bool { enabled && known && !asked && !Self.preview && app?.partner != nil && SigningProfile.current.homeKit }

    // MARK: Whose is whose

    var mine: House? { houses.first { $0.id == mineID } }
    var theirs: House? { house(theirsID) }
    private(set) var theirsID = ""
    func house(_ id: String) -> House? { id.isEmpty ? nil : houses.first { $0.id == id } }
    func device(_ id: String) -> HomeDevice? { for house in houses { if let found = house.devices.first(where: { $0.id == id }) { return found } }; return nil }
    private func resolve() {
        let all: [(id: String, prints: [HomePrint])] = houses.map { (id: $0.id, prints: $0.devices.map(\.print)) }
        // A new iPhone knows nothing yet, but the own devices are on the server.
        if mine == nil, state.mine.ready, let found = HomeRules.match(all, devices: state.mine.devices) { mineID = found; UserDefaults.standard.set(found, forKey: Self.mineKey) }
        let others = houses.filter { $0.id != mineID }
        if others.contains(where: { $0.id == chosenTheirs }) { theirsID = chosenTheirs }
        else if let match = HomeRules.match(all.filter { $0.id != mineID }, devices: state.theirs?.devices ?? []) { theirsID = match }
        else { theirsID = others.count == 1 && !mineID.isEmpty ? others[0].id : "" }
    }
    /// The home somebody most likely calls their own.
    var suggestedMine: String {
        if mine != nil { return mineID }
        let all = houses.map { (id: $0.id, prints: $0.devices.map(\.print)) }
        if let found = HomeRules.match(all, devices: state.mine.devices) { return found }
        let partner = HomeRules.match(all, devices: state.theirs?.devices ?? [])
        let left = houses.filter { $0.id != partner }, own = left.filter(\.admin)
        if own.count == 1 { return own[0].id }
        return (own.first { $0.primary } ?? left.first { $0.primary } ?? own.first ?? left.first)?.id ?? ""
    }

    // MARK: What is allowed

    /// How the other one named this device to the server. Nothing when they cannot be told apart.
    private func entry(_ device: HomeDevice) -> HomeShareState.Device? {
        guard let list = state.theirs?.devices, let house = house(device.houseID) else { return nil }
        if let exact = list.first(where: { $0.key == device.print.key }) { return exact }
        let near = list.filter { $0.loose == device.print.loose }
        return near.count == 1 && house.devices.filter({ $0.print.loose == device.print.loose }).count == 1 ? near[0] : nil
    }
    /// `nil`: the other one keeps it, or it is not clear yet whose home this is.
    func access(_ device: HomeDevice) -> HomeMode? {
        guard enabled, state.theirs?.ready == true, device.houseID != mineID else { return .control }
        if theirsID.isEmpty { return nil }
        if device.houseID != theirsID { return .control }
        guard let house = house(device.houseID) else { return nil }
        return HomeRules.allowed(device.print, by: state.theirs?.devices ?? [], same: house.devices.filter { $0.print.loose == device.print.loose }.count)
    }
    func sees(_ device: HomeDevice) -> Bool { guard let mode = access(device) else { return false }; return mode != .hidden }
    func may(_ device: HomeDevice) -> Bool {
        guard access(device) == .control else { return false }
        return !governed(device.houseID) || state.theirs?.present == true
    }
    func refusal(_ device: HomeDevice) -> String { access(device) == .control ? "\(name) ist gerade nicht zu Hause. Dann kannst du nur schauen." : "\(name) hat das nur zum Ansehen freigegeben." }
    /// The rules of the other one count for this home.
    func governed(_ house: String) -> Bool { enabled && state.theirs?.ready == true && house == theirsID }
    func tucked(_ device: HomeDevice) -> Bool { device.houseID == theirsID && state.hidden.contains(entry(device)?.key ?? device.print.key) }
    /// What this iPhone shows of a home: allowed, useful and not put away here.
    func shown(_ house: House?) -> [HomeDevice] { (house?.devices ?? []).filter { $0.useful && sees($0) && !tucked($0) } }
    func putAway(_ house: House?) -> [HomeDevice] { (house?.devices ?? []).filter { $0.useful && sees($0) && tucked($0) } }
    /// Scenes may move everything at once, so every part of them has to be allowed.
    func may(_ scene: HMActionSet, in house: House) -> Bool {
        guard enabled, state.theirs?.ready == true, house.id != mineID else { return true }
        if theirsID.isEmpty { return false }
        guard governed(house.id) else { return true }
        guard state.theirs?.present == true, !scene.actions.isEmpty else { return false }
        return scene.actions.allSatisfy { action in
            guard let write = action as? HMCharacteristicWriteAction<NSCopying>, let id = write.characteristic.service?.accessory?.uniqueIdentifier.uuidString, let device = house.devices.first(where: { $0.id == id }) else { return false }
            return may(device)
        }
    }

    // MARK: The small bar

    var theirsPresent: Bool { state.theirs?.ready == true && state.theirs?.present == true }
    var stripReady: Bool { enabled && connected && stripOn && theirsPresent && theirs != nil && !shown(theirs).isEmpty }
    func showStrip(_ on: Bool) {
        stripOn = on; UserDefaults.standard.set(on, forKey: Self.stripKey); if !on { panel = false }
        noting?.cancel(); stripNote = false; save()
    }
    func put(left: Bool) { self.left = left; UserDefaults.standard.set(left ? "left" : "right", forKey: Self.sideKey); save() }
    func put(height: Double, done: Bool) { self.height = min(1, max(0, height)); if done { UserDefaults.standard.set(self.height, forKey: Self.heightKey); save() } }
    func hideByHolding() {
        showStrip(false); Haptics.success()
        withAnimation(.spring(duration: 0.35)) { stripNote = true }
        noting = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { stripNote = false } } }
    }
    private func save() { guard let app, !Self.preview else { return }; Task { await SettingsBackup.shared.sync(app: app) } }
    /// After the backup came back.
    func reloadPreferences() {
        let defaults = UserDefaults.standard
        stripOn = defaults.object(forKey: Self.stripKey) as? Bool ?? true; left = defaults.string(forKey: Self.sideKey) == "left"; height = min(1, max(0, defaults.object(forKey: Self.heightKey) as? Double ?? 0.42))
        if !stripOn { panel = false }
    }

    // MARK: The window that stays

    func float(_ device: HomeDevice) {
        if let floating { HomeCameraSessions.shared.feed(floating).release(floatViewer) }
        HomeCameraSessions.shared.feed(device).retain(floatViewer, autoplay: true)
        withAnimation(.spring(duration: 0.4)) { floating = device; panel = false }
    }
    func unfloat(_ words: String? = nil) {
        guard let device = floating else { return }
        withAnimation(.spring(duration: 0.3)) { floating = nil }
        HomeCameraSessions.shared.feed(device).release(floatViewer)
        if let words { say(words) }
    }
    func say(_ words: String) {
        withAnimation(.spring(duration: 0.3)) { note = words }
        Task { try? await Task.sleep(for: .seconds(4)); if note == words { withAnimation { note = nil } } }
    }

    // MARK: From outside

    func adopt(_ value: HomeShareState) {
        let was = theirsPresent, first = !known
        if state != value { withAnimation(.smooth(duration: 0.35)) { state = value } }
        known = true; resolve(); enforce()
        if was, !theirsPresent, panel { withAnimation(.spring(duration: 0.35)) { panel = false }; say("\(name) ist nicht mehr zu Hause.") }
        if first {
            if HomeKitDashboard.shared.enabled { HomeKitDashboard.shared.activate() }
            app?.offerForegroundMoments()
        }
        publishSoon()
    }
    /// What was just taken back ends at once, also while it runs.
    private func enforce() {
        for house in houses { for device in house.devices where device.camera {
            if !sees(device) { if floating?.id == device.id { unfloat("\(name) hat die Kamera gerade ausgeblendet.") }; HomeCameraSessions.shared.end(device.id) }
            else if !may(device) { HomeCameraSessions.shared.hush(device.id) }
        } }
    }
    /// Apple Home told something new.
    func homesChanged(_ homes: [HMHome]) {
        let before = Dictionary(houses.flatMap(\.devices).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        houses = homes.map { home in
            let devices = home.accessories.map { accessory in let fresh = HomeDevice(accessory, in: home); if let old = before[fresh.id], old.same(as: fresh) { return old }; return fresh }
            return House(id: home.uniqueIdentifier.uuidString, name: home.name, home: home, devices: devices, admin: home.homeAccessControl(for: home.currentUser).isAdministrator, primary: home.isPrimary)
        }
        if let floating { if let now = device(floating.id) { self.floating = now } else { unfloat() } }
        resolve(); enforce(); publishSoon()
    }
    func reset() {
        publishing?.cancel(); unfloat(); panel = false; state = .init(); known = false; note = nil; stripNote = false; problem = nil
        for key in [Self.mineKey, Self.theirsKey, Self.knownKey, Self.askedKey] { UserDefaults.standard.removeObject(forKey: key) }
        mineID = ""; chosenTheirs = ""; theirsID = ""; asked = false
    }

    // MARK: To the server

    func answered() { asked = true; UserDefaults.standard.set(true, forKey: Self.askedKey) }
    func chooseTheirs(_ id: String) { chosenTheirs = id; UserDefaults.standard.set(id, forKey: Self.theirsKey); resolve(); enforce() }
    /// One's own home and the saved place that says whether somebody is there.
    @discardableResult func setUp(_ house: String, place: String?) async -> Bool {
        #if DEBUG
        if Self.preview { mineID = house; state.mine.ready = true; state.mine.placeID = place; resolve(); answered(); return true }
        #endif
        let moved = !mineID.isEmpty && mineID != house
        if moved { UserDefaults.standard.removeObject(forKey: Self.knownKey) }
        var body: [String: Any] = ["place_id": place ?? NSNull()]; if moved { body["fresh"] = true }
        publishing?.cancel()
        guard await post("setup", body, before: { self.mineID = house; UserDefaults.standard.set(house, forKey: Self.mineKey) }) else { return false }
        answered(); await publish(); return true
    }
    func set(_ device: HomeShareState.Device, _ mode: HomeMode) async {
        #if DEBUG
        if Self.preview { if let index = state.mine.devices.firstIndex(where: { $0.key == device.key }) { state.mine.devices[index].mode = mode }; return }
        #endif
        await post("mode", ["key": device.key, "mode": mode.rawValue])
    }
    func tuck(_ device: HomeDevice, _ hidden: Bool) async {
        let key = entry(device)?.key ?? device.print.key
        #if DEBUG
        if Self.preview { withAnimation { if hidden { state.hidden.append(key) } else { state.hidden.removeAll { $0 == key } } }; return }
        #endif
        await post("hide", ["key": key, "hidden": hidden])
    }
    func leave() async {
        #if DEBUG
        if Self.preview { state.mine = .init(); return }
        #endif
        publishing?.cancel(); UserDefaults.standard.removeObject(forKey: Self.knownKey); await post("leave", [:])
    }
    func refresh() async {
        guard enabled, !Self.preview, let api = app?.api, let request = try? api.request(path: "/v1/chat/homes", method: "GET"), let value = try? await api.execute(request, as: HomeShareState.self) else { return }
        adopt(value)
    }
    @discardableResult private func post(_ what: String, _ body: [String: Any], before: () -> Void = {}) async -> Bool {
        guard let api = app?.api else { return false }
        busy = true; defer { busy = false }
        do { let value = try await api.chatPost("/homes/" + what, body, as: HomeShareState.self); before(); adopt(value); problem = nil; return true }
        catch { problem = error.localizedDescription; Haptics.warning(); return false }
    }
    /// Apple Home loads piece by piece; the list goes out once it is calm.
    private func publishSoon() {
        guard enabled, !Self.preview, state.mine.ready, mine != nil else { return }
        publishing?.cancel(); publishing = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { await publish() } }
    }
    private func publish() async {
        guard let house = mine, state.mine.ready, let api = app?.api else { return }
        let found = house.devices.filter(\.useful).map { HomeRules.Found(uid: $0.id, print: $0.print, secure: $0.secure) }
        guard !found.isEmpty else { return }
        let before = UserDefaults.standard.dictionary(forKey: Self.knownKey) as? [String: String] ?? [:]
        let list = HomeRules.merge(found: found, saved: state.mine.devices, known: before)
        let plain = list.map { device in var device = device; device.was = nil; return device }
        if plain != state.mine.devices {
            let body = list.map { device -> [String: Any] in
                var one: [String: Any] = ["key": device.key, "loose": device.loose, "kind": device.kind, "secure": device.secure, "mode": device.mode.rawValue]
                if let was = device.was { one["was"] = was }
                return one
            }
            guard let value = try? await api.chatPost("/homes/devices", ["devices": body], as: HomeShareState.self), mineID == house.id else { return }
            if state != value { state = value }
        }
        UserDefaults.standard.set(Dictionary(found.map { ($0.uid, $0.print.key) }, uniquingKeysWith: { a, _ in a }), forKey: Self.knownKey)
    }

    #if DEBUG
    /// Two sample homes for pictures: nothing of it is real.
    func pretend(_ app: AppState, present: Bool = true) {
        self.app = app
        func toggle(_ on: Bool, _ id: String) -> HomeControl { HomeControl(id: id, style: .toggle, label: "Eingeschaltet", value: on ? 1 : 0) }
        func percent(_ value: Double, _ id: String, _ label: String = "Helligkeit") -> HomeControl { HomeControl(id: id, style: .percent, label: label, value: value) }
        func devices(_ house: String) -> [HomeDevice] { [
            HomeDevice(sample: "Kamera Flur", house: house, room: "Flur", symbol: "web.camera.fill", camera: true, controls: []),
            HomeDevice(sample: "Stehlampe", house: house, room: "Wohnzimmer", symbol: "lightbulb.fill", controls: [toggle(true, house + "1"), percent(65, house + "2")]),
            HomeDevice(sample: "Lichterkette", house: house, room: "Schlafzimmer", symbol: "lightbulb.fill", controls: [toggle(false, house + "3")]),
            HomeDevice(sample: "Heizung", house: house, room: "Wohnzimmer", symbol: "thermometer.medium", controls: [HomeControl(id: house + "4", style: .degrees, label: "Zieltemperatur", value: 21, range: 10...28, step: 0.5), HomeControl(id: house + "5", style: .reading, label: "Temperatur", value: 20.5, writable: false, words: "20,5 °C")]),
            HomeDevice(sample: "Rollladen", house: house, room: "Schlafzimmer", symbol: "blinds.horizontal.closed", controls: [percent(40, house + "6", "Öffnung")]),
            HomeDevice(sample: "Kaffeemaschine", house: house, room: "Küche", symbol: "powerplug.fill", controls: [toggle(false, house + "7")]),
            HomeDevice(sample: "Wohnungstür", house: house, room: "Flur", symbol: "lock.fill", secure: true, controls: [HomeControl(id: house + "8", style: .lock, label: "Schloss", value: 1)]),
            HomeDevice(sample: "Ventilator", house: house, room: "Küche", symbol: "fan.fill", reachable: false, controls: [toggle(false, house + "9")])] }
        func list(_ house: String, _ locked: HomeMode) -> [HomeShareState.Device] { devices(house).map { .init(key: $0.print.key, loose: $0.print.loose, kind: $0.print.kind, secure: $0.secure, mode: $0.secure ? locked : $0.name == "Heizung" ? .view : .control) } }
        houses = [House(id: "mine", name: "Zuhause", devices: devices("mine"), primary: true), House(id: "theirs", name: "Kleine Wohnung", devices: devices("theirs"), admin: false)]
        let places = [HomeShareState.Place(id: "p1", name: "Zuhause", home: true), HomeShareState.Place(id: "p2", name: "Kleine Wohnung", home: true)]
        mineID = "mine"; theirsID = "theirs"; known = true
        state = HomeShareState(mine: .init(ready: true, placeID: "p1", place: "Zuhause", present: true, devices: list("mine", .hidden)), theirs: .init(ready: true, placeID: "p2", place: "Kleine Wohnung", present: present, devices: list("theirs", .hidden).filter { $0.mode != .hidden }), places: places, suggested: "p1")
        stripOn = true
    }
    #endif
}
