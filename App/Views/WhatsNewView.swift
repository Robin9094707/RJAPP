import SwiftUI

struct WhatsNewFeature: Identifiable {
    let id: String
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
}

/// One-time welcome for a new app version. Shown once per installed version (`rjlove.changelog-seen`).
struct WhatsNewView: View {
    @Environment(AppState.self) private var app

    static let features: [WhatsNewFeature] = [
        WhatsNewFeature(id: "tab", symbol: "dock.rectangle", tint: LovePalette.pink, title: "Euer Chat hat einen eigenen Tab",
                        detail: "Unten auf „Chat“ tippen, schon seid ihr da. Neue Nachrichten stehen als Zahl am Tab. Wünsche, Unsere Zeit und Gefühle bleiben unter „Für uns“."),
        WhatsNewFeature(id: "voice", symbol: "mic.fill", tint: LovePalette.coral, title: "Sprachnachrichten wie gewohnt",
                        detail: "Mikrofon halten und loslassen zum Senden. Nach oben wischen stellt die Aufnahme fest, dann könnt ihr sie vorher anhören."),
        WhatsNewFeature(id: "speech", symbol: "text.quote", tint: LovePalette.violet, title: "Aus Stimme wird Text",
                        detail: "Mit einem OpenAI-Schlüssel für euch beide steht der Text direkt unter der Sprachnachricht, und ihr könnt diktieren. Einrichten unter Profil › Sprache zu Text."),
        WhatsNewFeature(id: "widget", symbol: "bubble.left.fill", tint: LovePalette.blue, title: "Euer Chat als Widget",
                        detail: "Die letzten Nachrichten auf dem Home-Bildschirm. Antippen öffnet den Chat, das Mikrofon startet gleich die Aufnahme."),
        WhatsNewFeature(id: "chat", symbol: "bubble.left.and.bubble.right.fill", tint: LovePalette.blue, title: "Schreiben, wie ihr es mögt",
                        detail: "Jede Nachricht lange drücken: Reaktionen, Antworten, Effekte. Dazu Sticker, GIFs und Sprachnachrichten. Eigene Nachrichten könnt ihr eine Stunde lang bearbeiten oder für beide löschen."),
        WhatsNewFeature(id: "effects", symbol: "sparkles", tint: LovePalette.pink, title: "Effekte mit Gefühl",
                        detail: "Senden gedrückt halten: Geheimtinte, Konfetti, Feuerwerk, Küsse und mehr. Farben und Hintergrund ändern sich sofort bei euch beiden."),
        WhatsNewFeature(id: "share", symbol: "square.and.arrow.up.fill", tint: LovePalette.violet, title: "Alles teilen",
                        detail: "Mehrere Fotos, Videos, Dateien und Orte auf einmal, auch direkt aus anderen Apps über „Teilen“. Abgebrochene Uploads laufen weiter."),
        WhatsNewFeature(id: "audio", symbol: "airpods.pro", tint: LovePalette.cyan, title: "Was hörst du gerade?",
                        detail: "Seht, ob der andere AirPods oder ein Bluetooth-Gerät nutzt und wie laut. Funk kommt darüber höchstens mit 40 Prozent an. Das könnt ihr ändern."),
        WhatsNewFeature(id: "home", symbol: "square.grid.2x2.fill", tint: LovePalette.coral, title: "Passt zu eurem Bildschirm",
                        detail: "Icon und Widgets sehen jetzt auch transparent, dunkel und eingefärbt sauber aus.")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                hero
                VStack(spacing: 10) {
                    ForEach(Self.features) { featureRow($0) }
                }
                Label("Eure Daten, Anmeldungen, Aufnahmen und Einstellungen bleiben unverändert erhalten.", systemImage: "lock.shield.fill")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 36).padding(.bottom, 24)
            .frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { continueButton }
        .background(LoveBackground())
        .interactiveDismissDisabled()
        .accessibilityIdentifier("rj-whats-new")
    }

    private var hero: some View {
        VStack(spacing: 16) {
            Image("LaunchMark").shadow(color: .black.opacity(0.18), radius: 16, y: 8).accessibilityHidden(true)
            Text("Unser neuer\nMessenger.").font(.loveDisplay(38, weight: .heavy)).multilineTextAlignment(.center)
            Text("RJ Love \(RJVersion.app) bringt euch noch näher zusammen.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func featureRow(_ feature: WhatsNewFeature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            LoveIcon(symbol: feature.symbol, tint: feature.tint, size: 42)
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title).font(.headline)
                Text(feature.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .loveCard()
        .accessibilityElement(children: .combine)
    }

    private var continueButton: some View {
        VStack(spacing: 8) {
            Button {
                Haptics.impact(.soft)
                app.didReadChangelog()
                // iOS asks once whether RJ Love may see that a Focus is on.
                Task { try? await Task.sleep(for: .seconds(1)); await FocusService.shared.request(); app.queuePresenceUpload(force: true) }
            } label: {
                Text("Los geht’s").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
            }
            .buttonStyle(.glassProminent).tint(LovePalette.pink).controlSize(.large)
            .accessibilityIdentifier("whats-new-continue")
            Text("Alle neuen Funktionen brauchen Server 12.1.0").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, LoveMetrics.screenPadding).padding(.top, 12).padding(.bottom, 8)
        .frame(maxWidth: 620).frame(maxWidth: .infinity)
        .background(.bar)
    }
}

/// The splash content. The mark sits exactly where the system launch screen draws `LaunchMark`
/// on the same `LaunchBackground` color (full screen, ignoring safe areas), so the hand-over is seamless.
struct LoveSplashContent: View {
    var message: String?
    var showsTitle = true
    var beat: CGFloat = 1
    var glow: Double = 0
    var ring: CGFloat = 1
    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Circle()
                .fill(RadialGradient(colors: [LovePalette.blush.opacity(0.55), LovePalette.pink.opacity(0.18), .clear], center: .center, startRadius: 20, endRadius: 190))
                .frame(width: 380, height: 380)
                .opacity(glow)
            Circle()
                .strokeBorder(LovePalette.pink.opacity(0.45), lineWidth: 2)
                .frame(width: 150, height: 150)
                .scaleEffect(ring)
                .opacity(glow * Double(max(0, 2.2 - ring)) / 1.2)
            Image("LaunchMark")
                .shadow(color: LovePalette.plum.opacity(0.28), radius: 22, y: 12)
                .scaleEffect(beat)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("RJ Love").font(.loveDisplay(30, weight: .semibold))
                Text("Nur für euch zwei").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            .offset(y: showsTitle ? 120 : 132)
            .opacity(showsTitle ? 1 : 0)
            VStack {
                Spacer()
                if let message {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(message).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center)
                    }.padding(.horizontal, 32).padding(.bottom, 56)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("RJ Love lädt. " + (message ?? ""))
    }
}

