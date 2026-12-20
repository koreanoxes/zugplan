import Foundation
import SwiftUI

/// Избранные и недавние станции, хранятся локально в UserDefaults.
final class FavoritesStore: ObservableObject {
    @Published private(set) var stops: [Stop] = []
    @Published private(set) var recents: [Stop] = []

    // v2: id станций теперь от MOTIS, старые (db-rest) не подходят
    private let favoritesKey = "favoriteStops.v2"
    private let recentsKey = "recentStops.v2"
    private let defaults = UserDefaults.standard

    init() {
        stops = load(favoritesKey)
        recents = load(recentsKey)
    }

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
        save(recents, recentsKey)
    }

    private func load(_ key: String) -> [Stop] {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([Stop].self, from: data) else { return [] }
        return list
    }

    private func save(_ list: [Stop], _ key: String) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }
}
