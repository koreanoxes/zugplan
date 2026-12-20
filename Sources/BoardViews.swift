import SwiftUI

// MARK: - Главный экран табло

struct BoardHomeView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var showPicker = false
    @State private var selected: Stop?

    var body: some View {
        List {
            Section {
                Button {
                    showPicker = true
                } label: {
                    Label("Найти станцию", systemImage: "magnifyingglass")
                }
            }

            if !favorites.stops.isEmpty {
                Section("Избранное") {
                    ForEach(favorites.stops, id: \.key) { stop in
                        stopButton(stop, icon: "star.fill")
                    }
                    .onDelete { favorites.removeFavorites(at: $0) }
                }
            }

            if !favorites.recents.isEmpty {
                Section("Недавние") {
                    ForEach(favorites.recents, id: \.key) { stop in
                        stopButton(stop, icon: "clock")
                    }
                }
            }
        }
        .navigationTitle("Табло")
        .sheet(isPresented: $showPicker) {
            StationPickerView(title: "Станция") { selected = $0 }
                .environmentObject(favorites)
        }
        .navigationDestination(item: $selected) { stop in
            DeparturesView(stop: stop)
        }
    }

    private func stopButton(_ stop: Stop, icon: String) -> some View {
        Button {
            favorites.addRecent(stop)
            selected = stop
        } label: {
            HStack {
                Image(systemName: icon).foregroundStyle(.tint)
                Text(stop.displayName).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - Отправления

struct DeparturesView: View {
    let stop: Stop

    @EnvironmentObject private var favorites: FavoritesStore
    @State private var departures: [Departure] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var lastUpdate: Date?

    var body: some View {
        List {
            if let errorText { ErrorRow(text: errorText) }
            ForEach(departures) { DepartureRow(departure: $0) }
            if let lastUpdate {
                Text("Обновлено в \(lastUpdate.hm) · автообновление раз в минуту")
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
                ContentUnavailableView("Нет отправлений", systemImage: "clock",
                                       description: Text("В ближайшие 90 минут ничего не уходит."))
            }
        }
        .navigationTitle(stop.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(stop)
                } label: {
                    Image(systemName: favorites.isFavorite(stop) ? "star.fill" : "star")
                }
            }
        }
        .refreshable { await load() }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func load() async {
        guard let id = stop.id else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            departures = try await APIClient.shared.departures(stopID: id)
            errorText = nil
            lastUpdate = Date()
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
            TimeLabel(planned: departure.plannedWhen, actual: departure.when,
                      delay: departure.delay, cancelled: isCancelled)
                .frame(width: 60, alignment: .leading)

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

            Spacer()

            PlatformText(actual: departure.platform, planned: departure.plannedPlatform)
        }
        .padding(.vertical, 2)
    }
}
