import Foundation
import SwiftUI

struct SavedRoute: Codable, Hashable {
    var from: Stop
    var to: Stop
    var key: String { from.key + "→" + to.key }
}

enum AppTab: Hashable {
    case home, board, tracking, saved, settings
}

/// Общее состояние: выбранная вкладка и станции в планировщике
/// (чтобы с экрана станции можно было нажать «Маршрут отсюда»).
final class AppState: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var from: Stop?
    @Published var to: Stop?
}

/// Избранные/недавние станции и маршруты, хранятся локально в UserDefaults.
final class FavoritesStore: ObservableObject {
    @Published private(set) var stops: [Stop] = []
    @Published private(set) var recents: [Stop] = []
    @Published private(set) var savedRoutes: [SavedRoute] = []
    @Published private(set) var recentRoutes: [SavedRoute] = []

    // v2: id станций от MOTIS, старые (db-rest) не подходят
    private let favoritesKey = "favoriteStops.v2"
    private let recentsKey = "recentStops.v2"
    private let savedRoutesKey = "savedRoutes.v2"
    private let recentRoutesKey = "recentRoutes.v2"
    private let defaults = UserDefaults.standard

    init() {
        stops = load(favoritesKey)
        recents = load(recentsKey)
        savedRoutes = load(savedRoutesKey)
        recentRoutes = load(recentRoutesKey)
    }

    // MARK: Станции

    func isFavorite(_ stop: Stop) -> Bool {
        stops.contains { $0.key == stop.key }
    }

    func toggle(_ stop: Stop) {
        if isFavorite(stop) {
            stops.removeAll { $0.key == stop.key }
        } else {
            stops.append(stop)
        }
        save(stops, favoritesKey)
    }

    func removeFavorites(at offsets: IndexSet) {
        stops.remove(atOffsets: offsets)
        save(stops, favoritesKey)
    }

    func addRecent(_ stop: Stop) {
        recents.removeAll { $0.key == stop.key }
        recents.insert(stop, at: 0)
        if recents.count > 8 { recents = Array(recents.prefix(8)) }
        save(recents, recentsKey)
    }

    func clearRecents() {
        recents = []
        recentRoutes = []
        save(recents, recentsKey)
        save(recentRoutes, recentRoutesKey)
    }

    // MARK: Маршруты

    func isSavedRoute(_ from: Stop, _ to: Stop) -> Bool {
        let key = SavedRoute(from: from, to: to).key
        return savedRoutes.contains { $0.key == key }
    }

    func toggleSavedRoute(_ from: Stop, _ to: Stop) {
        let route = SavedRoute(from: from, to: to)
        if isSavedRoute(from, to) {
            savedRoutes.removeAll { $0.key == route.key }
        } else {
            savedRoutes.append(route)
        }
        save(savedRoutes, savedRoutesKey)
    }

    func removeSavedRoutes(at offsets: IndexSet) {
        savedRoutes.remove(atOffsets: offsets)
        save(savedRoutes, savedRoutesKey)
    }

    func addRecentRoute(_ from: Stop, _ to: Stop) {
        let route = SavedRoute(from: from, to: to)
        recentRoutes.removeAll { $0.key == route.key }
        recentRoutes.insert(route, at: 0)
        if recentRoutes.count > 6 { recentRoutes = Array(recentRoutes.prefix(6)) }
        save(recentRoutes, recentRoutesKey)
    }

    // MARK: Хранение

    private func load<T: Decodable>(_ key: String) -> [T] {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([T].self, from: data) else { return [] }
        return list
    }

    private func save<T: Encodable>(_ list: [T], _ key: String) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }
}
