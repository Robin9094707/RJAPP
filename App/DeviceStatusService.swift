import CoreMotion
import CoreTelephony
import Foundation
import Network
import NetworkExtension
import UIKit

@MainActor
final class DeviceStatusService: ObservableObject {
    static let shared = DeviceStatusService()

    @Published private(set) var batteryLevel: Int?
    @Published private(set) var batteryState = "unknown"
    @Published private(set) var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var networkType = "offline"
    @Published private(set) var networkDetail: String?
    /// How good Wi-Fi or mobile reception is. iOS keeps the real bars to itself.
    @Published private(set) var reception: Reception?
    private let telephony = CTTelephonyNetworkInfo()
    @Published private(set) var wifiName: String?
    @Published private(set) var motion = "Unbekannt"
    @Published private(set) var motionAuthorization = CMMotionActivityManager.authorizationStatus()

    @Published private(set) var motionConfidence:String?
    @Published private(set) var motionUpdatedAt:Date?

    var onMeaningfulChange: (() -> Void)?

    private let pathMonitor = NWPathMonitor()
    private let motionManager = CMMotionActivityManager()
    private var started = false
    private var receptionTask: Task<Void, Never>?
    private var receptionSent = Date.distantPast
    private var receptionSaid: Reception?

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBattery()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(batteryChanged),
            name: UIDevice.batteryLevelDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(batteryChanged),
            name: UIDevice.batteryStateDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(powerChanged),
            name: .NSProcessInfoPowerStateDidChange,
            object: nil
        )
        _ = Warmth.now  // iOS only reports changes after somebody has asked once
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: ProcessInfo.thermalStateDidChangeNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(radioTechnologyChanged), name: .CTServiceRadioAccessTechnologyDidChange, object: nil)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let type: String
            if path.status != .satisfied { type = "offline" }
            else if path.usesInterfaceType(.wifi) { type = "wifi" }
            else if path.usesInterfaceType(.cellular) { type = "cellular" }
            else if path.usesInterfaceType(.wiredEthernet) { type = "ethernet" }
            else { type = "other" }
            let reception = Reception(path)
            Task { @MainActor in
                guard let self else { return }
                let detail = type == "cellular" ? self.mobileGeneration : nil
                let changed = self.networkType != type || self.networkDetail != detail
                self.networkType = type; self.networkDetail = detail
                if type == "wifi" { self.refreshWiFiName() } else { self.wifiName = nil }
                let better = self.reception != reception
                if better { self.reception = reception; if UIApplication.shared.applicationState == .active { self.receptionSaid = reception } }
                if changed || better && UIApplication.shared.applicationState == .active { self.receptionTask?.cancel(); self.receptionTask = nil; self.receptionSent = .now; self.onMeaningfulChange?() }
                else if better { self.tellReception() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "de.rj.love.network"))
        if motionAuthorization == .authorized { startMotionUpdates() }
    }

    /// In the background the bars go up and down all the time. What lasts a moment is told, at most once a minute.
    private func tellReception() {
        guard receptionTask == nil else { return }
        let before = receptionSaid, wait = max(6, 60 - Date.now.timeIntervalSince(receptionSent))
        receptionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            receptionTask = nil
            guard reception != before || before == nil else { return }
            receptionSent = .now; receptionSaid = reception; onMeaningfulChange?()
        }
    }

    /// Mobile generation of the SIM that carries data.
    private var mobileGeneration: String? {
        let technologies = telephony.serviceCurrentRadioAccessTechnology
        let value = telephony.dataServiceIdentifier.flatMap { technologies?[$0] } ?? technologies?.values.first
        switch value {
        case CTRadioAccessTechnologyNR, CTRadioAccessTechnologyNRNSA: return "5G"
        case CTRadioAccessTechnologyLTE: return "4G"
        case CTRadioAccessTechnologyGPRS, CTRadioAccessTechnologyEdge: return "2G"
        case .some: return "3G"
        case nil: return nil
        }
    }
    @objc private func radioTechnologyChanged() {
        Task { @MainActor in
            guard self.networkType == "cellular", self.networkDetail != self.mobileGeneration else { return }
            self.networkDetail = self.mobileGeneration; self.onMeaningfulChange?()
        }
    }

    @objc private func batteryChanged() {
        let previousLevel = batteryLevel
        let previousState = batteryState
        refreshBattery()
        if previousLevel != batteryLevel || previousState != batteryState {
            onMeaningfulChange?()
        }
    }

    /// iOS posts this on any thread.
    @objc nonisolated private func powerChanged() {
        Task { @MainActor in
            self.lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            self.onMeaningfulChange?()
        }
    }

    private func refreshBattery() {
        let raw = UIDevice.current.batteryLevel
        batteryLevel = raw < 0 ? nil : Int((raw * 100).rounded())
        switch UIDevice.current.batteryState {
        case .charging: batteryState = "charging"
        case .full: batteryState = "full"
        case .unplugged: batteryState = "unplugged"
        case .unknown: batteryState = "unknown"
        @unknown default: batteryState = "unknown"
        }
        BatteryLog.shared.add(level: batteryLevel, state: batteryState)
    }

    private func refreshWiFiName() {
        NEHotspotNetwork.fetchCurrent { [weak self] network in
            Task { @MainActor in
                self?.wifiName = network?.ssid
            }
        }
    }

    func requestMotionAccess() async {
        guard CMMotionActivityManager.isActivityAvailable() else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            motionManager.queryActivityStarting(from: .now.addingTimeInterval(-60), to: .now, to: .main) { _, _ in
                continuation.resume()
            }
        }
        motionAuthorization = CMMotionActivityManager.authorizationStatus()
        if motionAuthorization == .authorized {startMotionUpdates()}
    }

    /// Steps have proven that somebody got out.
    func settle(_ name: String) { guard motion != name else { return }; motion = name; LocationService.shared.updateActivity(name); onMeaningfulChange?() }

    func startMotionUpdates() {
        guard CMMotionActivityManager.isActivityAvailable(),CMMotionActivityManager.authorizationStatus() == .authorized else { return }
        motionManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            Task { @MainActor in
                guard let self else { return }
                self.motionAuthorization = CMMotionActivityManager.authorizationStatus()
                var next: String
                if activity.automotive { next = "Auto" }
                else if activity.cycling { next = "Fahrrad" }
                else if activity.running { next = "Laufen" }
                else if activity.walking { next = "Zu Fuß" }
                else if activity.stationary { next = "Stationär" }
                else { next = "Unbekannt" }
                next = RideSense.shared.motion(activity, named: next)
                RunSense.shared.motion(next)
                let confidence=activity.confidence == .high ? "hoch":activity.confidence == .medium ? "mittel":"niedrig"
                self.motionUpdatedAt=activity.startDate
                if next != self.motion || confidence != self.motionConfidence {
                    self.motionConfidence=confidence
                    self.motion = next
                    LocationService.shared.updateActivity(next)
                    self.onMeaningfulChange?()
                }
            }
        }
    }
}
