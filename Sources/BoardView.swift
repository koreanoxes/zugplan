import SwiftUI

/// Вкладка «Табло»: поиск станции, сохранённые и недавние.
struct BoardView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var showPicker = false
    @State private var selected: Stop?

    var body: some View {
        List {
            Section {
                Button {
                    showPicker = true
                } label: {
                    Label("Станция или остановка", systemImage: "magnifyingglass")
                        .foregroundStyle(.secondary)
                }
            }

            if !favorites.stops.isEmpty {
                Section("Сохранённые") {
                    ForEach(favorites.stops, id: \.key) { stop in
                        Button { open(stop) } label: { StationRow(stop: stop, icon: "bookmark.fill") }
                    }
                }
            }

            if !favorites.recents.isEmpty {
                Section("Недавние") {
                    ForEach(favorites.recents, id: \.key) { stop in
                        Button { open(stop) } label: { StationRow(stop: stop, icon: "clock") }
                    }
                }
            }
        }
        .buttonStyle(.pressRow)
        .animation(.snappy, value: favorites.stops.map(\.key))
        .animation(.snappy, value: favorites.recents.map(\.key))
        .navigationTitle("Табло")
        .sheet(isPresented: $showPicker) {
            StationPickerView(title: "Станция") { selected = $0 }
                .environmentObject(favorites)
        }
        .navigationDestination(item: $selected) { stop in
            StationView(stop: stop)
        }
    }

    private func open(_ stop: Stop) {
        favorites.addRecent(stop)
        selected = stop
    }
}
