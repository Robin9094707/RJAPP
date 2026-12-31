import AppIntents
import SwiftUI
import WidgetKit

@main struct RJLoveWatchWidgets: WidgetBundle {
    var body: some Widget { PartnerFace(); ChatFace(); HeartFace(); FartFace(); DayFace(); HeartControl(); FartControl() }
}

struct GlanceEntry: TimelineEntry { let date: Date; let glance: WatchGlance }

/// Every face looks at the server itself about every quarter of an hour; the app and the iPhone refresh it in between.
struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: .now, glance: .sample) }
    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) { completion(GlanceEntry(date: .now, glance: context.isPreview ? .sample : .load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        Task {
            var glance = WatchGlance.load()
            if let api = WatchAPI() {
                await WatchHearts.send()
                // Several faces ask at the same moment: one answer is enough for all of them.
                if (glance.updated ?? .distantPast).timeIntervalSinceNow < -90, let fresh = try? await api.glance() { glance = fresh; glance.save() }
            } else { glance = WatchGlance() }
            let now = Date.now, midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
            completion(Timeline(entries: [GlanceEntry(date: now, glance: glance), GlanceEntry(date: midnight, glance: glance)], policy: .after(now.addingTimeInterval(900))))
        }
    }
}
extension WatchGlance {
    static var sample: WatchGlance {
        var value = WatchGlance(); value.signedIn = true; value.name = "Schatzi"; value.battery = 82; value.words = "Denk an dich"; value.unread = 2; value.lastMessage = "Bin gleich da"; value.hearts = 3; value.theirHearts = 5
        value.heartDay = WidgetSharedStore.localDayStamp(); value.countdowns = [LoveCountdown(id: "s", title: "Unser Jahrestag", date: Date.now.addingTimeInterval(12 * 86400).rjISO8601, yearly: false, anniversary: false)]; return value
    }
    var line: String { [offline ? "Offline" : battery.map { "\($0) %" + (charging ? " lädt" : "") }, distance].compactMap { $0 }.joined(separator: " · ") }
}

private struct SignIn: View { var body: some View { Label("Bitte RJ Love öffnen", systemImage: "heart").font(.caption2) } }
private struct Face: View {
    let glance: WatchGlance
    var body: some View {
        if let picture = UIImage(contentsOfFile: WatchGlance.face.path) { Image(uiImage: picture).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill().clipShape(Circle()) }
        else { ZStack { Circle().fill(.tint.opacity(0.3)); Text(String(glance.name.prefix(1)).uppercased()).font(.system(.title3, design: .rounded, weight: .bold)) } }
    }
}

// MARK: The other one

struct PartnerFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.rj.love.watch.partner", provider: GlanceProvider()) { PartnerFaceView(glance: $0.glance).widgetURL(URL(string: "rjlove://partner")).containerBackground(LovePalette.pink.opacity(0.3).gradient, for: .widget) }
            .configurationDisplayName("Lieblingsmensch").description("Akku, Status und Entfernung.").supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
private struct PartnerFaceView: View {
    let glance: WatchGlance
    @Environment(\.widgetFamily) private var family
    private var tint: Color { glance.charging ? .green : (glance.battery ?? 100) <= 20 ? .orange : LovePalette.mint }
    var body: some View {
        switch family {
        case .accessoryCorner:
            Image(systemName: glance.offline ? "wifi.slash" : glance.charging ? "bolt.fill" : "heart.fill").font(.title3).foregroundStyle(LovePalette.pink).widgetAccentable()
                .widgetLabel { Gauge(value: Double(glance.battery ?? 0), in: 0...100) { Text(glance.name) } currentValueLabel: { Text("\(glance.battery ?? 0)") } minimumValueLabel: { Text(glance.battery.map { "\($0)" } ?? "–") } maximumValueLabel: { Text("") }.tint(tint) }
        case .accessoryInline: Label(glance.signedIn ? glance.name + (glance.line.isEmpty ? "" : " " + glance.line) : "RJ Love öffnen", systemImage: "heart.fill")
        case .accessoryRectangular:
            if glance.signedIn {
                HStack(spacing: 8) {
                    Face(glance: glance).frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(glance.name).font(.headline).widgetAccentable().lineLimit(1)
                        Text(glance.line.isEmpty ? "Noch keine Angaben" : glance.line).font(.caption2.weight(.medium)).foregroundStyle(tint).lineLimit(1)
                        Text(glance.words ?? "Heute \(glance.today(glance.theirHearts)) Herzen für dich").font(.caption2).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                    }
                    Spacer(minLength: 0)
                }
            } else { SignIn() }
        default:
            Gauge(value: Double(glance.battery ?? 0), in: 0...100) { Image(systemName: glance.offline ? "wifi.slash" : glance.charging ? "bolt.fill" : "heart.fill") } currentValueLabel: { Text(glance.battery.map { "\($0)" } ?? "–") }
                .gaugeStyle(.accessoryCircular).tint(tint).widgetAccentable().accessibilityLabel("Akku von \(glance.name)").accessibilityValue("\(glance.battery ?? 0) Prozent")
        }
    }
}

