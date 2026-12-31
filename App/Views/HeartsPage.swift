import SwiftUI

/// Hearts for each other, how many there are, and the months together.
struct HeartsPage: View {
    @Environment(AppState.self) private var app
    @State private var bursts = 0
    private var name: String { app.partner?.displayName ?? "Dein Lieblingsmensch" }
    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 18) {
                    Button { bursts += 1; Task { await app.sendThought() } } label: {
                        Image(systemName: "heart.fill").font(.system(size: 52, weight: .light)).foregroundStyle(.white.gradient).frame(width: 128, height: 128)
                            .background(LovePalette.heart, in: Circle()).glassEffect(.clear.interactive(), in: Circle()).shadow(color: LovePalette.pink.opacity(0.3), radius: 14, y: 7).symbolEffect(.bounce, value: bursts)
                    }.buttonStyle(.lovePress).overlay { LoveHeartBurst(trigger: bursts) }.accessibilityLabel("Herzgedanken an \(name) senden").accessibilityIdentifier("hearts-send")
                    Text("Ein Tipp. Ein Ich-denke-an-dich.").font(.subheadline).foregroundStyle(.secondary)
                    HStack { count("Von dir", app.myThoughtCount); Image(systemName: "infinity").foregroundStyle(LovePalette.pink); count("Von \(name)", app.partnerThoughtCount) }
                }.padding(.vertical, 22)
                LoveGroup { NavigationLink { ThoughtHistoryView() } label: { LoveSettingsRow(title: "Herzchronik", subtitle: "Jeder kleine Moment mit Uhrzeit", symbol: "heart.text.square.fill") }.buttonStyle(.plain).accessibilityIdentifier("hearts-history") }
                RelationshipHomeCard()
            }.padding(.horizontal, LoveMetrics.screenPadding).padding(.bottom, 30).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }.background(LoveBackground()).chatReturn().navigationTitle("Herzen & Monate").navigationBarTitleDisplayMode(.inline)
            .refreshable { _ = await app.syncNow(showErrors: false) }
    }
    private func count(_ title: String, _ value: Int) -> some View {
        VStack(spacing: 3) {
            Text(value.formatted()).font(.system(.title, design: .rounded, weight: .semibold)).contentTransition(.numericText(value: Double(value))).animation(LoveMotion.snappy, value: value)
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity)
    }
}
