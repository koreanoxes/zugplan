import SwiftUI

/// Вкладка «Табло»: поиск станции, избранные и недавние.
struct BoardView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var showPicker = false
    @State private var selected: Stop?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Button {
                    showPicker = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                        Text("Станция или остановка")
                        Spacer()
                    }
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                if !favorites.stops.isEmpty {
                    stationList(title: "Избранные", stops: favorites.stops, icon: "heart.fill")
                }
                if !favorites.recents.isEmpty {
                    stationList(title: "Недавние", stops: favorites.recents, icon: "clock")
                }
                if favorites.stops.isEmpty && favorites.recents.isEmpty {
                    ContentUnavailableView("Найдите станцию", systemImage: "clock.arrow.circlepath",
                                           description: Text("Табло отправлений с задержками и путями в реальном времени."))
                        .padding(.top, 40)
                }
            }
            .padding(16)
        }
        .background(Theme.page)
        .navigationTitle("Табло")
        .sheet(isPresented: $showPicker) {
            StationPickerView(title: "Станция") { selected = $0 }
                .environmentObject(favorites)
        }
        .navigationDestination(item: $selected) { stop in
            StationView(stop: stop)
        }
    }

    private func stationList(title: String, stops: [Stop], icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            VStack(spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.element.key) { index, stop in
                    Button {
                        favorites.addRecent(stop)
                        selected = stop
                    } label: {
                        StationRow(stop: stop, icon: icon)
                    }
                    .buttonStyle(.plain)
                    if index < stops.count - 1 { Divider().padding(.leading, 56) }
                }
            }
            .card(padding: 4)
        }
    }
}

struct StationRow: View {
    let stop: Stop
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(stop.displayName)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                ProductIcons(products: stop.products)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
