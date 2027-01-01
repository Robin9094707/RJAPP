import ActivityKit
import SwiftUI
import WidgetKit

/// The own ride on the lock screen and in the Dynamic Island.
struct DriveLiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DriveActivityAttributes.self) { context in
            DriveLiveCard(ride: context.state.ride, since: context.attributes.since, stale: context.isStale)
                .activityBackgroundTint(.black.opacity(0.82)).activitySystemActionForegroundColor(.white).widgetURL(DriveLiveCard.link(context.attributes.tripID))
        } dynamicIsland: { context in
            let ride = context.state.ride, tint = DriveLiveCard.tint(ride)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label { Text(ride.ownTitle).lineLimit(1) } icon: { Image(systemName: ride.symbol) }.font(.headline).foregroundStyle(tint) }
                DynamicIslandExpandedRegion(.trailing) { DriveClock(ride: ride, since: context.attributes.since).font(.headline).foregroundStyle(.white) }
                DynamicIslandExpandedRegion(.bottom) { VStack(alignment: .leading, spacing: 9) { DriveRoad(ride: ride, tint: tint); DriveFacts(ride: ride) }.padding(.top, 4) }
            } compactLeading: { Image(systemName: ride.arrived == nil ? ride.symbol : "heart.fill").foregroundStyle(tint) }
              compactTrailing: { if let far = ride.kilometers { Text(far).font(.caption.bold().monospacedDigit()).foregroundStyle(tint) } else { Image(systemName: "heart.fill").foregroundStyle(.pink) } }
              minimal: { Image(systemName: ride.arrived == nil ? ride.symbol : "heart.fill").foregroundStyle(tint) }
              .widgetURL(DriveLiveCard.link(context.attributes.tripID)).keylineTint(tint)
        }
    }
}

private struct DriveLiveCard: View {
    let ride: PresencePayload.Ride
    let since: Date
    let stale: Bool
    static func link(_ trip: String) -> URL? { URL(string: "rjlove://timeline?trip=" + trip) }
    static func tint(_ ride: PresencePayload.Ride) -> Color { ride.arrived != nil ? .pink : ride.paused == true ? .gray : ride.standing == true ? .orange : ride.vehicle == "bus" ? .teal : ride.vehicle == "tram" ? .mint : ride.vehicle == "train" ? .indigo : .cyan }
    private var second: String { ride.paused == true ? "Tippe hier, dann geht sie weiter" : stale ? "Wartet auf den nächsten Stand" : ride.arrived != nil ? "Dein Lieblingsmensch weiß Bescheid" : ride.way ?? (ride.standing == true ? "Steht gerade" : "In Gedanken fahrt ihr zu zweit") }
    var body: some View {
        let tint = Self.tint(ride)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: ride.arrived == nil ? ride.symbol : "checkmark").font(.title3.bold()).foregroundStyle(tint).frame(width: 42, height: 42).background(tint.opacity(0.2), in: Circle())
                VStack(alignment: .leading, spacing: 2) { Text(ride.ownTitle).font(.headline).lineLimit(1); Text(second).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                Spacer(minLength: 6)
                DriveClock(ride: ride, since: since).font(.title3.bold()).foregroundStyle(.white)
            }
            DriveRoad(ride: ride, tint: tint)
            DriveFacts(ride: ride)
        }.padding(16).foregroundStyle(.white)
    }
}
private struct DriveClock: View {
    let ride: PresencePayload.Ride
    let since: Date
    private var end: Date? { ride.arrived.flatMap { try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0) } }
    var body: some View {
        if let end { Text("\(max(1, Int(end.timeIntervalSince(since) / 60))) Min.").monospacedDigit() }
        else { Text(timerInterval: since...since.addingTimeInterval(8 * 3600), countsDown: false).monospacedDigit().multilineTextAlignment(.trailing).frame(maxWidth: 78, alignment: .trailing) }
    }
}
/// A little road that ends at a heart. The car moves on with every kilometre, faster in the beginning.
private struct DriveRoad: View {
    let ride: PresencePayload.Ride
    let tint: Color
    private var share: Double { ride.arrived != nil ? 1 : 0.08 + 0.78 * (1 - exp(-(ride.distance ?? 0) / 12_000)) }
    var body: some View {
        GeometryReader { area in
            let end = area.size.width - 24, x = 11 + (end - 22) * share
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14)).frame(width: end, height: 8)
                Capsule().fill(LinearGradient(colors: [tint.opacity(0.35), tint], startPoint: .leading, endPoint: .trailing)).frame(width: max(8, x), height: 8)
                Image(systemName: "heart.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.pink).offset(x: end + 6)
                if ride.arrived == nil { Image(systemName: ride.symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.black).frame(width: 22, height: 22).background(tint, in: Circle()).offset(x: x - 11) }
            }.frame(maxHeight: .infinity)
        }.frame(height: 22).accessibilityHidden(true)
    }
}
private struct DriveFacts: View {
    let ride: PresencePayload.Ride
    var body: some View {
        HStack(spacing: 14) {
            if let far = ride.kilometers { Label(far, systemImage: "road.lanes") }
            if let pace = ride.pace { Label(pace, systemImage: "gauge.with.dots.needle.50percent") } else if ride.arrived == nil, ride.standing == true { Label("steht", systemImage: "pause.circle") }
            if let platform = ride.platform { Label((ride.vehicle == "train" ? "Gleis " : "Steig ") + platform, systemImage: "signpost.right") }
            if let late = ride.late { Label(late, systemImage: "clock.badge.exclamationmark").foregroundStyle(.orange) }
            Spacer(minLength: 0)
        }.font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
    }
}
