import SwiftUI

/// Shown when the other iPhone already runs a newer RJ Love. One tap leads to TestFlight.
struct NewVersionView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "arrow.down.heart.fill").font(.system(size: 76)).foregroundStyle(LovePalette.heart).symbolEffect(.pulse)
            Text("Ein neues Wir ist da").font(.loveDisplay(32, weight: .heavy)).multilineTextAlignment(.center)
            Text("RJ Love \(app.newerVersion ?? "") wartet in TestFlight auf dich. Du hast noch \(RJVersion.app). Am besten nutzt ihr beide dieselbe Version.").multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            Button { TestFlightLink.open(openURL); dismiss() } label: { Label("In TestFlight aktualisieren", systemImage: "arrow.down.app.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large).accessibilityIdentifier("update-testflight")
            Button("Später") { dismiss() }.foregroundStyle(.secondary)
        }.padding(26).background(LoveBackground()).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
enum TestFlightLink {
    /// Opens RJ Love inside TestFlight, or at least TestFlight itself.
    static func open(_ openURL: OpenURLAction) {
        openURL(URL(string: "itms-beta://beta.itunes.apple.com/v1/app/6853909215")!) { done in if !done { openURL(URL(string: "https://testflight.apple.com")!) } }
    }
}
