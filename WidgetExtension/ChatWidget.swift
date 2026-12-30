import SwiftUI
import WidgetKit

/// The end of your conversation on the Home Screen: tap to jump in, tap the microphone to speak at once.
struct ChatWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: LoveWidgetLink.chatKind, provider: LoveNoteProvider()) { entry in
            ChatWidgetView(entry: entry).containerBackground(for: .widget) { ChatWidgetView.wash }.widgetURL(URL(string: "rjlove://messenger"))
        }
        .configurationDisplayName("Unser Chat").description("Eure letzten Nachrichten. Antippen öffnet den Chat, das Mikrofon startet eine Sprachnachricht.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular]).contentMarginsDisabled().pushHandler(LoveWidgetPushHandler.self)
    }
}

private struct ChatWidgetView: View {
    static let pink = Color(red: 0.96, green: 0.25, blue: 0.48), violet = Color(red: 0.60, green: 0.38, blue: 0.95)
    static let wash = LinearGradient(colors: [pink.opacity(0.16), violet.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: LoveNoteEntry
    private var name: String { entry.feed?.partnerName ?? "Schatzi" }
    private var lines: [WidgetChat.Line] { entry.feed?.chat?.messages ?? [] }
    private var unread: Int { entry.feed?.chat?.unread ?? 0 }
    var body: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) { Label(unread > 0 ? "\(name) · \(unread) neu" : name, systemImage: "bubble.left.fill").font(.headline).widgetAccentable(); Text(lines.last.map { ($0.mine ? "Du: " : "") + $0.text } ?? "Schreib etwas Liebes").font(.caption).lineLimit(2).privacySensitive() }
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header
                conversation.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).clipped()
                if family != .systemSmall { entryLine }
            }.padding(family == .systemSmall ? 13 : 15)
        }
    }
    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "bubble.left.and.bubble.right.fill").font(.caption).foregroundStyle(Self.pink).widgetAccentable()
            Text(name).font(.system(.subheadline, design: .rounded, weight: .bold)).lineLimit(1)
            Spacer(minLength: 2)
            if unread > 0 { Text(unread > 99 ? "99+" : "\(unread)").font(.caption2.weight(.bold).monospacedDigit()).padding(.horizontal, 7).padding(.vertical, 2).widgetFill(Self.pink, in: Capsule()).accessibilityLabel("\(unread) ungelesen") }
            else if family != .systemSmall, let date = lines.last?.createdAt.rjDate { Text(date, style: .time).font(.caption2).widgetNote() }
        }
    }
    @ViewBuilder private var conversation: some View {
        if lines.isEmpty {
            VStack(spacing: 5) { Image(systemName: "heart.fill").font(.title2).foregroundStyle(Self.pink).widgetAccentable(); Text(entry.connected ? "Schreib den ersten Satz" : "RJ Love einmal öffnen").font(.caption).widgetNote().multilineTextAlignment(.center) }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) { ForEach(lines.suffix(family == .systemLarge ? 5 : family == .systemMedium ? 2 : 3)) { bubble($0) } }
        }
    }
    private func bubble(_ line: WidgetChat.Line) -> some View {
        HStack(spacing: 0) {
            if line.mine { Spacer(minLength: family == .systemSmall ? 14 : 50) }
            Text(line.text).font(.system(family == .systemSmall ? .caption : .footnote)).lineLimit(family == .systemLarge ? 3 : family == .systemSmall ? 2 : 1).modifier(Shades()).privacySensitive()
                .padding(.horizontal, 10).padding(.vertical, 5).modifier(Fill(mine: line.mine))
            if !line.mine { Spacer(minLength: family == .systemSmall ? 14 : 50) }
        }.accessibilityElement(children: .ignore).accessibilityLabel((line.mine ? "Du: " : name + ": ") + line.text)
    }
    /// Tinted and clear Home Screens paint every solid pixel white, which turns emoji into blobs. Their brightness keeps the drawing.
    private struct Shades: ViewModifier {
        @Environment(\.widgetRenderingMode) private var mode
        func body(content: Content) -> some View { if mode == .fullColor { content } else { content.foregroundStyle(.white).luminanceToAlpha() } }
    }
    private struct Fill: ViewModifier {
        let mine: Bool
        @Environment(\.widgetRenderingMode) private var mode
        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            if mine, mode == .fullColor { content.foregroundStyle(.white).background(LinearGradient(colors: [Color(red: 0.23, green: 0.6, blue: 1), Color(red: 0.04, green: 0.48, blue: 1)], startPoint: .top, endPoint: .bottom), in: shape) }
            else { content.foregroundStyle(.primary).background(.primary.opacity(mode == .fullColor ? 0.1 : mine ? 0.24 : 0.12), in: shape) }
        }
    }
    /// Looks like the input field of the chat and opens it.
    private var entryLine: some View {
        HStack(spacing: 8) {
            Link(destination: URL(string: "rjlove://messenger?write=1")!) { HStack { Text("Nachricht").font(.footnote).widgetNote(); Spacer() }.padding(.horizontal, 13).frame(height: 32).background(.primary.opacity(0.08), in: Capsule()) }
            Link(destination: URL(string: "rjlove://messenger?record=1")!) { Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold)).frame(width: 32, height: 32).widgetFill(Self.pink, in: Circle()) }.accessibilityLabel("Sprachnachricht aufnehmen")
        }
    }
}
