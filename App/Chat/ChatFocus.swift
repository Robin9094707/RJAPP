import SwiftUI

/// The held message: lifted out of the conversation, reactions above, actions below.
struct ChatFocusView: View {
    enum Action { case reply, effect, copy, select, edit, delete, forward, share, pin, topic, info, save, stickers }
    let row: ChatRow
    let frame: CGRect
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let act: (Action) -> Void
    let react: (String?, Bool) -> Void
    let close: () -> Void
    @State private var shown = false
    @State private var catching = false
    /// The question comes where the menu was, and the message stays where the eye is.
    @State private var asking = false
    @State private var dissolving = false
    /// The hint disappears once somebody knows how it works.
    @AppStorage("rjlove.super-learned") private var learned = 0
    @State private var recent = UserDefaults.standard.stringArray(forKey: "rjlove.chat-emoji") ?? []
    private static let taps = ["❤️", "👍", "👎", "😂", "‼️", "❓"]
    private var message: ChatMessage { row.message! }
    private var own: String? { message.reactions.first { $0.userID == ChatStore.shared.me }?.emoji }
    private var changeable: Bool { ChatStore.shared.changeable(message) }

    var body: some View {
        GeometryReader { area in
            let safe = area.safeAreaInsets, barHeight: CGFloat = 58, menuHeight = CGFloat(actions.count) * 45 + 14
            let height = min(frame.height, area.size.height * 0.42, max(110, area.size.height - menuHeight - barHeight - 40)), scale = height / max(1, frame.height)
            let lowest = area.size.height - menuHeight - 14 - height, top = min(max(frame.minY - safe.top, barHeight + 22), max(barHeight + 22, lowest))
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.ultraThinMaterial).opacity(shown ? 1 : 0).ignoresSafeArea().onTapGesture { leave() }.accessibilityLabel("Schließen").accessibilityAddTraits(.isButton)
                ChatBubbleContent(row: row, message: message, mine: mine, theme: theme, partner: partner, actions: ChatActions()).allowsHitTesting(false)
                    .frame(width: frame.width, height: frame.height).scaleEffect(scale * (shown ? 1.02 : 1), anchor: mine ? .topTrailing : .topLeading)
                    .shadow(color: .black.opacity(shown ? 0.16 : 0), radius: 18, y: 8)
                    .blur(radius: dissolving ? 14 : 0).opacity(dissolving ? 0 : 1)
                    .offset(x: frame.minX, y: shown || dissolving ? top : frame.minY - safe.top)
                bar.scaleEffect(shown ? 1 : 0.3, anchor: mine ? .bottomTrailing : .bottomLeading).opacity(shown ? 1 : 0)
                    .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(.horizontal, 12).offset(y: top - barHeight - 8)
                panel.scaleEffect(shown ? 1 : 0.4, anchor: mine ? .topTrailing : .topLeading).opacity(shown && !catching ? 1 : 0)
                    .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading).padding(.horizontal, 14).offset(y: top + height + 12)
                if catching { EmojiCatcher { emoji in remember(emoji); react(emoji, false); leave() }.frame(width: 1, height: 1).opacity(0.02) }
            }
        }
        .onAppear { ChatLifted.shared.id = row.id; withAnimation(.spring(duration: 0.36, bounce: 0.24)) { shown = true } }
        .onDisappear { if ChatLifted.shared.id == row.id, !dissolving { ChatLifted.shared.id = nil } }
    }
    private var bar: some View {
        HStack(spacing: 2) {
            if catching { Label("Emoji antippen", systemImage: "keyboard").font(.subheadline.weight(.medium)).padding(.horizontal, 14) }
            else {
                ScrollView(.horizontal) { HStack(spacing: 2) { ForEach(Array((Self.taps + (own.map { [$0] } ?? []) + recent).uniqued().enumerated()), id: \.element) { index, emoji in
                    SuperReactionButton(emoji: emoji, chosen: own == emoji, tint: theme.tint, big: ChatStore.shared.supers) { react(own == emoji ? nil : emoji, false); leave() } held: { learned += 1; react(emoji, true); leave() }
                        .scaleEffect(shown ? 1 : 0.2).animation(.spring(duration: 0.4, bounce: 0.45).delay(0.03 * Double(min(index, 7))), value: shown)
                } } }.scrollIndicators(.hidden).frame(width: 280)
            }
            Button { withAnimation(.spring(duration: 0.3)) { catching.toggle() } } label: { Image(systemName: catching ? "xmark" : "face.smiling").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44).background(.quaternary.opacity(0.6), in: Circle()) }.buttonStyle(.lovePress).accessibilityLabel(catching ? "Abbrechen" : "Anderes Emoji")
        }.padding(7).glassEffect(.regular, in: Capsule())
            .overlay(alignment: .top) { if ChatStore.shared.supers, learned < 3, !catching { Label("Gedrückt halten für eine Super-Reaktion", systemImage: "sparkles").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).fixedSize().offset(y: -20) } }
    }
    @ViewBuilder private var panel: some View { if asking { question.transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top))) } else { menu.transition(.opacity) } }
    private var question: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Für beide löschen?").font(.headline)
                Text("Bei euch beiden steht danach „Nachricht wurde gelöscht“. Inhalt und Anhänge verschwinden auch vom Server.").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button { dissolve() } label: { Text("Löschen").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 48).background(Color.red, in: Capsule()) }.buttonStyle(.lovePress).accessibilityIdentifier("chat-delete-yes")
            Button { withAnimation(.spring(duration: 0.3)) { asking = false } } label: { Text("Abbrechen").font(.headline).frame(maxWidth: .infinity).frame(height: 48).background(.quaternary.opacity(0.7), in: Capsule()) }.buttonStyle(.lovePress)
        }.padding(18).frame(width: 300).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
    private func dissolve() {
        Haptics.impact(.medium); ChatLifted.shared.leaving[row.id] = frame.height
        withAnimation(.easeOut(duration: 0.3)) { dissolving = true; shown = false }
        Task { try? await Task.sleep(for: .milliseconds(300)); act(.delete); close() }
    }
    private struct Entry { let action: Action; let title: String; let symbol: String; var red = false }
    private var actions: [Entry] {
        // Nothing of a protected picture can be copied, saved or passed on.
        if message.payload.guarded != nil {
            return [Entry(action: .reply, title: "Antworten", symbol: "arrowshape.turn.up.left"), Entry(action: .info, title: "Info", symbol: "info.circle")] + (changeable ? [Entry(action: .delete, title: "Für beide löschen", symbol: "trash", red: true)] : [])
        }
        var list = [Entry(action: .reply, title: "Antworten", symbol: "arrowshape.turn.up.left"), Entry(action: .effect, title: "Mit Effekt antworten", symbol: "sparkles")]
        if !message.payload.words.isEmpty { list += [Entry(action: .copy, title: "Kopieren", symbol: "doc.on.doc"), Entry(action: .select, title: "Text auswählen", symbol: "character.cursor.ibeam")] }
        else if message.payload.transcript?.isEmpty == false { list.append(Entry(action: .copy, title: "Text kopieren", symbol: "doc.on.doc")) }
        if message.payload.items.contains(where: \.visual) { list.append(Entry(action: .save, title: "In Fotos sichern", symbol: "square.and.arrow.down")) }
        list += [Entry(action: .forward, title: "Weiterleiten", symbol: "arrowshape.turn.up.right"), Entry(action: .pin, title: message.pinnedAt == nil ? "Anheften" : "Nicht mehr anheften", symbol: message.pinnedAt == nil ? "pin" : "pin.slash"), Entry(action: .info, title: "Info", symbol: "info.circle")]
        if ChatStore.shared.topics { list.insert(Entry(action: .topic, title: "Thema", symbol: "tag"), at: list.count - 1) }
        if message.payload.items.contains(where: { $0.kind == .sticker }) { list.insert(Entry(action: .stickers, title: "Sticker verwalten", symbol: "face.smiling.inverse"), at: 2) }
        if changeable {
            if message.payload.attachments?.contains(where: { $0.kind == .audio || $0.kind == .sticker }) != true, message.payload.place == nil { list.append(Entry(action: .edit, title: "Bearbeiten", symbol: "pencil")) }
            list.append(Entry(action: .delete, title: "Für beide löschen", symbol: "trash", red: true))
        }
        return list
    }
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(actions, id: \.title) { entry in
                Button { if entry.action == .delete { Haptics.impact(.light); withAnimation(.spring(duration: 0.34, bounce: 0.16)) { asking = true } } else { leave { act(entry.action) } } } label: {
                    HStack(spacing: 13) { Image(systemName: entry.symbol).frame(width: 24); Text(entry.title).lineLimit(1).fixedSize(); Spacer(minLength: 8); if entry.red { Text(remaining).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).fixedSize() } }.foregroundStyle(entry.red ? Color.red : .primary).frame(height: 45).padding(.horizontal, 16).contentShape(Rectangle())
                }.buttonStyle(.lovePress)
            }
        }.padding(.vertical, 7).frame(width: 278).glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    private var remaining: String { "\(max(1, Int((ChatStore.editSeconds - ChatStore.shared.now.timeIntervalSince(message.date)) / 60))) Min." }
    private func remember(_ emoji: String) { var list = recent.filter { $0 != emoji }; list.insert(emoji, at: 0); UserDefaults.standard.set(Array(list.filter { !Self.taps.contains($0) }.prefix(8)), forKey: "rjlove.chat-emoji") }
    private func leave(_ then: (() -> Void)? = nil) { withAnimation(.spring(duration: 0.26)) { shown = false; catching = false }; Task { try? await Task.sleep(for: .milliseconds(270)); ChatLifted.shared.id = nil; close()
        // First the cover is gone, then the next thing opens. In the same moment iOS would slide the whole picture down.
        if let then { try? await Task.sleep(for: .milliseconds(60)); then() } } }
}
extension Array where Element: Hashable { func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } } }

