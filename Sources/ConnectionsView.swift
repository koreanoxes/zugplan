import SwiftUI

enum ConnectionFilter: String, CaseIterable, Identifiable {
    case all = "Все"
    case longDistance = "ICE / IC"
    case regional = "Регионал"
    case bus = "Автобус"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "tram.fill"
        case .longDistance: return "train.side.front.car"
        case .regional: return "train.side.middle.car"
        case .bus: return "bus.fill"
        }
    }

    func matches(_ journey: Journey) -> Bool {
        switch self {
        case .all, .regional:
            return true
        case .longDistance:
            return journey.rideLegs.contains { $0.line?.product == "nationalExpress" || $0.line?.product == "national" }
        case .bus:
            return journey.rideLegs.contains { $0.line?.product == "bus" }
        }
    }
}

struct ConnectionsView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @Environment(\.dismiss) private var dismiss

    @State private var query: JourneyQuery
    @State private var filter: ConnectionFilter
    @State private var journeys: [Journey] = []
    @State private var earlierRef: String?
    @State private var laterRef: String?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var loaded = false

    init(query: JourneyQuery) {
        _query = State(initialValue: query)
        _filter = State(initialValue: query.regionalOnly ? .regional : .all)
    }

    private var visible: [Journey] { journeys.filter { filter.matches($0) } }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                headerCard
                filterChips

                if earlierRef != nil && !journeys.isEmpty {
                    pagerButton("Раньше", icon: "chevron.up") { await loadMore(earlier: true) }
                }

                ForEach(visible) { journey in
                    NavigationLink {
                        JourneyDetailView(journey: journey)
                    } label: {
                        ConnectionCard(journey: journey)
                    }
                    .buttonStyle(.plain)
                }

                if loaded && visible.isEmpty && !journeys.isEmpty {
                    Text("Среди загруженных поездок нет подходящих под фильтр. Попробуйте «Позже».")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }

                if laterRef != nil && !journeys.isEmpty {
                    pagerButton("Позже", icon: "chevron.down") { await loadMore(earlier: false) }
                }

                if let errorText {
                    ErrorRow(text: errorText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                }
            }
            .padding(16)
        }
        .background(Theme.page)
        .overlay {
            if isLoading && journeys.isEmpty {
                ProgressView("Ищем маршруты…")
            } else if loaded && journeys.isEmpty && errorText == nil {
                ContentUnavailableView("Маршрутов нет", systemImage: "tram",
                                       description: Text("Попробуйте другое время или станции."))
            }
        }
        .navigationTitle("Поездки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggleSavedRoute(query.from, query.to)
                } label: {
                    Image(systemName: favorites.isSavedRoute(query.from, query.to) ? "heart.fill" : "heart")
                }
            }
        }
        .refreshable { await load() }
        .task { if !loaded { await load() } }
        .onChange(of: filter) { _, newValue in
            let wantRegional = newValue == .regional
            if wantRegional != query.regionalOnly {
                query.regionalOnly = wantRegional
                Task { await load() }
            }
        }
    }

    // MARK: Шапка и фильтры

    private var headerCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(query.from.displayName)
                    Image(systemName: "arrow.right").font(.caption.bold())
                    Text(query.to.displayName)
                }
                .font(.headline)
                .lineLimit(1)
                Text("\(query.isArrival ? "Прибытие" : "Отправление") · \(query.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Label("Изменить", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.accent.opacity(0.12), in: Capsule())
            }
        }
        .card()
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ConnectionFilter.allCases) { f in
                    Button {
                        filter = f
                    } label: {
                        Label(f.rawValue, systemImage: f.icon)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundStyle(filter == f ? Color.white : Color.primary)
                            .background(filter == f ? Theme.accent : Theme.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func pagerButton(_ title: String, icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .disabled(isLoading)
    }

    // MARK: Загрузка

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

// MARK: - Карточка поездки

struct ConnectionCard: View {
    let journey: Journey

    private var firstRide: Leg? { journey.rideLegs.first }

    private var productsText: String {
        var names: [String] = []
        for leg in journey.rideLegs {
            if let n = productShortName(leg.line?.product), !names.contains(n) { names.append(n) }
        }
        return names.isEmpty ? "—" : names.joined(separator: " + ")
    }

    private var hasWarnings: Bool {
        journey.legs.contains { ($0.remarks ?? []).contains(where: \.isImportant) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(Array(journey.rideLegs.prefix(3))) { leg in
                    LineBadge(line: leg.line).fixedSize()
                }
                if journey.rideLegs.count > 3 {
                    Text("+\(journey.rideLegs.count - 3)")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                StatusPill(status: .forJourney(journey))
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTime(planned: journey.rideLegs.first?.plannedDeparture ?? journey.plannedDeparture,
                            actual: journey.rideLegs.first?.departure ?? journey.departure,
                            delay: journey.rideLegs.first?.departureDelay,
                            cancelled: journey.isCancelled)
                    Text(journey.legs.first?.origin?.displayName ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                VStack(spacing: 4) {
                    RouteLine()
                    Text(durationText(journey.duration))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
                VStack(alignment: .trailing, spacing: 2) {
                    BigTime(planned: journey.rideLegs.last?.plannedArrival ?? journey.plannedArrival,
                            actual: journey.rideLegs.last?.arrival ?? journey.arrival,
                            delay: journey.rideLegs.last?.arrivalDelay,
                            cancelled: journey.isCancelled,
                            alignment: .trailing)
                    Text(journey.legs.last?.destination?.displayName ?? "")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack {
                InfoChip(icon: "signpost.right.fill",
                         text: "Путь \(firstRide?.departurePlatform ?? firstRide?.plannedDeparturePlatform ?? "—")")
                Spacer(minLength: 4)
                InfoChip(icon: "arrow.left.arrow.right",
                         text: journey.changes == 0 ? "без пересадок" : "пересадок: \(journey.changes)")
                Spacer(minLength: 4)
                InfoChip(icon: "tram.fill", text: productsText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                if hasWarnings {
                    Label("Есть сообщения о сбоях", systemImage: "exclamationmark.bubble.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
                Spacer()
                HStack(spacing: 4) {
                    Text("Маршрут и остановки")
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .card()
    }
}
