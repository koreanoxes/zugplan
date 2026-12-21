import SwiftUI
import MapKit

/// Табло отправлений станции.
struct StationView: View {
    let stop: Stop

    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    @State private var departures: [Departure] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var lastUpdate: Date?
    private struct OpenTrip: Hashable {
        let tripId: String
        let line: Line?
    }

    @State private var openTrip: OpenTrip?
    @State private var showMap = false
    @State private var arrivals = false

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = stop.latitude, let lon = stop.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var body: some View {
        List {
            StationPhotoHeader(stop: stop)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            Picker("", selection: $arrivals) {
                Text("Отправление").tag(false)
                Text("Прибытие").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            if let errorText {
                ErrorRow(text: errorText)
            }
            ForEach(departures) { dep in
                if let tripId = dep.tripId {
                    Button { openTrip = OpenTrip(tripId: tripId, line: dep.line) } label: {
                        HStack(spacing: 8) {
                            DepartureRow(departure: dep)
                            RowChevron()
                        }
                        .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.press)
                } else {
                    DepartureRow(departure: dep)
                }
            }
            if let lastUpdate {
                Text("Обновлено в \(lastUpdate.hm)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay {
            if isLoading && departures.isEmpty {
                ProgressView()
            } else if lastUpdate != nil && departures.isEmpty && errorText == nil {
                ContentUnavailableView(arrivals ? "Нет прибытий" : "Нет отправлений", systemImage: "clock",
                                       description: Text("Ближайших рейсов не найдено."))
            }
        }
        .navigationTitle(stop.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(stop)
                } label: {
                    ToggleSymbol(on: favorites.isFavorite(stop), name: "bookmark")
                }
                Menu {
                    Button {
                        app.from = stop
                        app.tab = .home
                    } label: { Label("Маршрут отсюда", systemImage: "arrow.up.right") }
                    Button {
                        app.to = stop
                        app.tab = .home
                    } label: { Label("Маршрут сюда", systemImage: "arrow.down.right") }
                    if coordinate != nil {
                        Button { showMap = true } label: { Label("Показать на карте", systemImage: "map") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .navigationDestination(item: $openTrip) { t in
            TripView(tripId: t.tripId, line: t.line, highlight: stop)
        }
        .sheet(isPresented: $showMap) { mapSheet }
        .refreshable { await load() }
        .task(id: arrivals) {
            withAnimation(.snappy) { departures = [] }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    @ViewBuilder
    private var mapSheet: some View {
        if let c = coordinate {
            NavigationStack {
                Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 800,
                                                                longitudinalMeters: 800))) {
                    Marker(stop.displayName, systemImage: "tram.fill", coordinate: c)
                        .tint(Theme.accent)
                }
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(stop.displayName)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { showMap = false }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Пешком") {
                            if let u = URL(string: "https://maps.apple.com/?daddr=\(c.latitude),\(c.longitude)&dirflg=w") {
                                openURL(u)
                            }
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        guard let id = stop.id else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await APIClient.shared.departures(stopID: id, arrivals: arrivals)
            if Task.isCancelled { return }
            withAnimation(.snappy) {
                departures = list
                errorText = nil
                lastUpdate = Date()
            }
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
    }
}

struct DepartureRow: View {
    let departure: Departure

    private var isCancelled: Bool { departure.cancelled == true }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TimeStack(planned: departure.plannedWhen, actual: departure.when,
                      realtime: departure.realtime, cancelled: isCancelled)
                .frame(width: 56, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                LineBadge(line: departure.line)
                Text(departure.direction ?? "")
                    .font(.subheadline)
                    .lineLimit(2)
                    .strikethrough(isCancelled)
                if let warning = departure.remarks?.first(where: \.isImportant) {
                    Text(warning.displayText)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            PlatformBadge(actual: departure.platform, planned: departure.plannedPlatform,
                          realtime: departure.realtime)
        }
        .padding(.vertical, 4)
    }
}
