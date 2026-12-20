import SwiftUI

struct ConnectionsView: View {
    @EnvironmentObject private var favorites: FavoritesStore

    @State private var query: JourneyQuery
    @State private var journeys: [Journey] = []
    @State private var earlierRef: String?
    @State private var laterRef: String?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var loaded = false

    init(query: JourneyQuery) {
        _query = State(initialValue: query)
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(query.from.displayName) → \(query.to.displayName)")
                        .font(.headline)
                    Text("\(query.isArrival ? "Прибытие" : "Отправление") \(query.date.formatted(date: .abbreviated, time: .shortened))\(query.regionalOnly ? " · только региональный" : "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                if earlierRef != nil && !journeys.isEmpty {
                    pagerButton("Раньше") { await loadMore(earlier: true) }
                }
                ForEach(journeys) { journey in
                    NavigationLink {
                        JourneyDetailView(journey: journey)
                    } label: {
                        ConnectionRow(journey: journey)
                    }
                    .listRowBackground(RoutePhotoBackground(from: query.from, to: query.to))
                }
                if laterRef != nil && !journeys.isEmpty {
                    pagerButton("Позже") { await loadMore(earlier: false) }
                }
            }

            if let errorText {
                Section { ErrorRow(text: errorText) }
            }
        }
        .overlay {
            if isLoading && journeys.isEmpty {
                ProgressView()
            } else if loaded && journeys.isEmpty && errorText == nil {
                ContentUnavailableView("Нет поездок", systemImage: "tram",
                                       description: Text("Попробуйте другое время."))
            }
        }
        .navigationTitle("Поездки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Toggle("Только региональный транспорт", isOn: Binding(
                        get: { query.regionalOnly },
                        set: { newValue in
                            query.regionalOnly = newValue
                            Task { await load() }
                        }))
                } label: {
                    Image(systemName: query.regionalOnly
                          ? "line.3.horizontal.decrease.circle.fill"
                          : "line.3.horizontal.decrease.circle")
                }
                Button {
                    favorites.toggleSavedRoute(query.from, query.to)
                } label: {
                    Image(systemName: favorites.isSavedRoute(query.from, query.to) ? "bookmark.fill" : "bookmark")
                }
            }
        }
        .refreshable { await load() }
        .task { if !loaded { await load() } }
    }

    private func pagerButton(_ title: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .disabled(isLoading)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false; loaded = true }
        do {
            let r = try await APIClient.shared.journeys(query)
            journeys = r.journeys
            earlierRef = r.earlierRef
            laterRef = r.laterRef
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func loadMore(earlier: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let r: JourneysResponse
            if earlier {
                r = try await APIClient.shared.journeys(query, earlierThan: earlierRef)
            } else {
                r = try await APIClient.shared.journeys(query, laterThan: laterRef)
            }
            let known = Set(journeys.map(\.id))
            let fresh = r.journeys.filter { !known.contains($0.id) }
            if earlier {
                journeys = fresh + journeys
                earlierRef = r.earlierRef
            } else {
                journeys += fresh
                laterRef = r.laterRef
            }
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Одна строка в списке поездок
struct ConnectionRow: View {
    let journey: Journey

    private var first: Leg? { journey.rideLegs.first }
    private var last: Leg? { journey.rideLegs.last }

    private var hasWarnings: Bool {
        journey.legs.contains { ($0.remarks ?? []).contains(where: \.isImportant) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                TimeStack(planned: first?.plannedDeparture ?? journey.plannedDeparture,
                          actual: first?.departure ?? journey.departure,
                          realtime: first?.realtime ?? false,
                          cancelled: journey.isCancelled, large: true)
                Text("–").font(.headline)
                TimeStack(planned: last?.plannedArrival ?? journey.plannedArrival,
                          actual: last?.arrival ?? journey.arrival,
                          realtime: last?.realtime ?? false,
                          cancelled: journey.isCancelled, large: true)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(durationText(journey.duration))
                        .font(.subheadline)
                    Text(journey.changes == 0 ? "без пересадок" : "пересадок: \(journey.changes)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 4) {
                ForEach(Array(journey.rideLegs.prefix(3))) { leg in
                    LineBadge(line: leg.line)
                }
                if journey.rideLegs.count > 3 {
                    Text("+\(journey.rideLegs.count - 3)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let p = first?.departurePlatform ?? first?.plannedDeparturePlatform {
                    Text("Пл. \(p)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if journey.isCancelled {
                Text("Поездка невозможна: рейс отменён")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.late)
            } else if hasWarnings {
                Label("Есть сообщения о сбоях", systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 6)
    }
}
