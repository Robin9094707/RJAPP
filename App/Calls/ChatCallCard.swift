import SwiftUI

/// A finished call between the messages: who called, how long it took or that it was missed, and a way to call back.
struct ChatCallCard: View {
    let event: ChatEvent
    let mine: Bool
    let theme: ChatTheme
    let partner: String
    let open: () -> Void
    private var seconds: Int { event.details.seconds ?? 0 }
    private var reason: String { event.details.reason ?? "" }
    private var missed: Bool { !mine && seconds == 0 && ["missed", "cancelled", "busy"].contains(reason) }
    private var title: String { seconds > 0 ? "Sprachanruf" : CallText.ended(reason, mine: mine, name: partner) }
    private var length: String {
        guard seconds > 0 else { return mine ? "Ausgehender Anruf" : "Eingehender Anruf" }
        if seconds < 60 { return "\(seconds) Sek." }
        return seconds < 3600 ? "\(seconds / 60) Min. \(seconds % 60) Sek." : "\(seconds / 3600) Std. \(seconds / 60 % 60) Min."
    }
    var body: some View {
        let ink: Color = mine ? theme.ink : .primary
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: missed ? "phone.arrow.down.left.fill" : mine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(missed ? .white : mine ? ink : .green)
                        .frame(width: 40, height: 40).background(missed ? Color.red : mine ? ink.opacity(0.18) : Color.green.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.body.weight(.semibold)).foregroundStyle(missed ? Color.red : ink).fixedSize(horizontal: false, vertical: true)
                        Text(length + " · " + event.date.formatted(date: .omitted, time: .shortened)).font(.footnote.monospacedDigit()).foregroundStyle(ink.opacity(0.7))
                    }.multilineTextAlignment(.leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Öffnet eure Anrufe")
            Button { CallCenter.shared.call() } label: { Image(systemName: "phone.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(mine ? ink : .white).frame(width: 36, height: 36).background(mine ? ink.opacity(0.18) : Color.green, in: Circle()) }
                .buttonStyle(.plain).accessibilityLabel(mine ? "Noch einmal anrufen" : "Zurückrufen").accessibilityIdentifier("chat-call-back")
        }.padding(.leading, 13).padding(.trailing, 13).padding(.vertical, 10).background { if mine { BubbleShape(mine: true).fill(theme.gradient) } else { BubbleShape(mine: false).fill(Color.chatTheirs) } }
    }
}
