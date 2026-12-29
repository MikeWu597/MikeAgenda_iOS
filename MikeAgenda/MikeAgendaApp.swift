import SwiftUI

@main
struct MikeAgendaApp: App {
    @StateObject private var sessionService = SessionService.shared
    @StateObject private var settingsService = SettingsService.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sessionService)
                .environmentObject(settingsService)
                .preferredColorScheme(settingsService.effectiveColorScheme)
                .onOpenURL { url in
                    guard url.scheme?.lowercased() == "mikeagenda", url.host?.lowercased() == "refresh",
                          sessionService.isAuthenticated else { return }
                    Task { await CourseListViewModel.shared.refreshFromWidget() }
                }
                #if !targetEnvironment(macCatalyst)
                .modifier(AlarmRootModifier())
                #endif
        }
    }
}
