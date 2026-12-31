import SwiftUI

enum ProfileSettingsSection:String,CaseIterable {
    case sharing="Meine Freigaben",permissions="iOS-Berechtigungen",privacy="Privatsphäre & Verhalten",connection="Verbindung & Diagnose",storage="Gemeinsamer Speicher"
}

/// "Ich": my profile and every setting, grouped and searchable like the Settings app.
struct SettingsView: View {
    @Environment(AppState.self) private var app
    @AppStorage(Haptics.key) private var vibration = false
    @State private var query = ""
    @State private var logout = false
    @State private var picturing = false
    private var found: [FunctionEntry] { FunctionEntry.find(query) }
    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty { everything }
            else if found.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
            else { Section { ForEach(found) { entry in Button { app.open(entry.place) } label: { SettingsLine(title: entry.title, symbol: entry.symbol, tint: entry.tint) } } } }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(LoveBackground())
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Einstellungen und Funktionen")
        .chatReturn().sheet(isPresented: $picturing) { AvatarSheet() }.navigationTitle("Mein Profil").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Wirklich abmelden?", isPresented: $logout, titleVisibility: .visible) { Button("Abmelden", role: .destructive) { Task { await app.logout() } }; Button("Bleiben", role: .cancel) {} } message: { Text("Du kannst dich mit deinem bestehenden Zugang jederzeit wieder anmelden.") }
    }
    @ViewBuilder private var everything: some View {
        Section {
            HStack(spacing: 15) {
              Button { picturing = true } label: { PartnerAvatar(name: app.me?.displayName ?? "Du", size: 66, mine: true).overlay(alignment: .bottomTrailing) { Image(systemName: "camera.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 25, height: 25).background(LovePalette.pink, in: Circle()).overlay { Circle().strokeBorder(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2) } } }.buttonStyle(.borderless).accessibilityLabel("Profilbild ändern").accessibilityIdentifier("settings-avatar")
              Button { app.open(.status) } label: {
                HStack(spacing: 15) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.me?.displayName ?? "Dein Profil").font(.title2.weight(.semibold)).foregroundStyle(Color.primary)
                        Text(app.myStatus?.visibleStatus ?? "Status und Ruhe").font(.subheadline).foregroundStyle(Color.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        if let rest = app.myStatus?.rest { Label("Ruhe bis " + CalmText.clock(rest.until), systemImage: "moon.fill").font(.caption.weight(.semibold)).foregroundStyle(LovePalette.violet) }
                        WatchApartLine(watch: app.myStatus?.watch).font(.caption)
                    }
                    Spacer(minLength: 0); Text("Ändern").font(.subheadline).foregroundStyle(LovePalette.pink)
                }.contentShape(Rectangle())
              }.buttonStyle(.borderless).accessibilityIdentifier("settings-status")
            }.padding(.vertical, 4)
            if AvatarStore.shared.suggestion != nil { AvatarSuggestionCard().listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
        }
        Section("Allgemein") {
            line(.setting(.start), SettingsPage.start.title, SettingsPage.start.symbol, SettingsPage.start.tint, app.startPage.startTitle)
            Toggle(isOn: $vibration) { SettingsLine(title: "Vibration", symbol: "iphone.radiowaves.left.and.right", tint: LovePalette.coral, arrow: false) }.tint(.green).accessibilityIdentifier("settings-vibration")
            page(.backup); page(.watch)
        }
        Section("Chat") { page(.events); page(.look); page(.speech); page(.chatStorage); page(.ai) }
        Section("Freigaben & Mitteilungen") { page(.sharing); page(.privacy); page(.permissions); page(.delivery); action(.live) }
        Section("Mein Alltag") { action(.health); action(.homeKit); action(.documents); action(.airplay); action(.home); page(.home) }
        Section("Konto & Server") { page(.account); page(.storage); page(.connection); page(.policy) }
        Section("App") { line(.action(.updates), "App aktualisieren", "arrow.down.app.fill", LovePalette.violet, RJVersion.app); page(.news); page(.capabilities); page(.setup) }
        Section { Button("Von diesem iPhone abmelden", role: .destructive) { logout = true }.frame(maxWidth: .infinity) } footer: { Text("RJ Love \(RJVersion.app) · Ein sicherer kleiner Platz für euch zwei.").frame(maxWidth: .infinity).padding(.top, 6) }
    }
    private func page(_ page: SettingsPage) -> some View { line(.setting(page), page.title, page.symbol, page.tint) }
    private func action(_ action: HomeQuickAction) -> some View { line(.action(action), action.full, action.symbol, action.tint) }
    private func line(_ place: AppPlace, _ title: String, _ symbol: String, _ tint: Color, _ value: String? = nil) -> some View { Button { app.open(place) } label: { SettingsLine(title: title, symbol: symbol, tint: tint, value: value) }.accessibilityIdentifier("settings-" + title) }
}

/// A row as in iOS Settings: a small coloured square, the name, and what is chosen.
struct SettingsLine: View {
    let title: String, symbol: String, tint: Color
    var value: String? = nil
    var arrow = true
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30).background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
            Text(title).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            if let value { Text(value).foregroundStyle(Color.secondary).lineLimit(1) }
            if arrow { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel)) }
        }.contentShape(Rectangle())
    }
}