struct ChatInfoSheet: View {
    let message: ChatMessage
    let partner: String
    @ViewBuilder private var arrivals: some View {
        if let at = message.deliveredOn?["phone"] { line("Auf dem iPhone", at, "iphone") }
        if let at = message.deliveredOn?["watch"] { line("Auf der Apple Watch", at, "applewatch") }
    }
    @ViewBuilder private var origin: some View {
        if message.payload.fromWatch { LabeledContent { Text("Apple Watch") } label: { Label("Von", systemImage: "applewatch") } }
        if message.payload.bySiri { LabeledContent { Text("Per Siri gesendet") } label: { Label("Art", systemImage: "waveform") } }
        if message.payload.quickReply { LabeledContent { Text("In der Mitteilung beantwortet") } label: { Label("Art", systemImage: "arrowshape.turn.up.left") } }
    }
    /// Every recording of its own, with the moment of the last listening.
    @ViewBuilder private var ears: some View {
        ForEach(message.payload.items.filter { message.heard?[$0.assetID] != nil }, id: \.assetID) { item in
            if let state = message.heard?[item.assetID] { line(state.whole ? "Ganz angehört" : "Zu \(Int((state.share * 100).rounded())) % angehört", state.at, state.whole ? "ear.fill" : "ear") }
        }
    }
    private func line(_ title: String, _ text: String?, _ symbol: String) -> some View { LabeledContent { Text(text.flatMap(ChatClock.date).map { $0.formatted(.dateTime.day().month().year().hour().minute().second()) } ?? "Noch nicht").monospacedDigit() } label: { Label(title, systemImage: symbol) } }
    var body: some View {
        NavigationStack {
            List {
                Section { line("Gesendet", message.createdAt, "paperplane"); origin; if message.ownerID == ChatStore.shared.me { if message.reached.isEmpty { line("Zugestellt", message.deliveredAt ?? message.readAt, "checkmark") } else { arrivals }; line("Gelesen", message.readAt, "eye"); ears }; if message.payload.editedAt != nil { line("Bearbeitet", message.payload.editedAt, "pencil") }; if message.pinnedAt != nil { line("Angeheftet", message.pinnedAt, "pin") } }
                if !message.reactions.isEmpty { Section("Reaktionen") { ForEach(message.reactions, id: \.userID) { LabeledContent($0.userID == ChatStore.shared.me ? "Du" : partner, value: $0.emoji) } } }
                if message.ownerID == ChatStore.shared.me { Section { Text("Eigene Nachrichten lassen sich bis 1 Stunde nach dem Senden bearbeiten oder für beide löschen.").font(.footnote).foregroundStyle(.secondary) } }
            }.navigationTitle("Info").navigationBarTitleDisplayMode(.inline)
        }.presentationDetents([.medium])
    }
}
struct ChatSelectSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { SelectableText(text: text).padding(.horizontal, 14).navigationTitle("Text auswählen").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } } }.presentationDetents([.medium, .large]) }
    private struct SelectableText: UIViewRepresentable { let text: String; func makeUIView(context: Context) -> UITextView { let view = UITextView(); view.isEditable = false; view.font = .preferredFont(forTextStyle: .title3); view.dataDetectorTypes = .all; view.backgroundColor = .clear; view.text = text; return view }; func updateUIView(_ view: UITextView, context: Context) {} }
}

