import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Makes sure a voice on the radio can be heard although the media volume was left low.
/// Two steps: the system volume is raised while the voice plays, and what is missing is added digitally.
@MainActor @Observable final class RadioVolume {
    static let shared = RadioVolume()
    /// The loudness this iPhone aims for while somebody speaks, 0...1.
    var target: Double { didSet { UserDefaults.standard.set(target, forKey: "rjlove.radio-volume") } }
    var automatic: Bool { didSet { UserDefaults.standard.set(automatic, forKey: "rjlove.radio-volume-auto") } }
    /// The other person may turn this iPhone's radio up or down.
    var partnerMayChange: Bool { didSet { UserDefaults.standard.set(partnerMayChange, forKey: "rjlove.radio-volume-partner") } }
    @ObservationIgnored private var before: Float?
    @ObservationIgnored private var raisedTo: Float?
    @ObservationIgnored private let view: MPVolumeView = {
        let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 100, height: 40))
        view.alpha = 0.01; view.isUserInteractionEnabled = false; view.accessibilityElementsHidden = true
        return view
    }()

    private init() {
        let store = UserDefaults.standard
        target = store.object(forKey: "rjlove.radio-volume") as? Double ?? 0.8
        automatic = store.object(forKey: "rjlove.radio-volume-auto") as? Bool ?? true
        partnerMayChange = store.object(forKey: "rjlove.radio-volume-partner") as? Bool ?? true
    }
    var current: Double { Double(AVAudioSession.sharedInstance().outputVolume) }

    /// A wish from the other iPhone, delivered with the voice itself.
    func adopt(_ level: Double?) {
        guard let level, partnerMayChange, (0.1...1).contains(level) else { return }
        if abs(level - target) > 0.005 { target = level }
    }

    /// Headphones sit directly on the ear: they are never raised, neither by iOS nor digitally.
    private var speaker: Bool { AVAudioSession.sharedInstance().currentRoute.outputs.contains { [.builtInSpeaker, .carAudio, .airPlay].contains($0.portType) } }

    /// Call after iOS released the sound. Returns the decibels to add digitally.
    func raise() -> Float {
        guard automatic, speaker else { return 0 }
        let now = AVAudioSession.sharedInstance().outputVolume, wish = Float(target)
        guard now < wish - 0.03 else { return 0 }
        attach()
        if let slider = view.subviews.compactMap({ $0 as? UISlider }).first {
            if before == nil { before = now }
            raisedTo = wish
            slider.setValue(wish, animated: false); slider.sendActions(for: .valueChanged); slider.sendActions(for: .touchUpInside)
        }
        return missing(now, wish)
    }
    /// The digital part again, once it is known whether iOS accepted the change.
    func boost() -> Float { automatic && speaker ? missing(AVAudioSession.sharedInstance().outputVolume, Float(target)) : 0 }
    private func missing(_ now: Float, _ wish: Float) -> Float { now >= wish - 0.03 ? 0 : min(20, 20 * log10(wish / max(0.05, now))) }

    /// Puts the volume back, unless somebody used the buttons meanwhile.
    func restore() {
        defer { before = nil; raisedTo = nil }
        guard let before, let raisedTo, abs(AVAudioSession.sharedInstance().outputVolume - raisedTo) < 0.05,
              let slider = view.subviews.compactMap({ $0 as? UISlider }).first else { return }
        slider.setValue(before, animated: false); slider.sendActions(for: .valueChanged); slider.sendActions(for: .touchUpInside)
    }
    /// The hidden control only works inside a window.
    func attach() {
        guard view.window == nil else { return }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        (windows.first(where: \.isKeyWindow) ?? windows.first)?.addSubview(view)
    }
}
