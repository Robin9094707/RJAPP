import SwiftUI

@main
struct RJLoveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .tint(LovePalette.pink)
                .buttonBorderShape(.capsule)
                .toggleStyle(LoveSwitchStyle())
                .onOpenURL { url in
                    if url.scheme?.lowercased() == "rjlove" {
                        appState.handleDeepLink(url)
                        Task { await appState.syncNow(showErrors: false) }
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if SealedLaunch.recover() { appState = AppState() }
                // Resume independently of a still-finishing health/server sync.
                CinemaCoordinator.shared.setForeground(true)
                ChatStore.shared.reconnect(); SurpriseStage.shared.look()
                ChatUploadKeeper.shared.returned()
                appState.nearby.resumeForeground()
                Task { await appState.refreshNearbySearch() }
                Task { await appState.activate(); SurroundingsService.shared.whenActive(app: appState) }
                Task { await appState.returnToRadio() }
            case .inactive:
                appState.prepareToLeaveForeground()
                ChatUploadKeeper.shared.leaving()
            case .background:
                CinemaCoordinator.shared.setForeground(false)
                appState.deactivateForeground()
            default:
                break
            }
        }
    }
}