// MARK: Chat

struct ChatFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.rj.love.watch.chat", provider: GlanceProvider()) { ChatFaceView(glance: $0.glance).widgetURL(URL(string: "rjlove://open?target=chat")).containerBackground(LovePalette.blue.opacity(0.3).gradient, for: .widget) }
            .configurationDisplayName("Chat").description("Ungelesene Nachrichten und die letzte Nachricht.").supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
private struct ChatFaceView: View {
    let glance: WatchGlance
    @Environment(\.widgetFamily) private var family
    private var count: String { glance.unread > 99 ? "99+" : "\(glance.unread)" }
    var body: some View {
        switch family {
        case .accessoryCorner: Image(systemName: "message.fill").font(.title3).foregroundStyle(LovePalette.pink).widgetAccentable().widgetLabel(glance.unread == 0 ? "Alles gelesen" : glance.unread == 1 ? "1 Nachricht" : count + " Nachrichten")
        case .accessoryInline: Label(glance.unread == 0 ? "Alles gelesen" : glance.unread == 1 ? "1 neue Nachricht" : count + " neue Nachrichten", systemImage: "message.fill")
        case .accessoryRectangular:
            if glance.signedIn {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) { Image(systemName: "message.fill").foregroundStyle(LovePalette.pink); Text(glance.name).lineLimit(1); Spacer(minLength: 2); if glance.unread > 0 { Text(count).foregroundStyle(LovePalette.pink) } else if let date = glance.lastDate, Calendar.current.isDateInToday(date) { Text(date, style: .time).foregroundStyle(.secondary) } }.font(.headline).widgetAccentable()
                    Text((glance.lastMine ? "Du: " : "") + (glance.lastMessage ?? "Schreib das Erste")).font(.caption).lineLimit(2).privacySensitive().frame(maxWidth: .infinity, alignment: .leading)
                }
            } else { SignIn() }
        default:
            ZStack { AccessoryWidgetBackground(); VStack(spacing: -1) { Image(systemName: "message.fill").font(.system(size: glance.unread > 0 ? 14 : 20)).foregroundStyle(LovePalette.pink).widgetAccentable(); if glance.unread > 0 { Text(count).font(.system(.title3, design: .rounded, weight: .bold)).minimumScaleFactor(0.6) } } }.accessibilityElement(children: .ignore).accessibilityLabel("\(glance.unread) ungelesene Nachrichten")
        }
    }
}

// MARK: Hearts

struct HeartFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.rj.love.watch.heart", provider: GlanceProvider()) { HeartFaceView(glance: $0.glance, date: $0.date).containerBackground(LovePalette.pink.opacity(0.35).gradient, for: .widget) }
            .configurationDisplayName("Herz senden").description("Ein Tipp schickt ein Herz.").supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