/// 7.0 opening: the mark beats once like a heart (with a soft glow and a ring of light), the name
/// rises underneath, then the whole splash opens towards you and reveals the app.
/// Skipped at once for an emergency recording; a plain fade with Reduce Motion.
struct LoveSplashOverlay: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = true
    @State private var titleShown = false
    @State private var beat: CGFloat = 1
    @State private var glow = 0.0
    @State private var ring: CGFloat = 1
    @State private var opening = false
    @State private var hearts = 0
    var body: some View {
        ZStack {
            if visible {
                ZStack {
                    LoveSplashContent(message: nil, showsTitle: titleShown, beat: beat, glow: glow, ring: ring)
                    LoveHeartBurst(trigger: hearts, tint: LovePalette.pink).offset(y: -20)
                }
                .scaleEffect(opening ? 1.18 : 1)
                .opacity(opening ? 0 : 1)
                .transition(.identity)
            }
        }
        .allowsHitTesting(visible && !opening)
        .task {
            let start = Date.now
            if app.pendingQuickCapture != nil { visible = false; return }
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.3)) { titleShown = true }
            } else {
                try? await Task.sleep(for: .milliseconds(120))
                withAnimation(.easeOut(duration: 0.16)) { beat = 1.08; glow = 1 }
                withAnimation(.easeOut(duration: 0.9)) { ring = 2.2 }
                Haptics.impact(.soft)
                try? await Task.sleep(for: .milliseconds(160))
                withAnimation(.easeInOut(duration: 0.14)) { beat = 0.97 }
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.easeOut(duration: 0.14)) { beat = 1.045 }
                hearts += 1
                Haptics.impact(.light)
                try? await Task.sleep(for: .milliseconds(140))
                withAnimation(.spring(duration: 0.45, bounce: 0.25)) { beat = 1; titleShown = true }
            }
            while !Task.isCancelled {
                let elapsed = Date.now.timeIntervalSince(start)
                if app.pendingQuickCapture != nil { break }
                if app.phase != .restoring && elapsed > 0.6 { break }
                // A tapped notification wants its page, not a picture.
                if app.phase != .restoring && (app.pendingNotificationRoute != nil || app.notificationDestination != nil || !app.path.isEmpty) { break }
                if elapsed > 4 { break }
                try? await Task.sleep(for: .milliseconds(50))
            }
            if reduceMotion || app.pendingQuickCapture != nil {
                withAnimation(.easeOut(duration: 0.25)) { visible = false }
            } else {
                withAnimation(.easeIn(duration: 0.28)) { opening = true }
                try? await Task.sleep(for: .milliseconds(300))
                visible = false
            }
        }
    }
}

/// Shown while a slow session restore continues after the splash: the same calm picture plus progress.
struct LoveLaunchView: View {
    let message: String
    var body: some View { LoveSplashContent(message: message) }
}
