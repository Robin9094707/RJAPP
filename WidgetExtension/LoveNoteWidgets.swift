import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct LoveNoteEntry: TimelineEntry {
    let date: Date
    let feed: LoveWidgetFeed?
    let image: UIImage?
    let sent: String?
    var connected = true
}
struct LoveNoteProvider: TimelineProvider {
    private static let sample = LoveWidgetFeed(partnerName: "Schatzi", note: LoveNote(id: "sample", senderID: "a", targetID: "b", kind: "signal", signal: "🥰", caption: "Ich denk an dich", createdAt: "2026-01-01T12:00:00Z", seenAt: nil, hasImage: false, senderName: "Schatzi"), batteryLevel: 82, batteryState: "unplugged", lowPowerMode: false, network: "wifi", motion: "Zu Fuß", status: nil, focused: false, updatedAt: nil, chat: WidgetChat(messages: [.init(id: "1", mine: false, text: "Bin gleich zu Hause 🥰", createdAt: "2026-01-01T12:00:00Z"), .init(id: "2", mine: true, text: "Ich freu mich auf dich!", createdAt: "2026-01-01T12:01:00Z"), .init(id: "3", mine: false, text: "Ich mich auch 💗", createdAt: "2026-01-01T12:02:00Z")], unread: 1))
    func placeholder(in context: Context) -> LoveNoteEntry { .init(date: .now, feed: Self.sample, image: nil, sent: nil) }
    func getSnapshot(in context: Context, completion: @escaping (LoveNoteEntry) -> Void) { completion(context.isPreview ? placeholder(in: context) : entry(LoveWidgetLink.load(), at: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LoveNoteEntry>) -> Void) {
        Task {
            async let told: Void = LoveWidgetLink.tell()
            let feed = await LoveWidgetLink.recent(), now = Date.now
            await told
            var entries = [entry(feed, at: now)]
            // The little "sent" sign disappears by itself.
            if entries[0].sent != nil { entries.append(entry(feed, at: now.addingTimeInterval(61))) }
            if let old = feed?.updatedAt?.rjDate?.addingTimeInterval(WidgetStand.old + 1), old > now { entries.append(entry(feed, at: old)) }
            completion(Timeline(entries: entries.sorted { $0.date < $1.date }, policy: .after(now.addingTimeInterval(1500))))
        }
    }
    private func entry(_ feed: LoveWidgetFeed?, at date: Date) -> LoveNoteEntry {
        // Drawings are 900 points wide; the widget process may only use little memory.
        let image = LoveWidgetLink.image(for: feed?.note).flatMap(UIImage.init(data:))?.preparingThumbnail(of: CGSize(width: 720, height: 720))
        return .init(date: date, feed: feed, image: image, sent: LoveWidgetLink.justSent(at: date), connected: LoveWidgetLink.address != nil)
    }
}
/// iOS hands over the address under which the server may refresh these widgets directly.
struct LoveWidgetPushHandler: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        let token = pushInfo.token.map { String(format: "%02x", $0) }.joined()
        LoveWidgetLink.defaults?.set(token, forKey: LoveWidgetLink.tokenKey)
        Task { _ = await LoveWidgetLink.registerPush(token) }
    }
}
private enum Rose {
    static let pink = Color(red: 0.96, green: 0.25, blue: 0.48), violet = Color(red: 0.60, green: 0.38, blue: 0.95)
    static let wash = LinearGradient(colors: [pink.opacity(0.24), violet.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
}
private struct SignalButton: View {
    let signal: String, sent: Bool
    var size: CGFloat = 25
    var body: some View {
        Button(intent: SendSignalIntent(signal: signal)) {
            ZStack { if sent { Image(systemName: "checkmark.circle.fill").font(.system(size: size * 0.9)).foregroundStyle(Rose.pink) } else { WidgetEmoji(signal, size: size) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.plain).accessibilityLabel(sent ? "\(signal) gesendet" : "\(signal) senden")
    }
}
private struct NoteContent: View {
    let entry: LoveNoteEntry
    var body: some View {
        if let image = entry.image { Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill() }
        else if let signal = entry.feed?.note?.signal, !signal.isEmpty { WidgetEmoji(signal, size: 70) }
        else { VStack(spacing: 6) { Image(systemName: "heart.fill").font(.largeTitle).foregroundStyle(Rose.pink).widgetAccentable(); Text(entry.connected ? "Noch kein Bild" : "RJ Love einmal öffnen").font(.caption2).widgetNote().multilineTextAlignment(.center) } }
    }
}
private struct LoveNoteWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: LoveNoteEntry
    private var name: String { entry.feed?.partnerName ?? "Schatzi" }
    private var caption: String { let words = entry.feed?.note?.caption ?? ""; return words.isEmpty ? "Von \(name)" : words }
    var body: some View {
        switch family {
        case .systemSmall where mode != .fullColor:
            // Nothing readable can lie on top of the picture here, so the words move below it.
            VStack(spacing: 7) {
                Color.clear.overlay { NoteContent(entry: entry) }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack(spacing: 6) { Text(entry.feed?.note == nil ? name : caption).font(.system(.caption, design: .rounded, weight: .bold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading); heart(30) }
            }.padding(12)
        case .systemSmall:
            Color.clear.overlay { NoteContent(entry: entry) }.clipped()
                .overlay(alignment: .bottomLeading) { if entry.feed?.note != nil { label.padding(10) } }
                .overlay(alignment: .bottomTrailing) { heart(36).padding(9) }
        case .systemMedium:
            HStack(spacing: 12) {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay { NoteContent(entry: entry) }.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 7) {
                    Text(caption).font(.system(.subheadline, design: .rounded, weight: .bold)).lineLimit(1)
                    grid
                    draw
                }
            }.padding(13)
        default:
            VStack(spacing: 11) {
                Color.clear.frame(maxHeight: .infinity).overlay { NoteContent(entry: entry) }.clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).overlay(alignment: .bottomLeading) { if entry.feed?.note != nil, mode == .fullColor { label.padding(10) } }
                if entry.feed?.note != nil, mode != .fullColor { Text(caption).font(.system(.caption, design: .rounded, weight: .bold)).lineLimit(1) }
                HStack(spacing: 7) { ForEach(LoveWidgetLink.signals, id: \.self) { SignalButton(signal: $0, sent: entry.sent == $0) } }.frame(height: 46)
                draw
            }.padding(14)
        }
    }
    private func heart(_ size: CGFloat) -> some View {
        Button(intent: SendSignalIntent(signal: "❤️")) { Image(systemName: entry.sent == nil ? "heart.fill" : "checkmark").font(.system(size: size * 0.47, weight: .semibold)).frame(width: size, height: size).widgetFill(Rose.pink, in: Circle()) }
            .buttonStyle(.plain).accessibilityLabel("Herz an \(name) senden")
    }
    private var label: some View { Text(caption).font(.system(.caption, design: .rounded, weight: .bold)).lineLimit(1).padding(.horizontal, 9).padding(.vertical, 5).background(.ultraThinMaterial, in: Capsule()) }
    private var grid: some View {
        VStack(spacing: 6) { ForEach(0..<2) { line in HStack(spacing: 6) { ForEach(LoveWidgetLink.signals[(line * 3)..<(line * 3 + 3)], id: \.self) { SignalButton(signal: $0, sent: entry.sent == $0, size: 20) } } } }
    }
    private var draw: some View { Link(destination: URL(string: "rjlove://draw")!) { Label("Malen", systemImage: "paintbrush.pointed.fill").font(.system(.caption, design: .rounded, weight: .bold)).frame(maxWidth: .infinity).padding(.vertical, 7).widgetFill(Rose.pink, in: Capsule()) } }
}
struct LoveNoteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RJLoveNoteWidget", provider: LoveNoteProvider()) { entry in
            LoveNoteWidgetView(entry: entry).containerBackground(for: .widget) { Rose.wash }.widgetURL(URL(string: "rjlove://notes"))
        }
        .configurationDisplayName("Von Herz zu Herz").description("Zeigt, was für dich gemalt wurde. Zeichen sendest du direkt vom Home-Bildschirm.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge]).contentMarginsDisabled().pushHandler(LoveWidgetPushHandler.self)
    }
}