private struct HeartFaceView: View {
    let glance: WatchGlance
    let date: Date
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .accessoryRectangular {
            if glance.signedIn {
                HStack(spacing: 9) {
                    Button(intent: WatchHeartIntent()) { Image(systemName: "heart.fill").font(.title2).foregroundStyle(LovePalette.pink).frame(width: 40, height: 40) }.buttonStyle(.plain).background(.white.opacity(0.14), in: Circle()).widgetAccentable().accessibilityLabel("Herz senden")
                    VStack(alignment: .leading, spacing: 0) { Text("Herzen heute").font(.headline).lineLimit(1); Text("Du \(glance.today(glance.hearts, at: date))").font(.caption2); Text("\(glance.name) \(glance.today(glance.theirHearts, at: date))").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 0)
                }
            } else { SignIn() }
        } else {
            Button(intent: WatchHeartIntent()) { ZStack { AccessoryWidgetBackground(); Image(systemName: "heart.fill").font(.title).foregroundStyle(LovePalette.pink).widgetAccentable(); Text("\(glance.today(glance.hearts, at: date))").font(.caption2.weight(.bold)).foregroundStyle(.white) } }.buttonStyle(.plain).accessibilityLabel("Herz senden, heute \(glance.today(glance.hearts, at: date))")
        }
    }
}

// MARK: Emergency fart

struct FartFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.rj.love.watch.fart", provider: GlanceProvider()) { _ in FartFaceView().widgetURL(URL(string: "rjlove://recorder")).containerBackground(LovePalette.violet.opacity(0.35).gradient, for: .widget) }
            .configurationDisplayName("Notfallfurz").description("Öffnet RJ Love und nimmt sofort auf.").supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}
private struct FartFaceView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .accessoryCorner { Image(systemName: "wind").font(.title2.weight(.semibold)).foregroundStyle(LovePalette.violet).widgetAccentable().widgetLabel("Notfallfurz") }
        else { ZStack { AccessoryWidgetBackground(); Image(systemName: "wind").font(.title2.weight(.semibold)).foregroundStyle(LovePalette.violet).widgetAccentable() }.accessibilityLabel("Notfallfurz aufnehmen") }
    }
}

// MARK: The next special day

struct DayFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.rj.love.watch.day", provider: GlanceProvider()) { DayFaceView(glance: $0.glance, date: $0.date).widgetURL(URL(string: "rjlove://home")).containerBackground(LovePalette.coral.opacity(0.3).gradient, for: .widget) }
            .configurationDisplayName("Besonderer Tag").description("Wie viele Tage es noch sind.").supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
private struct DayFaceView: View {
    let glance: WatchGlance
    let date: Date
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let next = glance.countdown(at: date), words = next.map { $0.days == 0 ? "Heute" : $0.days == 1 ? "Morgen" : "\($0.days) Tage" } ?? "Kein Tag"
        switch family {
        case .accessoryInline: Label(next.map { words + ": " + $0.title } ?? "Kein besonderer Tag", systemImage: "calendar")
        case .accessoryCorner: Text(next.map { "\($0.days)" } ?? "–").font(.title2.weight(.bold)).foregroundStyle(LovePalette.blush).widgetAccentable().widgetLabel(next?.title ?? "Kein besonderer Tag")
        case .accessoryRectangular: VStack(alignment: .leading, spacing: 1) { Label(words, systemImage: "heart.circle.fill").font(.headline).foregroundStyle(LovePalette.blush).widgetAccentable(); Text(next?.title ?? "Trag am iPhone einen besonderen Tag ein.").font(.caption).lineLimit(2) }.frame(maxWidth: .infinity, alignment: .leading)
        default: ZStack { AccessoryWidgetBackground(); VStack(spacing: -2) { Text(next.map { "\($0.days)" } ?? "–").font(.system(.title2, design: .rounded, weight: .bold)).minimumScaleFactor(0.5).widgetAccentable(); Text(next?.days == 1 ? "Tag" : "Tage").font(.system(size: 10, weight: .semibold)) } }.accessibilityElement(children: .ignore).accessibilityLabel(next.map { words + ", " + $0.title } ?? "Kein besonderer Tag")
        }
    }
}

// MARK: Control Center and Action button

struct HeartControl: ControlWidget { var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "de.rj.love.watch.heart-control") { ControlWidgetButton(action: WatchHeartIntent()) { Label("Herz senden", systemImage: "heart.fill") } }.displayName("Herz senden").description("Schickt sofort ein Herz.") } }
struct FartControl: ControlWidget { var body: some ControlWidgetConfiguration { StaticControlConfiguration(kind: "de.rj.love.watch.fart-control") { ControlWidgetButton(action: WatchFartIntent()) { Label("Notfallfurz", systemImage: "wind") } }.displayName("Notfallfurz").description("Öffnet RJ Love und nimmt sofort auf.") } }
