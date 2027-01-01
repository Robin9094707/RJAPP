import SwiftUI

/// The other one wants rest: a message arrives without a sound. Said before it is sent, not afterwards.
struct ChatHush: Equatable {
    var until: Date?
    /// Only an iOS Focus, no quiet time of RJ Love.
    var focus = false
    /// Lies down for a while: then it says that instead of only "quiet time".
    var nap: String?
    /// "Dringend" really gets through there. Switched off by the other one it stays quiet too.
    var urgentRings = true

    static func of(_ presence: PresencePayload?) -> ChatHush? {
        if let rest = presence?.rest { return ChatHush(until: rest.until, nap: presence?.napping.map { $0.line.prefix(1).uppercased() + $0.line.dropFirst() }, urgentRings: presence?.hush?.urgent ?? true) }
        // Who lets every message through a Focus is not disturbed by this question. Older servers do not say so.
        if presence?.focused == true, presence?.hush?.by == "focus" { return ChatHush(focus: true) }
        return nil
    }
    var title: String { nap ?? (focus ? "Fokus ist an" : "Ruhezeit" + (until.map { " bis \(CalmText.clock($0))" } ?? "")) }

    /// Whoever sent once can go on writing in peace for five minutes. Then it is asked again.
    private static let key = "rjlove.hush-pause"
    static let pause = 300.0
    static var paused: Bool {
        get { let left = UserDefaults.standard.double(forKey: key) - Date.now.timeIntervalSince1970; return left > 0 && left <= pause }
        set { UserDefaults.standard.set(newValue ? Date.now.timeIntervalSince1970 + pause : 0, forKey: key) }
    }
}

extension ChatDraftModel {
    struct Ask: Identifiable { let id = UUID(); let hush: ChatHush; let send: () -> Void; let keep: () -> Void }
    /// Sends at once, or asks first while the other one rests. `keep` is for what would be lost by a no.
    func gate(_ presence: PresencePayload?, after wait: Double = 0, keep: @escaping () -> Void = {}, send: @escaping () -> Void) {
        guard let hush = ChatHush.of(presence), !urgent, !ChatHush.paused else { send(); return }
        Task { if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }; asking = Ask(hush: hush, send: send, keep: keep) }
    }
}

/// Right above the words being written, as long as the other one rests.
struct ChatHushBanner: View {
    let hush: ChatHush
    let partner: String
    @Binding var urgent: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: urgent ? "exclamationmark.bubble.fill" : "moon.zzz.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30).background(urgent ? AnyShapeStyle(Color.orange.gradient) : AnyShapeStyle(LinearGradient(colors: [LovePalette.violet, LovePalette.blue], startPoint: .top, endPoint: .bottom)), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text("\(partner) · \(hush.title)").font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(!urgent ? "Deine Nachricht kommt still an" : hush.urgentRings ? "Diese Nachricht kommt mit Ton durch" : "Auch Dringendes bleibt dort still").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8).contentTransition(.opacity)
            }
            Spacer(minLength: 0)
            if urgent { Button { urgent = false } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 34, height: 34) }.buttonStyle(.plain).accessibilityLabel("Nicht mehr dringend") }
            else if hush.urgentRings { Button { urgent = true; Haptics.selection() } label: { Text("Dringend").font(.caption.weight(.semibold)).foregroundStyle(.orange).padding(.horizontal, 10).padding(.vertical, 6).background(.orange.opacity(0.15), in: Capsule()).contentShape(Capsule().inset(by: -6)) }.buttonStyle(.plain).accessibilityHint("Die nächste Nachricht kommt trotz Ruhe mit Ton durch").accessibilityIdentifier("hush-banner-urgent") }
        }
        .padding(.leading, 8).padding(.trailing, 8).padding(.vertical, 7)
        .background((urgent ? Color.orange : LovePalette.violet).opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous)).padding([.horizontal, .top], 5)
        .animation(.smooth(duration: 0.25), value: urgent).transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityElement(children: .contain).accessibilityIdentifier("chat-hush")
    }
}

/// "Möchtest du die Nachricht wirklich senden?"
struct ChatHushSheet: View {
    let ask: ChatDraftModel.Ask
    let partner: String
    @Binding var urgent: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var loud = false
    @State private var tall: CGFloat = 470
    @State private var answered = false
    private var hush: ChatHush { ask.hush }
    private var why: String {
        (hush.focus ? "\(partner) hat gerade einen Fokus an." : hush.nap.map { "\(partner) \($0.prefix(1).lowercased() + $0.dropFirst()) Uhr." } ?? "\(partner) hat gerade Ruhezeit" + (hush.until.map { ", noch bis \(CalmText.clock($0)) Uhr." } ?? "."))
            + (loud && hush.urgentRings ? " Deine Nachricht kommt trotzdem mit Ton durch." : " Deine Nachricht kommt still an: ohne Ton, sie wartet einfach im Chat.")
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack(alignment: .bottomTrailing) {
                    PartnerAvatar(name: partner, size: 68, napSigns: false)
                    Image(systemName: loud ? "exclamationmark" : "moon.zzz.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).frame(width: 28, height: 28).background(loud ? Color.orange : LovePalette.violet, in: Circle()).offset(x: 5, y: 3)
                }
                VStack(spacing: 6) {
                    Text("Möchtest du die Nachricht wirklich senden?").font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    Text(why).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                }.multilineTextAlignment(.center)
                VStack(spacing: 0) {
                    Toggle(isOn: $loud) { row("Dringend", hush.urgentRings ? "Kommt mit Ton durch. Nur, wenn es wirklich nicht warten kann." : "Auch Dringendes bleibt gerade still, das ist dort so eingestellt.", "exclamationmark.bubble.fill", .orange) }.tint(.orange).accessibilityIdentifier("hush-urgent")
                }.padding(.horizontal, 14).padding(.vertical, 4).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                VStack(spacing: 9) {
                    Button {
                        answered = true; ChatHush.paused = true; urgent = loud; Haptics.impact(loud ? .medium : .light); ask.send(); dismiss()
                    } label: { Text(loud ? "Dringend senden" : "Still senden").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glassProminent).tint(loud ? .orange : LovePalette.violet).accessibilityIdentifier("hush-send")
                    Text("Danach kannst du 5 Minuten lang einfach weiterschreiben, ohne neue Frage.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    Button { dismiss() } label: { Text("Noch nicht senden").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 5) }.buttonStyle(.glass).accessibilityIdentifier("hush-cancel")
                }
            }.padding(.horizontal, 22).padding(.top, 30).padding(.bottom, 14).animation(.smooth(duration: 0.25), value: loud)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
        }
        .scrollBounceBehavior(.basedOnSize).presentationDetents([.height(tall)]).presentationDragIndicator(.visible)
        .onDisappear { if !answered { ask.keep() } }
    }
    private func row(_ title: String, _ detail: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.subheadline.weight(.semibold)); Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }.padding(.vertical, 9)
    }
}
