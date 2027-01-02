import SwiftUI

extension ConnectionState {
    var title: String { switch trouble { case .offline: "Du bist offline"; case .stopped: "Der Server ist aus"; case .silent: "Der Server antwortet nicht"; case nil: "Wieder verbunden" } }
    var symbol: String { switch trouble { case .offline: OfflineText.symbol; case .stopped: "powersleep"; case .silent: "exclamationmark.icloud.fill"; case nil: "checkmark.icloud.fill" } }
    var tint: Color { switch trouble { case .offline: .red; case .stopped, .silent: .orange; case nil: .green } }
}
/// Says on every page when nothing gets through, and why. Filled with color, so it cannot be missed.
struct ConnectionBar: View {
    @State private var state = ConnectionState.shared
    @State private var showing = false
    var body: some View {
        ZStack {
            if state.trouble != nil || state.back {
                Button { guard state.trouble != nil else { return }; Haptics.impact(.soft); showing = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: state.symbol).font(.subheadline.weight(.bold)).contentTransition(.symbolEffect(.replace))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(state.title).font(.subheadline.weight(.bold))
                            Text(state.trouble == nil ? "Alles wird nachgereicht" : (OfflineText.since(state.since).trimmingCharacters(in: .whitespaces) + " · alles wartet hier")).font(.caption)
                        }.lineLimit(1).minimumScaleFactor(0.8)
                        if state.trouble != nil { Image(systemName: "chevron.right").font(.caption.weight(.bold)).opacity(0.75) }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 8).background(state.tint.mix(with: .black, by: 0.12), in: Capsule()).shadow(color: state.tint.opacity(0.35), radius: 10, y: 3).contentShape(Capsule())
                }
                .buttonStyle(.lovePress).dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.vertical, 6).padding(.horizontal, 18)
                .transition(.scale(scale: 0.8).combined(with: .opacity)).accessibilityIdentifier("connection-bar").accessibilityHint("Zeigt, was wartet")
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.2), value: state.trouble).animation(.spring(duration: 0.4, bounce: 0.2), value: state.back)
        .sheet(isPresented: $showing) { ConnectionSheet() }
    }
}
struct ConnectionSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var state = ConnectionState.shared
    @State private var trying = false
    private var explanation: String {
        switch state.trouble {
        case .offline: "Dieses iPhone hat gerade kein Internet. Prüf WLAN, Mobilfunk oder den Flugmodus."
        case .stopped: "Euer Server hat sich abgemeldet, zum Beispiel für ein Update. Sobald er wieder läuft, verbindet sich RJ Love von selbst."
        case .silent: "Das Internet geht, aber euer Server meldet sich nicht. Vielleicht ist er aus oder startet gerade neu."
        case nil: "Alles ist wieder verbunden. Was gewartet hat, geht jetzt der Reihe nach raus."
        }
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: state.symbol).font(.system(size: 34, weight: .bold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace)).frame(width: 84, height: 84).background(state.tint.gradient, in: Circle()).padding(.top, 8)
                    VStack(spacing: 6) {
                        Text(state.title).font(.title2.bold())
                        if state.trouble != nil, let since = state.since { Text(OfflineText.since(since).trimmingCharacters(in: .whitespaces)).font(.subheadline.weight(.medium)).foregroundStyle(state.tint) }
                        Text(explanation).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 2)
                    }
                    Button { retry() } label: { HStack(spacing: 8) { if trying { ProgressView().tint(.white) } else { Image(systemName: "arrow.clockwise") }; Text("Jetzt versuchen") }.font(.headline).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).controlSize(.large).disabled(trying)
                    TimelineView(.periodic(from: .now, by: 5)) { _ in waiting }
                    times
                }.padding(.horizontal, 18).padding(.bottom, 24)
            }.scrollIndicators(.hidden).background(LoveBackground()).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }.presentationDetents([.fraction(0.72), .large]).presentationDragIndicator(.visible)
    }
    private var waiting: some View {
        let messages = ChatSender.shared.items.count, places = TrackLog.shared.points.count, levels = BatteryLog.shared.samples.count
        return VStack(alignment: .leading, spacing: 14) {
            Text("Wartet auf diesem iPhone").font(.headline)
            line("bubble.left.fill", LovePalette.pink, "Nachrichten", messages); line("location.fill", LovePalette.cyan, "Wegpunkte", places); line("battery.75percent", .green, "Akkustände", levels)
            Text("Geht später der Reihe nach raus, nichts doppelt. Die Zeitachse füllt sich dann auch rückwirkend.").font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
    private func line(_ symbol: String, _ tint: Color, _ title: String, _ count: Int) -> some View {
        HStack(spacing: 12) { LoveIcon(symbol: symbol, tint: tint, size: 28); Text(title).font(.subheadline); Spacer(); Text(count == 0 ? "–" : count.formatted()).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(count == 0 ? .secondary : .primary) }.accessibilityElement(children: .combine)
    }
    private var times: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let last = state.lastGood { LabeledContent("Zuletzt verbunden", value: ServerTimes.words(last)) }
            ServerTimes()
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).loveCard()
    }
    private func retry() {
        trying = true
        Task {
            ChatStore.shared.reconnect(); ChatSender.shared.kick()
            if await app.syncNow(showErrors: false) { Haptics.success() } else { Haptics.impact(.soft) }
            trying = false
        }
    }
}
/// When the server started, and when it was away before that.
struct ServerTimes: View {
    @State private var state = ConnectionState.shared
    static func words(_ date: Date) -> String { Calendar.current.isDateInToday(date) ? "heute, " + JourneyText.time(date) : Calendar.current.isDateInYesterday(date) ? "gestern, " + JourneyText.time(date) : date.formatted(.dateTime.day().month(.abbreviated)) + ", " + JourneyText.time(date) }
    var body: some View {
        if let start = state.server?.startedAt?.rjDate { LabeledContent("Server läuft seit", value: Self.words(start)) }
        if let stop = state.server?.stoppedAt?.rjDate { LabeledContent(state.server?.clean == true ? "Zuletzt heruntergefahren" : "Zuletzt unerwartet weg", value: Self.words(stop)) }
    }
}
