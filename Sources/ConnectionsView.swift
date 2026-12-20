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
                    Text("\(query.isArrival ? "Прибытие" : "Отправление") \(query.date.ruShortDateTime)\(query.regionalOnly ? " · только региональный" : "")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if earlierRef != nil && !journeys.isEmpty {
                Section { pagerButton("Раньше", icon: "chevron.up") { await loadMore(earlier: true) } }
            }
            // Каждая поездка — отдельный блок, чтобы они не сливались
            ForEach(journeys) { journey in
                Section {
                    NavigationLink {
                        JourneyDetailView(journey: journey)
                    } label: {
                        ConnectionRow(journey: journey)
                    }
                    .listRowBackground(RoutePhotoBackground(from: query.from, to: query.to))
                }
            }
            if laterRef != nil && !journeys.isEmpty {
                Section { pagerButton("Позже", icon: "chevron.down") { await loadMore(earlier: false) } }
            }

            if let errorText {
                Section { ErrorRow(text: errorText) }
            }
        }
        .listSectionSpacing(12)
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

    private func pagerButton(_ title: String, icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: icon)
                .font(.body.weight(.semibold))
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
        VStack(alignment: .leading, spacing: 12) {
            // Время
            HStack(alignment: .top, spacing: 8) {
                TimeStack(planned: first?.plannedDeparture ?? journey.plannedDeparture,
                          actual: first?.departure ?? journey.departure,
                          realtime: first?.realtime ?? false,
                          cancelled: journey.isCancelled, large: true)
                Text("–").font(.title3.weight(.semibold))
                TimeStack(planned: last?.plannedArrival ?? journey.plannedArrival,
                          actual: last?.arrival ?? journey.arrival,
                          realtime: last?.realtime ?? false,
                          cancelled: journey.isCancelled, large: true)
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(durationText(journey.duration))
                        .font(.body.weight(.medium))
                    Label(journey.changes == 0 ? "прямой" : "\(journey.changes)",
                          systemImage: "arrow.left.arrow.right")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // Пропорции маршрута цветом транспорта
            RouteBar(journey: journey)

            // Откуда / куда с путём
            HStack(alignment: .firstTextBaseline) {
                Text(first?.origin?.displayName ?? "")
                    .lineLimit(1)
                if let p = first?.departurePlatform ?? first?.plannedDeparturePlatform {
                    Text("· Пл. \(p)").foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(last?.destination?.displayName ?? "")
                    .lineLimit(1)
                    .multilineTextAlignment(.trailing)
            }
            .font(.subheadline)

            // Линии
            ViewThatFits(in: .horizontal) {
                badges(limit: 6)
                badges(limit: 3)
                badges(limit: 2)
            }

            if journey.isCancelled {
                Label("Поездка невозможна: рейс отменён", systemImage: "xmark.octagon.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.late)
            } else if hasWarnings {
                Label("Есть сообщения о сбоях", systemImage: "exclamationmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 10)
    }

    private func badges(limit: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(journey.rideLegs.prefix(limit))) { leg in
                LineBadge(line: leg.line)
            }
            if journey.rideLegs.count > limit {
                Text("+\(journey.rideLegs.count - limit)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