/// With only two people "forward" means: once more here, to the group with the AI, or to another app.
struct ChatForwardSheet: View {
    let message: ChatMessage
    let done: (String) -> Void
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var sharing = false
    @State private var loading = false
    var body: some View {
        NavigationStack {
            List {
                Section { Text(message.payload.summary).lineLimit(3).foregroundStyle(.secondary) }
                Section {
                    Button { var payload = message.payload; payload.replyTo = nil; payload.editedAt = nil; payload.effect = nil; payload.customEffect = nil; payload.autoplay = nil; payload.urgency = nil; payload.notificationPriority = nil; payload.attachments = payload.items.isEmpty ? nil : payload.items; payload.assetIDs = nil; payload.mediaKind = nil; payload.forwarded = true; ChatStore.shared.send(payload); done("Weitergeleitet"); dismiss() } label: { Label("Noch einmal in unseren Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                    if !message.payload.words.isEmpty { Button { Task { await GroupChatService.shared.forward(message.payload.words, app: app); done("Im Gruppenchat"); dismiss() } } label: { Label("In den Gruppenchat mit ChatGPT", systemImage: "person.3.fill") } }
                    Button { Task { await share() } } label: { HStack { Label("An eine andere App", systemImage: "square.and.arrow.up"); if loading { Spacer(); ProgressView() } } }.disabled(loading)
                }
            }.navigationTitle("Weiterleiten").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
                .sheet(isPresented: $sharing) { ChatShareSheet(items: files + (message.payload.words.isEmpty ? [] : [message.payload.words]) + (message.payload.place.flatMap { URL(string: "https://maps.apple.com/?ll=\($0.latitude),\($0.longitude)") }.map { [$0] } ?? [])) }
        }.presentationDetents([.medium])
    }
    private func share() async { loading = true; defer { loading = false }; do { files = []; for item in message.payload.items { files.append(try await ChatMedia.shared.named(item, api: app.api)) }; sharing = true } catch { app.alert = AppAlert(title: "Weiterleiten", message: error.localizedDescription) } }
}
struct ChatShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
extension GroupChatService { func forward(_ text: String, app: AppState) async { attach(app); await send(text: text) } }
