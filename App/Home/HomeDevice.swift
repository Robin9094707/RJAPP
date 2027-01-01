import HomeKit
import Observation
import SwiftUI

/// One thing of a device that can be read or changed.
struct HomeControl: Identifiable, Equatable {
    enum Style: Equatable { case toggle, percent, degrees, lock, door, alarm, reading }
    let id: String
    let style: Style, label: String
    var value: Double?
    var writable = true
    var range: ClosedRange<Double> = 0...100
    var step: Double = 1
    /// What a reading says.
    var words: String? = nil
    var on: Bool { (value ?? 0) > 0 }
}

/// A device of Apple Home as RJ Love shows it, yours or the other one's. In the preview there is no accessory behind it.
@MainActor @Observable final class HomeDevice: NSObject, Identifiable, HMAccessoryDelegate {
    let id: String, houseID: String, name: String, room: String, symbol: String
    let secure: Bool, camera: Bool
    @ObservationIgnored let print: HomePrint
    @ObservationIgnored let accessory: HMAccessory?
    private(set) var reachable: Bool
    private(set) var controls: [HomeControl]
    private(set) var busy: Set<String> = []
    var problem: String?
    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var found: [String: HMCharacteristic] = [:]

    init(_ accessory: HMAccessory, in home: HMHome) {
        let whole = home.roomForEntireHome()
        // iOS names the room "everything else" in the language of each iPhone.
        room = accessory.room.flatMap { $0.uniqueIdentifier == whole.uniqueIdentifier ? nil : $0.name } ?? ""
        id = accessory.uniqueIdentifier.uuidString; houseID = home.uniqueIdentifier.uuidString; name = accessory.name; self.accessory = accessory; reachable = accessory.isReachable
        camera = !(accessory.cameraProfiles ?? []).isEmpty
        secure = Self.secures(accessory)
        symbol = Self.symbol(accessory, camera: !(accessory.cameraProfiles ?? []).isEmpty)
        print = HomePrint(name: accessory.name, room: room, maker: accessory.manufacturer, model: accessory.model, category: accessory.category.categoryType)
        controls = []
        super.init()
        for service in accessory.services { for item in service.characteristics { if let control = Self.control(item, in: service, many: accessory.services.filter { $0.isUserInteractive }.count > 1) { controls.append(control); found[control.id] = item } } }
    }
    #if DEBUG
    init(sample name: String, house: String, room: String, symbol: String, secure: Bool = false, camera: Bool = false, reachable: Bool = true, controls: [HomeControl]) {
        id = house + name; houseID = house; self.name = name; self.room = room; self.symbol = symbol; self.secure = secure; self.camera = camera; self.reachable = reachable; self.controls = controls; accessory = nil
        print = HomePrint(name: name, room: room, maker: "Muster", model: symbol, category: symbol); super.init()
    }
    #endif

    /// The same device after Apple Home changed something: kept when nothing of it is new, so open pages stay calm.
    func same(as other: HomeDevice) -> Bool { accessory === other.accessory && print == other.print && name == other.name && controls.map(\.id) == other.controls.map(\.id) && camera == other.camera && houseID == other.houseID }

    // MARK: What it is

