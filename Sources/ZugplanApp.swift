import SwiftUI

@main
struct ZugplanApp: App {
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var appState = AppState()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(favorites)
                .environmentObject(appState)
                .tint(Theme.accent)
                .preferredColorScheme(Appearance(rawValue: appearance)?.scheme)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        TabView(selection: $app.tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(AppTab.home)

            NavigationStack { BoardView() }
                .tabItem { Label("Табло", systemImage: "clock.fill") }
                .tag(AppTab.board)

            NavigationStack { SavedView() }
                .tabItem { Label("Сохранённое", systemImage: "bookmark.fill") }
                .tag(AppTab.saved)

            NavigationStack { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
    }
}
