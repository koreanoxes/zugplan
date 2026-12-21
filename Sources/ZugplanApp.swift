import SwiftUI

@main
struct ZugplanApp: App {
    @StateObject private var favorites = FavoritesStore()
    @StateObject private var appState = AppState()
    @StateObject private var tracking = TrackingStore()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("textSize") private var textSize = TextSize.compact.rawValue
    @AppStorage(Theme.accentKey) private var accent = AccentChoice.blue.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(favorites)
                .environmentObject(appState)
                .environmentObject(tracking)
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
    @EnvironmentObject private var tracking: TrackingStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TabView(selection: $app.tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(AppTab.home)

            NavigationStack { BoardView() }
                .tabItem { Label("Табло", systemImage: "clock.fill") }
                .tag(AppTab.board)

            NavigationStack { TrackingView() }
                .tabItem { Label("Слежу", systemImage: "bell.fill") }
                .badge(tracking.items.count)
                .tag(AppTab.tracking)

            NavigationStack { SavedView() }
                .tabItem { Label("Сохранённое", systemImage: "bookmark.fill") }
                .tag(AppTab.saved)

            NavigationStack { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        // «Уменьшение движения» в iPhone отключает наши анимации
        .transaction { if reduceMotion { $0.animation = nil } }
        .task {
            await LiveActivityManager.endFinished()
            tracking.refresh()
            // пока приложение открыто — раз в 30 с подталкивать остров к следующей пересадке
            while !Task.isCancelled {
                await LiveActivityManager.advance()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                tracking.refresh()
                // ПК мог быть выключен, когда включали поездку
                Task { await PCSync.shared.push() }
            }
        }
    }
}