    private static func secures(_ accessory: HMAccessory) -> Bool {
        let kinds = [HMAccessoryCategoryTypeSecuritySystem, HMAccessoryCategoryTypeDoor, HMAccessoryCategoryTypeDoorLock, HMAccessoryCategoryTypeGarageDoorOpener, HMAccessoryCategoryTypeWindow]
        let parts = [HMServiceTypeLockMechanism, HMServiceTypeLockManagement, HMServiceTypeSecuritySystem, HMServiceTypeGarageDoorOpener, HMServiceTypeDoor, HMServiceTypeWindow]
        return kinds.contains(accessory.category.categoryType) || accessory.services.contains { parts.contains($0.serviceType) }
    }
    private static func symbol(_ accessory: HMAccessory, camera: Bool) -> String {
        if camera { return "web.camera.fill" }
        switch accessory.category.categoryType {
        case HMAccessoryCategoryTypeLightbulb: return "lightbulb.fill"
        case HMAccessoryCategoryTypeOutlet: return "powerplug.fill"
        case HMAccessoryCategoryTypeSwitch, HMAccessoryCategoryTypeProgrammableSwitch: return "switch.2"
        case HMAccessoryCategoryTypeThermostat, HMAccessoryCategoryTypeAirHeater, HMAccessoryCategoryTypeAirConditioner: return "thermometer.medium"
        case HMAccessoryCategoryTypeDoorLock: return "lock.fill"
        case HMAccessoryCategoryTypeDoor: return "door.left.hand.closed"
        case HMAccessoryCategoryTypeWindow: return "window.vertical.closed"
        case HMAccessoryCategoryTypeGarageDoorOpener: return "door.garage.closed"
        case HMAccessoryCategoryTypeSecuritySystem: return "shield.lefthalf.filled"
        case HMAccessoryCategoryTypeWindowCovering: return "blinds.horizontal.closed"
        case HMAccessoryCategoryTypeFan: return "fan.fill"
        case HMAccessoryCategoryTypeAirPurifier: return "air.purifier.fill"
        case HMAccessoryCategoryTypeAirHumidifier, HMAccessoryCategoryTypeAirDehumidifier: return "humidifier.fill"
        case HMAccessoryCategoryTypeSensor: return "sensor.fill"
        case HMAccessoryCategoryTypeBridge, HMAccessoryCategoryTypeRangeExtender: return "point.3.connected.trianglepath.dotted"
        case HMAccessoryCategoryTypeTelevision, HMAccessoryCategoryTypeTelevisionSetTopBox, HMAccessoryCategoryTypeTelevisionStreamingStick: return "tv.fill"
        case HMAccessoryCategoryTypeSpeaker, HMAccessoryCategoryTypeAudioReceiver: return "hifispeaker.fill"
        default: return accessory.services.contains { $0.serviceType == HMServiceTypeLightbulb } ? "lightbulb.fill" : "house.fill"
        }
    }
    private static func control(_ item: HMCharacteristic, in service: HMService, many: Bool) -> HomeControl? {
        let writable = item.properties.contains(HMCharacteristicPropertyWritable), key = item.uniqueIdentifier.uuidString
        let low = item.metadata?.minimumValue?.doubleValue, high = item.metadata?.maximumValue?.doubleValue
        func make(_ style: HomeControl.Style, _ label: String, _ range: ClosedRange<Double> = 0...100, step: Double = 1) -> HomeControl { HomeControl(id: key, style: style, label: label, writable: writable, range: range, step: step) }
        switch item.characteristicType {
        case HMCharacteristicTypePowerState, HMCharacteristicTypeActive: return make(.toggle, many && !service.name.isEmpty ? service.name : "Eingeschaltet")
        case HMCharacteristicTypeBrightness: return make(.percent, "Helligkeit")
        case HMCharacteristicTypeTargetPosition: return make(.percent, "Öffnung")
        case HMCharacteristicTypeRotationSpeed: return make(.percent, "Stärke", 0...max(1, high ?? 100))
        case HMCharacteristicTypeTargetTemperature:
            let from = low ?? 10; return make(.degrees, "Zieltemperatur", from...max(from + 1, high ?? 30), step: 0.5)
        case HMCharacteristicTypeTargetLockMechanismState: return make(.lock, "Schloss")
        case HMCharacteristicTypeTargetDoorState: return make(.door, "Tor")
        case HMCharacteristicTypeTargetSecuritySystemState: return make(.alarm, "Alarmanlage")
        case HMCharacteristicTypeCurrentTemperature: return make(.reading, "Temperatur")
        case HMCharacteristicTypeCurrentRelativeHumidity: return make(.reading, "Luftfeuchtigkeit")
        case HMCharacteristicTypeMotionDetected: return make(.reading, "Bewegung")
        case HMCharacteristicTypeOccupancyDetected: return make(.reading, "Anwesenheit")
        case HMCharacteristicTypeContactState: return make(.reading, "Kontakt")
        default: return nil
        }
    }
    private static func words(_ item: HMCharacteristic) -> String? {
        guard let value = item.value as? NSNumber else { return nil }
        switch item.characteristicType {
        case HMCharacteristicTypeCurrentTemperature: return value.doubleValue.formatted(.number.precision(.fractionLength(0...1))) + " °C"
        case HMCharacteristicTypeCurrentRelativeHumidity: return "\(Int(value.doubleValue.rounded())) %"
        case HMCharacteristicTypeMotionDetected: return value.boolValue ? "Erkannt" : "Keine"
        case HMCharacteristicTypeOccupancyDetected: return value.boolValue ? "Jemand da" : "Niemand"
        case HMCharacteristicTypeContactState: return value.intValue == 0 ? "Geschlossen" : "Offen"
        default: return nil
        }
    }

    // MARK: State

    var toggle: HomeControl? { controls.first { $0.style == .toggle } }
    var on: Bool { toggle?.on ?? false }
    /// One short line under the name.
    var status: String {
        if !reachable { return "Nicht erreichbar" }
        for control in controls {
            switch control.style {
            case .lock: return control.value.map { $0 == 1 ? "Verriegelt" : "Entriegelt" } ?? "–"
            case .door: return control.value.map { $0 == 1 ? "Geschlossen" : "Offen" } ?? "–"
            case .alarm: return control.value.map { Self.alarms[Int($0)] ?? "–" } ?? "–"
            default: continue
            }
        }
        if let toggle { if toggle.value == nil { return "–" }; if toggle.on, let level = controls.first(where: { $0.style == .percent && $0.label != "Öffnung" })?.value { return "\(Int(level)) %" }; return toggle.on ? "An" : "Aus" }
        if let degrees = controls.first(where: { $0.style == .degrees })?.value { return degrees.formatted(.number.precision(.fractionLength(0...1))) + " °C" }
        if let open = controls.first(where: { $0.style == .percent })?.value { return open < 1 ? "Geschlossen" : "\(Int(open)) % offen" }
        return controls.first { $0.words != nil }?.words ?? (camera ? "Kamera" : "–")
    }
    static let alarms = [0: "Zu Hause", 1: "Abwesend", 2: "Nacht", 3: "Aus"]
    /// Bridges and the like have nothing to show.
    var useful: Bool { camera || !controls.isEmpty }
    /// The smaller, the further up.
    var rank: Int {
        if camera { return 0 }; if !reachable { return 9 }
        if toggle?.writable == true { return on ? 1 : 2 }
        if controls.contains(where: { $0.writable && $0.style != .reading }) { return 3 }
        return 5
    }

