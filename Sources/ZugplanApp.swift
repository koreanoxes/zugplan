import SwiftUI

@main
struct ZugplanApp: App {
    @StateObject private var favorites = FavoritesStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(favorites)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { JourneySearchView() }
                .tabItem { Label("Маршрут", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }

            NavigationStack { BoardHomeView() }
                .tabItem { Label("Табло", systemImage: "clock.arrow.circlepath") }

            NavigationStack { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape") }
        }
    }
}
