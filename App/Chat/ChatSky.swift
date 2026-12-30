import SwiftUI

/// Where sun and moon stand right now, worked out from date, time and place. Nothing is asked from the internet.
struct SkyMoment: Equatable {
    enum Phase: Equatable { case night, dawn, day, dusk }
    var phase: Phase
    /// 0 when it rises on the left, 1 when it sets on the right.
    var way: Double
    var moon: String

    static func at(_ date: Date, latitude: Double = 51, longitude: Double = 10) -> SkyMoment {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        let day = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1), parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60, rad = Double.pi / 180
        let tilt = -23.44 * cos(2 * .pi / 365 * (day + 10)) * rad, place = min(64, max(-64, latitude)) * rad
        let b = 2 * .pi * (day - 81) / 364, drift = (9.87 * sin(2 * b) - 7.53 * cos(b) - 1.5 * sin(b)) / 60
        func turn(_ value: Double) -> Double { let rest = value.truncatingRemainder(dividingBy: 24); return rest < 0 ? rest + 24 : rest }
        let noon = 12 - longitude / 15 - drift, half = acos(min(1, max(-1, -tan(place) * tan(tilt)))) / rad / 15
        let sinceNoon = turn(hour - noon + 12) - 12, angle = sinceNoon * 15 * rad
        let height = asin(sin(place) * sin(tilt) + cos(place) * cos(tilt) * cos(angle)) / rad
        let phase: Phase = height > 8 ? .day : height > -5 ? (sinceNoon < 0 ? .dawn : .dusk) : .night
        let way = phase == .night ? turn(sinceNoon - half) / max(1, 24 - 2 * half) : (sinceNoon + half) / max(1, 2 * half)
        // The moon needs 29.53 days from new moon to new moon.
        let age = (date.timeIntervalSince1970 - 947_182_440) / 86400 / 29.530588, part = age - age.rounded(.down)
        let moons = ["new.moon", "waxing.crescent", "first.quarter", "waxing.gibbous", "full.moon", "waning.gibbous", "last.quarter", "waning.crescent"]
        let name = moons[Int((part * 8).rounded()) % 8]
        return SkyMoment(phase: phase, way: min(1, max(0, way)), moon: name == "new.moon" ? "waxing.crescent" : name)
    }
}

/// A small sky behind the profile picture: the sun wanders over it, clouds pass by day, moon and stars come at night.
struct SkyHalo: View {
    static let key = "rjlove.header-sky"
    var size: CGFloat = 52
    /// Something said lies on the right of the picture: sun and moon then stay where they can be seen.
    var crowded = false
    @AppStorage(SkyHalo.key) private var on = true
    @Environment(AppState.self) private var app
    @Environment(\.resting) private var resting
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        if on {
            TimelineView(.periodic(from: .now, by: 120)) { line in
                SkyLayers(moment: moment(line.date), dark: scheme == .dark, moving: !calm && !resting, scale: size / 52, reach: crowded ? 0.6 : 1)
            }.frame(width: size * 3.5, height: size * 2).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
    private func moment(_ date: Date) -> SkyMoment {
        #if DEBUG
        if let given = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--sky=") }), let hour = Double(given.dropFirst(6)) { return .at(Calendar.current.startOfDay(for: date).addingTimeInterval(hour * 3600)) }
        #endif
        guard let here = LocationService.shared.lastLocation?.coordinate else { return .at(date) }
        return .at(date, latitude: here.latitude, longitude: here.longitude)
    }
}

/// Core Animation moves everything here. The app itself has nothing to do meanwhile.
private struct SkyLayers: UIViewRepresentable {
    let moment: SkyMoment
    let dark: Bool
    let moving: Bool
    let scale: CGFloat
    let reach: Double
    func makeUIView(context: Context) -> Sky { Sky() }
    func updateUIView(_ view: Sky, context: Context) { var moment = moment; moment.way *= reach; view.show(moment, dark: dark, moving: moving, scale: scale) }