    /// Values are only followed while somebody looks at them.
    func follow() {
        watchers += 1; guard watchers == 1 else { return }
        guard let accessory else { return }
        accessory.delegate = self; reachable = accessory.isReachable; take()
        for item in found.values where item.properties.contains(HMCharacteristicPropertySupportsEventNotification) { item.enableNotification(true) { _ in } }
        refresh()
    }
    func unfollow() {
        watchers = max(0, watchers - 1); guard watchers == 0, accessory != nil else { return }
        for item in found.values where item.isNotificationEnabled { item.enableNotification(false) { _ in } }
    }
    func refresh() {
        guard let accessory else { return }
        reachable = accessory.isReachable; problem = nil
        guard reachable else { return }
        for item in found.values where item.properties.contains(HMCharacteristicPropertyReadable) {
            item.readValue { issue in Task { @MainActor in if let issue { self.problem = HomeWords.friendly(issue) }; self.take() } }
        }
    }
    private func take() {
        for index in controls.indices {
            guard let item = found[controls[index].id] else { continue }
            controls[index].value = (item.value as? NSNumber)?.doubleValue; controls[index].words = Self.words(item)
        }
    }
    /// Every change goes through here, so the permission is asked at the very moment of doing, not when the page was drawn.
    func set(_ control: HomeControl, _ value: Double) {
        guard HomeShareCenter.shared.may(self) else { problem = HomeShareCenter.shared.refusal(self); return }
        guard let index = controls.firstIndex(where: { $0.id == control.id }), controls[index].writable, !busy.contains(control.id) else { return }
        let before = controls[index].value; controls[index].value = value; problem = nil; Haptics.selection()
        guard let item = found[control.id] else { return }
        busy.insert(control.id)
        let format = item.metadata?.format
        let raw: Any
        if format == HMCharacteristicMetadataFormatBool { raw = value > 0 } else if format == HMCharacteristicMetadataFormatFloat { raw = value } else { raw = Int(value.rounded()) }
        let wait = Task { try? await Task.sleep(for: .seconds(12)); guard !Task.isCancelled, busy.contains(control.id) else { return }; busy.remove(control.id); take(); problem = "\(name) antwortet gerade nicht. Versuch es gleich noch einmal." }
        item.writeValue(raw) { issue in Task { @MainActor in
            wait.cancel(); self.busy.remove(control.id)
            if let issue { self.problem = HomeWords.friendly(issue); if let index = self.controls.firstIndex(where: { $0.id == control.id }) { self.controls[index].value = before } } else { self.take() }
        } }
    }
    func flip() { if let toggle { set(toggle, toggle.on ? 0 : 1) } }

    nonisolated func accessoryDidUpdateReachability(_ accessory: HMAccessory) { Task { @MainActor in self.reachable = self.accessory?.isReachable ?? false; if self.reachable { self.refresh() } } }
    nonisolated func accessory(_ accessory: HMAccessory, service: HMService, didUpdateValueFor characteristic: HMCharacteristic) { Task { @MainActor in self.take() } }
    nonisolated func accessoryDidUpdateName(_ accessory: HMAccessory) { Task { @MainActor in HomeKitDashboard.shared.changed() } }
    nonisolated func accessoryDidUpdateServices(_ accessory: HMAccessory) { Task { @MainActor in HomeKitDashboard.shared.changed() } }
}

/// What went wrong, in words for two and not for engineers.
enum HomeWords {
    static func friendly(_ error: Error) -> String {
        switch (error as? HMError)?.code {
        case .accessoryNotReachable, .accessoryPoweredOff, .communicationFailure, .operationTimedOut: "Das Gerät ist gerade nicht erreichbar. Vielleicht ist es aus oder ohne WLAN."
        case .accessoryIsBusy, .operationInProgress, .accessoryOutOfResources, .maximumObjectLimitReached: "Das Gerät ist gerade beschäftigt. Versuch es gleich noch einmal."
        case .insufficientPrivileges, .homeAccessNotAuthorized, .accessDenied: "Apple Home erlaubt das hier nicht. Prüft die Rechte in der Home-App."
        case .networkUnavailable: "Gerade ist kein Internet da."
        case .notSignedIntoiCloud, .keychainSyncNotEnabled: "Apple Home braucht iCloud und den Schlüsselbund auf diesem iPhone."
        default: "Das hat gerade nicht geklappt. Versuch es gleich noch einmal."
        }
    }
}