private struct PhoneFeedView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LoveNoteEntry
    private var feed: LoveWidgetFeed? { entry.feed }
    private var level: Int? { feed?.batteryLevel }
    private var tint: Color { feed?.batteryState == "charging" ? .green : feed?.lowPowerMode == true ? .yellow : (level ?? 100) <= 20 ? .red : .green }
    private var network: String { switch feed?.network { case "wifi": "WLAN"; case "cellular": "Mobil"; case "offline": "Offline"; case .some(let value) where !value.isEmpty: value; default: "–" } }
    var body: some View {
        if family == .accessoryCircular {
            Gauge(value: Double(level ?? 0), in: 0...100) { Image(systemName: "heart.fill") } currentValueLabel: { Text(level.map(String.init) ?? "–") }.gaugeStyle(.accessoryCircular)
        } else if family == .accessoryRectangular {
            VStack(alignment: .leading) { Label(feed?.partnerName ?? "Schatzi", systemImage: "heart.fill").font(.headline).lineLimit(1); Text((level.map { "Akku \($0) %" } ?? "Akku –") + " · " + network); Text(state).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text(feed?.partnerName ?? "Schatzi").font(.system(.headline, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 2); Image(systemName: feed?.network == "wifi" ? "wifi" : "antenna.radiowaves.left.and.right").font(.caption) }
                Spacer(minLength: 0)
                Text(level.map { "\($0) %" } ?? "–").font(.system(size: 34, weight: .heavy, design: .rounded)).contentTransition(.numericText()).invalidatableContent()
                GeometryReader { size in ZStack(alignment: .leading) { Capsule().fill(.primary.opacity(0.12)); Capsule().fill(tint).widgetAccentable().frame(width: max(6, size.size.width * Double(level ?? 0) / 100)) } }.frame(height: 8)
                Text(state).font(.caption2.weight(.semibold)).widgetNote().lineLimit(1)
                WidgetStand(date: feed?.updatedAt?.rjDate, now: entry.date)
            }
        }
    }
    private var state: String {
        if feed?.focused == true { return "Fokus ist an" }
        if feed?.batteryState == "charging" { return "Lädt gerade" }
        if feed?.lowPowerMode == true { return "Stromsparmodus" }
        if let motion = feed?.motion, !["Unbekannt", ""].contains(motion) { return MotionPresentation.title(motion) }
        return network
    }
}
struct PartnerPhoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RJPartnerPhoneWidget", provider: LoveNoteProvider()) { entry in
            PhoneFeedView(entry: entry).containerBackground(for: .widget) { Rose.wash }.widgetURL(URL(string: "rjlove://partner"))
        }
        .configurationDisplayName("Das andere iPhone").description("Akku, Stromsparmodus, Verbindung und Fokus deines Lieblingsmenschen.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular]).pushHandler(LoveWidgetPushHandler.self)
    }
}
struct LoveSignalControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.rj.love.signal") { ControlWidgetButton(action: SendSignalIntent(signal: "😘")) { Label("Kuss senden", systemImage: "heart.fill") } }
            .displayName("Kuss senden").description("Schickt sofort einen Kuss, auch vom Sperrbildschirm.")
    }
}
struct LoveNoteWidgets: WidgetBundle { var body: some Widget { LoveNoteWidget(); PartnerPhoneWidget(); ChatWidget(); LoveSignalControl() } }
