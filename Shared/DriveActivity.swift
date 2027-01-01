import ActivityKit
import Foundation

/// The own ride on the lock screen. The server begins it when the iPhone is in the pocket, RJ Love keeps it fresh.
struct DriveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var vehicle: String
        var line: String?
        var destination: String?
        var nextStop: String?
        var platform: String?
        var delay: Int?
        var standing: Bool?
        var distance: Double?
        var speed: Double?
        var arrived: String?
        var paused: Bool?
        enum CodingKeys: String, CodingKey { case vehicle, line, destination, platform, delay, standing, speed, arrived, paused; case nextStop = "next_stop", distance = "distance_m" }
        init(_ ride: PresencePayload.Ride) {
            vehicle = ride.vehicle ?? "unknown"; line = ride.line; destination = ride.destination; nextStop = ride.nextStop; platform = ride.platform; delay = ride.delay
            standing = ride.standing; distance = ride.distance; speed = ride.speed; arrived = ride.arrived; paused = ride.paused
        }
        var ride: PresencePayload.Ride {
            var value = PresencePayload.Ride(); value.vehicle = vehicle; value.line = line; value.destination = destination; value.nextStop = nextStop; value.platform = platform; value.delay = delay
            value.standing = standing; value.distance = distance; value.speed = speed; value.arrived = arrived; value.paused = paused; return value
        }
    }
    var tripID: String
    var since: Date
}
