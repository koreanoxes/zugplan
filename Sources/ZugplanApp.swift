import SwiftUI

@main
struct ZugplanApp: App {
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var appState = AppState()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("textSize") private var textSize = TextSize.compact.rawValue
    @AppStorage(Theme.accentKey) private var accent = AccentChoice.blue.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(favorites)
                .environmentObject(appState)
                .tint((AccentChoice(rawValue: accent) ?? .blue).color)
                // пересобрать интерфейс, чтобы новый цвет применился везде
                .id(accent)
                .dynamicTypeSize((TextSize(rawValue: textSize) ?? .compact).range)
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
        .task { await LiveActivityManager.endFinished() }
    }
}
