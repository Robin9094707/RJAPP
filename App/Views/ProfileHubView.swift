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
        .confirmationDialog("Wirklich abmelden?", isPresented: $logout, titleVisibility: .visible) { Button("Abmelden", role: .destructive) { Task { await app.logout() } }; Button("Bleiben", role: .cancel) {} } message: { Text("Deine Anmeldung wird auch aus deinem iCloud-Schlüsselbund gelöscht. Mit deinem Benutzernamen und Passwort kannst du dich jederzeit wieder anmelden.") }
    }
    @ViewBuilder private var everything: some View {
        Section {
            HStack(spacing: 15) {
              Button { picturing = true } label: { PartnerAvatar(name: app.me?.displayName ?? "Du", size: 66, mine: true).overlay(alignment: .bottomTrailing) { Image(systemName: "camera.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).frame(width: 25, height: 25).background(LovePalette.pink, in: Circle()).overlay { Circle().strokeBorder(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2) } } }.buttonStyle(.borderless).accessibilityLabel("Profilbild ändern").accessibilityIdentifier("settings-avatar")
              Button { app.open(.status) } label: {
                HStack(spacing: 15) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.me?.displayName ?? "Dein Profil").font(.title2.weight(.semibold)).foregroundStyle(Color.primary)
                        Text(app.myStatus?.visibleStatus ?? "Info, Nickerchen, Notiz und Ruhe").font(.subheadline).foregroundStyle(Color.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        if let nap = app.myStatus?.napping { Label(nap.byWatch ? "Schläft laut Uhr" : (nap.kind == "rest" ? "Ruhepause" : "Nickerchen") + " bis " + CalmText.clock(nap.end), systemImage: "moon.zzz.fill").font(.caption.weight(.semibold)).foregroundStyle(LovePalette.violet) }
                        else if let rest = app.myStatus?.rest { Label("Ruhe bis " + CalmText.clock(rest.until), systemImage: "moon.fill").font(.caption.weight(.semibold)).foregroundStyle(LovePalette.violet) }
                        WatchApartLine(watch: app.myStatus?.watch).font(.caption)
                    }
                    Spacer(minLength: 0); Text("Ändern").font(.subheadline).foregroundStyle(LovePalette.pink)
                }.contentShape(Rectangle())
              }.buttonStyle(.borderless).accessibilityIdentifier("settings-status")
            }.padding(.vertical, 4)
            if AvatarStore.shared.suggestion != nil { AvatarSuggestionCard().listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
        }
        Section("Allgemein") {
            Toggle(isOn: $vibration) { SettingsLine(title: "Vibration", symbol: "iphone.radiowaves.left.and.right", tint: LovePalette.coral, arrow: false) }.tint(.green).accessibilityIdentifier("settings-vibration")
            page(.icon); page(.home); page(.backup); page(.watch)
        }
        Section("Chat") { page(.events); page(.look); page(.speech); page(.chatStorage); page(.ai) }
        Section("Freigaben & Mitteilungen") { page(.sharing); page(.privacy); page(.permissions); page(.delivery); action(.live) }
        Section("Mein Alltag") { action(.health); action(.homeKit); action(.documents); action(.airplay) }
        Section("Konto & Server") { page(.account); page(.storage); page(.connection); page(.policy) }
        Section("App") { line(.action(.updates), "App aktualisieren", "arrow.down.app.fill", LovePalette.violet, RJVersion.app); page(.news); page(.capabilities); page(.setup) }
        Section { Button("Von diesem iPhone abmelden", role: .destructive) { logout = true }.frame(maxWidth: .infinity).accessibilityIdentifier("settings-logout") } footer: { Text("RJ Love \(RJVersion.app) · Ein sicherer kleiner Platz für euch zwei.").frame(maxWidth: .infinity).padding(.top, 6) }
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
    var body: some View { content }
    private var content: AnyView {
        switch page {
        case .icon: AnyView(AppIconPage())
        case .home: AnyView(HomeSettingsPage())
        case .events: AnyView(ChatEventSettings())
        case .look: AnyView(ChatLookView().chatReturn())
        case .watch: AnyView(WatchSettingsView())
        case .chatStorage: AnyView(ChatStorageView())
        case .speech: AnyView(SpeechSettingsView())
        case .backup: AnyView(SettingsBackupView())
        case .ai: AnyView(ChatGPTAccountView())
        case .sharing: AnyView(ProfileSettingsDetailView(section: .sharing))
        case .privacy: AnyView(ProfileSettingsDetailView(section: .privacy))
        case .permissions: AnyView(ProfileSettingsDetailView(section: .permissions))
        case .connection: AnyView(ProfileSettingsDetailView(section: .connection))
        case .storage: AnyView(ProfileSettingsDetailView(section: .storage))
        case .delivery: AnyView(DeliveryCenterView())
        case .policy: AnyView(PrivacyView())
        case .capabilities: AnyView(CapabilitiesView())
        case .account: AnyView(AccountView())
        case .setup, .news: AnyView(EmptyView())  // shown full screen, see AppState.open
        }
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
