import SwiftUI

/// Вкладка «Сохранённое»: маршруты и станции, свайп влево — удалить.
struct SavedView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var activeQuery: JourneyQuery?
    @State private var selectedStop: Stop?

    var body: some View {
        List {
            if !favorites.savedRoutes.isEmpty {
                Section("Маршруты") {
                    ForEach(favorites.savedRoutes, id: \.key) { route in
                        Button {
                            activeQuery = JourneyQuery(from: route.from, to: route.to, date: Date(),
                                                       isArrival: false, regionalOnly: false)
                        } label: {
                            RouteRow(route: route, icon: "heart.fill")
                                .padding(.horizontal, -12)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { favorites.removeSavedRoutes(at: $0) }
                }
            }

            if !favorites.stops.isEmpty {
                Section("Станции") {
                    ForEach(favorites.stops, id: \.key) { stop in
                        Button {
                            selectedStop = stop
                        } label: {
                            StationRow(stop: stop, icon: "heart.fill")
                                .padding(.horizontal, -10)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { favorites.removeFavorites(at: $0) }
                }
            }
        }
        .overlay {
            if favorites.savedRoutes.isEmpty && favorites.stops.isEmpty {
                ContentUnavailableView("Пока пусто", systemImage: "heart",
                                       description: Text("Нажмите ♥ на экране поездок или станции, чтобы сохранить."))
            }
        }
        .navigationTitle("Сохранённое")
        .navigationDestination(item: $activeQuery) { query in
            ConnectionsView(query: query)
        }
        .navigationDestination(item: $selectedStop) { stop in
            StationView(stop: stop)
        }
    }
}
