import SwiftUI

/// A held card: lifted out like a message, with everything one can do with it below.
struct ChatEventFocus: View {
    enum Action { case reply, open, nudge, hide, delete }
    let event: ChatEvent
    let frame: CGRect
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let act: (Action) -> Void
    let close: () -> Void
    @State private var shown = false
    private struct Entry { let action: Action; let title: String; let symbol: String; var red = false }
    private var waiting: Bool { event.kind == "photo_request" && mine && event.details.completed != true }
    private var entries: [Entry] {
        [Entry(action: .reply, title: "Antworten", symbol: "arrowshape.turn.up.left"), Entry(action: .open, title: "Öffnen", symbol: "arrow.up.forward.app")]
            + (waiting ? [Entry(action: .nudge, title: "Sanft erinnern", symbol: "bell")] : [])
            + [Entry(action: .hide, title: "\(event.group.title) ausblenden", symbol: "eye.slash")]
            + (waiting ? [Entry(action: .delete, title: "Für beide löschen", symbol: "trash", red: true)] : [])
    }
    var body: some View {
        GeometryReader { area in
            let safe = area.safeAreaInsets, tall = CGFloat(entries.count) * 45 + 14
            let height = min(frame.height, max(90, area.size.height - tall - 60)), scale = height / max(1, frame.height)
            let top = min(max(frame.minY - safe.top, 14), max(14, area.size.height - tall - 14 - height))
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.ultraThinMaterial).opacity(shown ? 1 : 0).ignoresSafeArea().onTapGesture { leave() }.accessibilityLabel("Schließen").accessibilityAddTraits(.isButton)
                ChatEventFace(event: event, mine: mine, theme: theme, partner: partner, open: {}).allowsHitTesting(false)
                    .frame(width: frame.width, height: frame.height).scaleEffect(scale * (shown ? 1.02 : 1), anchor: event.quiet ? .top : mine ? .topTrailing : .topLeading)
                    .shadow(color: .black.opacity(shown ? 0.16 : 0), radius: 18, y: 8)
                    .offset(x: frame.minX, y: shown ? top : frame.minY - safe.top)
                menu.scaleEffect(shown ? 1 : 0.4, anchor: event.quiet ? .top : mine ? .topTrailing : .topLeading).opacity(shown ? 1 : 0)
                    .frame(maxWidth: .infinity, alignment: event.quiet ? .center : mine ? .trailing : .leading).padding(.horizontal, 14).offset(y: top + height + 12)
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.36, bounce: 0.24)) { shown = true } }
    }
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries, id: \.title) { entry in
                Button { if entry.red { Haptics.impact(.medium) }; leave { act(entry.action) } } label: {
                    HStack(spacing: 13) { Image(systemName: entry.symbol).frame(width: 24); Text(entry.title).lineLimit(1).minimumScaleFactor(0.75); Spacer(minLength: 8) }
                        .foregroundStyle(entry.red ? Color.red : .primary).padding(.horizontal, 17).frame(height: 45).contentShape(Rectangle())
                }.buttonStyle(.lovePress)
            }
        }.padding(.vertical, 7).frame(width: 278).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    private func leave(_ then: (() -> Void)? = nil) {
        withAnimation(.spring(duration: 0.26)) { shown = false }
        Task { try? await Task.sleep(for: .milliseconds(270)); close(); if let then { try? await Task.sleep(for: .milliseconds(60)); then() } }
    }
}

/// A painting or a moment: the picture is the message.
struct ChatPictureCard: View {
    let event: ChatEvent
    let mine: Bool
    let partner: String
    let open: () -> Void
    private var drawn: Bool { event.kind == "lovenote" }
    private var words: String? { let text = drawn ? event.details.text : event.details.caption ?? event.details.title; return text?.isEmpty == false ? text : nil }
    private var label: String { event.kind == "moment" ? event.count > 1 ? "\(event.count) Momente" : "Moment" : event.details.noteKind == "drawing" ? "Gemalt" : "Fürs Widget" }
    var body: some View {
        Button(action: open) {
            ChatEventPicture(path: drawn ? "/v1/love-notes/\(event.refs.last ?? "")/image" : "/v1/moments/\(event.refs.last ?? "")/thumbnail", fit: drawn)
                .frame(width: 244, height: drawn ? 244 : 290).clipped()
                .overlay(alignment: .topLeading) { Label(label, systemImage: event.group.symbol).font(.caption.weight(.bold)).foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.4), in: Capsule()).padding(10) }
                .overlay(alignment: .bottomLeading) { if let words { Text(words).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading).foregroundStyle(.white).padding(13).frame(maxWidth: .infinity, alignment: .leading).background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)) } }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 20))
        }.buttonStyle(.plain).accessibilityLabel(event.title(mine: mine, partner: partner) + (words.map { ", " + $0 } ?? ""))
    }
}
