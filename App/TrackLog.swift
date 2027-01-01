import CoreLocation
import Foundation

/// Positions on their way to the shared timeline. They wait here while there is no connection, and survive a restart.
@MainActor final class TrackLog {
    static let shared = TrackLog()
    struct Point: Codable, Equatable {
        let latitude: Double, longitude: Double, horizontal_accuracy: Double
        let speed: Double?, location_timestamp: String, motion: String?
    }
    private(set) var points: [Point] = []
    private var last: CLLocation?
    private var lastSaved = Date.distantPast
    private let file: URL
    static let limit = 3000

    init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("track-log.json")
        points = (try? Data(contentsOf: self.file)).flatMap { try? JSONDecoder().decode([Point].self, from: $0) } ?? []
    }
    /// Keeps what tells something new: a few meters on the road, one sign of life every few minutes at rest.
    func add(_ location: CLLocation, motion: String) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 1500, abs(location.timestamp.timeIntervalSinceNow) < 86_400 else { return }
        if let last {
            let seconds = location.timestamp.timeIntervalSince(last.timestamp), meters = location.distance(from: last)
            guard seconds >= 2 else { return }
            let interesting = meters >= max(15, min(60, location.horizontalAccuracy * 0.6)) || seconds >= 120
            guard interesting || location.horizontalAccuracy < last.horizontalAccuracy * 0.5 else { return }
        }
        last = location
        points.append(Point(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, horizontal_accuracy: location.horizontalAccuracy,
                            speed: location.speed < 0 ? nil : location.speed <= 2 ? location.speed : DriveProof.trusted(location), location_timestamp: location.timestamp.rjISO8601, motion: motion == "Unbekannt" ? nil : motion))
        if points.count > Self.limit { thin() }
        if Date.now.timeIntervalSince(lastSaved) > 45 { save() }
    }
    /// Without a connection for very long the older half becomes coarser instead of being lost.
    private func thin() {
        let half = points.count / 2
        points = points.prefix(half).enumerated().filter { $0.offset % 2 == 0 }.map(\.element) + points.suffix(points.count - half)
    }
    func batch() -> [Point] { Array(points.prefix(400)) }
    func sent(_ batch: [Point]) {
        guard !batch.isEmpty, points.starts(with: batch) else { return }
        points.removeFirst(batch.count); save()
    }
    func clear() { points = []; last = nil; save() }
    func save() {
        lastSaved = .now
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(points) { try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    static func json(_ batch: [Point]) -> Any? { (try? JSONEncoder().encode(batch)).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
}