struct SettingsPageView: View {
    let page: SettingsPage
    var body: some View {
        switch page {
        case .start: StartPageSettings()
        case .events: ChatEventSettings()
        case .home: HomeEditorView(pushed: true)
        case .look: ChatLookView().chatReturn()
        case .watch: WatchSettingsView()
        case .chatStorage: ChatStorageView()
        case .speech: SpeechSettingsView()
        case .backup: SettingsBackupView()
        case .ai: ChatGPTAccountView()
        case .sharing: ProfileSettingsDetailView(section: .sharing)
        case .privacy: ProfileSettingsDetailView(section: .privacy)
        case .permissions: ProfileSettingsDetailView(section: .permissions)
        case .connection: ProfileSettingsDetailView(section: .connection)
        case .storage: ProfileSettingsDetailView(section: .storage)
        case .delivery: DeliveryCenterView()
        case .policy: PrivacyView()
        case .capabilities: CapabilitiesView()
        case .account: AccountView()
        case .setup, .news: EmptyView()  // shown full screen, see AppState.open
        }
    }
}

extension HomeQuickAction { var startTitle: String { self == .messenger ? "Chat" : self == .home ? "Übersicht" : self == .studio ? "Furzstudio" : self == .map ? "Karte" : full } }

struct StartPageSettings: View {
    @Environment(AppState.self) private var app
    var body: some View {
        List {
            Section {
                ForEach(AppState.startPages) { page in
                    Button { app.choose(start: page); Haptics.selection() } label: {
                        HStack { SettingsLine(title: page.startTitle, symbol: page.symbol, tint: page.tint, arrow: false); if app.startPage == page { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(LovePalette.pink) } }
                    }.accessibilityAddTraits(app.startPage == page ? .isSelected : []).accessibilityIdentifier("start-" + page.rawValue)
                }
            } footer: { Text("Gilt nur für dich und bleibt auch nach Updates so. Den Chat erreichst du auf jeder Seite über das Symbol oben rechts.") }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Womit die App startet").navigationBarTitleDisplayMode(.inline)
    }
}

struct ChatEventSettings: View {
    @State private var chat = ChatStore.shared
    @Environment(AppState.self) private var app
    var body: some View {
        List {
            Section {
                ForEach(ChatEventGroup.allCases) { group in
                    Toggle(isOn: Binding(get: { !chat.hiddenEvents.contains(group.rawValue) }, set: { chat.show(group, $0) })) { SettingsLine(title: group.title, symbol: group.symbol, tint: group.tint, arrow: false) }.tint(.green)
                }
            } header: { Text("Als kleine Karte im Verlauf") } footer: { Text("Gilt nur für dich. Ausgeblendetes bleibt an seinem Platz erhalten und ist sofort wieder da, wenn du es einschaltest. Private Tagebuchseiten erscheinen nie im Chat.") }
            if app.features?.chatEventsEnabled != true { Section { Label("Karten im Chat erscheinen, sobald euer Server auf 13.0.0 aktualisiert ist.", systemImage: "server.rack").font(.footnote).foregroundStyle(.secondary) } }
        }.scrollContentBackground(.hidden).background(LoveBackground()).chatReturn().navigationTitle("Ereignisse im Chat").navigationBarTitleDisplayMode(.inline)
    }
}
