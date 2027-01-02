import AppIntents
import SwiftUI
import WidgetKit

/// How old the shown state is, with the button that asks for a new one.
struct WidgetStand: View {
    static let old: TimeInterval = 3600
    let date: Date?, now: Date
    var tint: Color = .primary
    private var stale: Bool { date.map { now.timeIntervalSince($0) > Self.old } ?? true }
    /// Asked, but nothing newer came back.
    private var silent: Bool { LoveWidgetLink.asked(at: now).map { asked in date.map { $0 < asked.addingTimeInterval(-5) } ?? true } ?? false }
    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if silent { Text("Keine Antwort").font(.caption2.weight(.semibold)).foregroundStyle(.orange) }
                if let date {
                    if stale { Label { Text(words(date)) } icon: { Image(systemName: "clock.badge.exclamationmark") }.labelStyle(.titleAndIcon).foregroundStyle(.orange) }
                    else { Text("Stand \(date, style: .time)").foregroundStyle(tint.opacity(0.75)) }
                } else { Text("Noch kein Stand").foregroundStyle(tint.opacity(0.75)) }
            }.font(.caption2).lineLimit(1).minimumScaleFactor(0.75).invalidatableContent()
            Spacer(minLength: 0)
            Button(intent: RefreshStatusIntent()) {
                Image(systemName: "arrow.clockwise").font(.caption.weight(.bold)).foregroundStyle(tint).frame(width: 30, height: 30).background(tint.opacity(0.14), in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("Stand aktualisieren")
        }
    }
    private func words(_ date: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? "Stand " + date.formatted(date: .omitted, time: .shortened) : "Stand " + date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }
}
extension WidgetSnapshot {
    /// The newer of both wins: what the app stored last, or what the widget just read by itself.
    func taking(_ feed: LoveWidgetFeed?) -> WidgetSnapshot {
        guard let feed, let fresh = feed.updatedAt?.rjDate else { return self }
        var value = self
        if fresh >= partnerLastSeen?.rjDate ?? .distantPast {
            value.partnerName = feed.partnerName; value.partnerLastSeen = feed.updatedAt
            value.partnerBattery = feed.batteryLevel ?? partnerBattery; value.partnerBatteryState = feed.batteryState ?? partnerBatteryState
            value.partnerNetwork = feed.network ?? partnerNetwork; value.partnerMotion = feed.motion ?? partnerMotion
            value.partnerSteps = feed.steps ?? partnerSteps
        }
        if let sharing = feed.locationSharing { value.locationSharing = sharing }
        if let place = feed.locationAt?.rjDate, place >= locationUpdatedAt?.rjDate ?? .distantPast {
            value.locationUpdatedAt = feed.locationAt
            if let distance = feed.distance { value.distanceMeters = distance; value.distanceValidUntil = feed.distanceUntil }
        }
        return value
    }
}
