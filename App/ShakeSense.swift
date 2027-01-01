import CoreMotion
import Foundation

/// A short feel at the acceleration sensor, also in the background while positions arrive. Every rolling car shakes the iPhone a little, a table does not.
@MainActor final class ShakeSense {
    static let shared = ShakeSense()
    private let manager = CMMotionManager()
    private var values: [Double] = [], asked = Date.distantPast, quietAt = Date.distantPast
    /// It lay motionless a moment ago. That alone never rules out a drive, it only asks for more proof.
    var still: Bool { Date.now.timeIntervalSince(quietAt) < 45 }

    func feel() {
        guard manager.isAccelerometerAvailable, !manager.isAccelerometerActive, Date.now.timeIntervalSince(asked) > 25 else { return }
        asked = .now; values = []
        manager.accelerometerUpdateInterval = 1 / 25
        manager.startAccelerometerUpdates(to: .main) { data, _ in
            guard let a = data?.acceleration else { return }
            MainActor.assumeIsolated { ShakeSense.shared.take((a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()) }
        }
    }
    private func take(_ value: Double) {
        values.append(value)
        guard values.count >= 125 else { return }
        manager.stopAccelerometerUpdates()
        quietAt = Self.spread(values) < 0.004 ? .now : .distantPast
    }
    static func spread(_ values: [Double]) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
    }
}