    final class Sky: UIView {
        private struct Look: Equatable { var moment: SkyMoment, dark: Bool, moving: Bool, scale: CGFloat, size: CGSize }
        private var wanted: (SkyMoment, Bool, Bool, CGFloat)?
        private var shown: Look?
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { nil }
        func show(_ moment: SkyMoment, dark: Bool, moving: Bool, scale: CGFloat) { wanted = (moment, dark, moving, scale); setNeedsLayout() }
        override func layoutSubviews() { super.layoutSubviews(); draw() }
        override func didMoveToWindow() { super.didMoveToWindow(); shown = nil; setNeedsLayout() }
        private func draw() {
            guard let (moment, dark, moving, scale) = wanted, window != nil, bounds.width > 0 else { return }
            let look = Look(moment: moment, dark: dark, moving: moving, scale: scale, size: bounds.size); guard look != shown else { return }; shown = look
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            let middle = CGPoint(x: bounds.midX, y: bounds.midY)
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: middle.x + x * scale, y: middle.y + y * scale) }
            func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> UIColor { UIColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: alpha) }
            // The light around the picture.
            let light: (UInt32, UInt32) = switch moment.phase { case .day: (0x7CC4FF, 0xBFE3FF); case .dawn: (0xFFB36B, 0xFF9EB5); case .dusk: (0xFF8A5C, 0xB77BFF); case .night: (0x5B62E8, 0x8E6BFF) }
            let glow = CAGradientLayer(); glow.type = .radial; glow.frame = bounds; glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
            glow.colors = [color(light.0, dark ? 0.5 : 0.42).cgColor, color(light.1, dark ? 0.2 : 0.18).cgColor, color(light.1, 0).cgColor]; glow.locations = [0.2, 0.55, 1]
            layer.addSublayer(glow); if moving { pulse(glow, 0.72, 1, 5) }
            // Sun or moon on their way over the picture.
            let turn = Double.pi * (1 - moment.way), orbit = at(43 * cos(turn), 6 - 34 * sin(turn))
            if moment.phase == .night {
                for (index, star) in [(-66, 2, 9), (-52, -17, 7), (-38, -29, 5), (-78, -12, 5), (-60, 21, 5), (52, -21, 6), (66, -4, 8), (76, -19, 5), (62, 19, 5)].enumerated() {
                    let one = symbol(index % 3 == 1 ? "star.fill" : "sparkle", CGFloat(star.2) * scale, dark ? color(0xFFF3C9) : color(0xE0A93A)); one.position = at(CGFloat(star.0), CGFloat(star.1)); layer.addSublayer(one)
                    if moving { pulse(one, 0.25, 1, 1.6 + Double(index % 4) * 0.55, begin: Double(index) * 0.37, grow: 0.7) }
                }
                let moon = symbol("moonphase." + moment.moon, 19 * scale, dark ? color(0xFFF1C4) : color(0x6C63D9)); moon.position = orbit; moon.shadowColor = color(0xFFE9A8).cgColor; moon.shadowOpacity = dark ? 0.8 : 0.3; moon.shadowRadius = 6; moon.shadowOffset = .zero
                layer.addSublayer(moon)
            } else {
                let low = moment.phase != .day
                let sun = CALayer(); sun.bounds = CGRect(x: 0, y: 0, width: 34 * scale, height: 34 * scale); sun.position = orbit
                let rays = symbol("sun.max.fill", 27 * scale, low ? color(0xFF8B3D) : color(0xFFB91F)); rays.position = CGPoint(x: sun.bounds.midX, y: sun.bounds.midY); rays.shadowColor = color(low ? 0xFF7A3D : 0xFFC94A).cgColor; rays.shadowOpacity = 0.7; rays.shadowRadius = 7; rays.shadowOffset = .zero
                sun.addSublayer(rays); layer.addSublayer(sun)
                if moving { let spin = CABasicAnimation(keyPath: "transform.rotation.z"); spin.fromValue = 0; spin.toValue = 2 * Double.pi; spin.duration = 60; spin.repeatCount = .infinity; rays.add(spin, forKey: "spin") }
                let tint = low ? (moment.phase == .dawn ? color(0xFFC2A8) : color(0xE3A5C8)) : dark ? color(0xAFC6DD) : color(0xA9D2F5)
                for (index, cloud) in [(-60, 4, 23), (-45, -19, 14), (61, -13, 17)].enumerated() {
                    let one = symbol("cloud.fill", CGFloat(cloud.2) * scale, tint); one.opacity = 0.9; one.position = at(CGFloat(cloud.0), CGFloat(cloud.1)); layer.addSublayer(one)
                    if moving { let drift = CABasicAnimation(keyPath: "transform.translation.x"); drift.fromValue = -5 * scale; drift.toValue = 6 * scale; drift.duration = 7 + Double(index) * 2.5; drift.autoreverses = true; drift.repeatCount = .infinity; drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); drift.timeOffset = Double(index) * 3; one.add(drift, forKey: "drift") }
                }
            }
        }
        private func pulse(_ layer: CALayer, _ low: Float, _ high: Float, _ seconds: Double, begin: Double = 0, grow: Double? = nil) {
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = low; fade.toValue = high
            let size = CABasicAnimation(keyPath: "transform.scale"); size.fromValue = grow ?? 1; size.toValue = 1
            let both = CAAnimationGroup(); both.animations = [fade, size]; both.duration = seconds; both.autoreverses = true; both.repeatCount = .infinity; both.timeOffset = begin; both.isRemovedOnCompletion = false; both.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(both, forKey: "pulse")
        }
        private func symbol(_ name: String, _ points: CGFloat, _ color: UIColor) -> CALayer {
            let one = CALayer(), image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: points, weight: .semibold))?.withTintColor(color, renderingMode: .alwaysOriginal)
            // Drawn once into a picture; a symbol alone brings no color with it.
            let size = image?.size ?? .zero, picture = size.width > 0 ? UIGraphicsImageRenderer(size: size).image { _ in image?.draw(in: CGRect(origin: .zero, size: size)) } : nil
            one.contents = picture?.cgImage; one.contentsScale = picture?.scale ?? 3; one.bounds = CGRect(origin: .zero, size: size)
            return one
        }
    }
}
