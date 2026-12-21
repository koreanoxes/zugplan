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
    @State private var editing: EditTarget?
    @State private var opened: Journey?
    @State private var swapTurns = 0.0
    @State private var reloadTask: Task<Void, Never>?

    init(query: JourneyQuery) {
        _query = State(initialValue: query)
    }

    var body: some View {
        List {
            // Шапка: станции и время можно поменять прямо здесь
            Section {
                HStack(spacing: 12) {
                    VStack(spacing: 4) {
                        Circle().stroke(Color.secondary, lineWidth: 2).frame(width: 9, height: 9)
                        DottedConnector().frame(width: 2, height: 22)
                        Circle().fill(Theme.accent).frame(width: 9, height: 9)
                    }
                    VStack(spacing: 0) {
                        stationButton(query.from, target: .from)
                        Divider()
                        stationButton(query.to, target: .to)
                    }
                    Button {
                        let f = query.from
                        query.from = query.to
                        query.to = f
                        withAnimation(.snappy) { swapTurns += 180 }
                        reload()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .rotationEffect(.degrees(swapTurns))
                            .frame(width: 36, height: 36)
                            .background(Theme.accent.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.pressTinted)
                }

                HStack(spacing: 8) {
                    Menu {
                        Picker("", selection: Binding(get: { query.isArrival },
                                                      set: { query.isArrival = $0; reload() })) {
                            Label("Отправление", systemImage: "arrow.up.right").tag(false)
                            Label("Прибытие", systemImage: "arrow.down.right").tag(true)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(query.isArrival ? "Прибытие" : "Отправление")
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .font(.subheadline.weight(.medium))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.pressTinted)
                    Spacer(minLength: 4)
                    DatePicker("", selection: Binding(get: { query.date },
                                                      set: { query.date = $0; reloadDebounced() }))
                        .labelsHidden()
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                    Button("Сейчас") {
                        query.date = Date()
                        reload()
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.pressTinted)
                }
            }

            if earlierRef != nil && !journeys.isEmpty {
                Section { pagerButton("Раньше", icon: "chevron.up") { await loadMore(earlier: true) } }
            }
            // Каждая поездка — отдельный блок, чтобы они не сливались
            ForEach(journeys) { journey in
                Section {
                    Button { opened = journey } label: {
                        HStack(spacing: 10) {
                            ConnectionRow(journey: journey)
                            RowChevron()
                        }
                        .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.press)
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
                    ToggleSymbol(on: favorites.isSavedRoute(query.from, query.to), name: "bookmark")
                }
            }
        }
        .navigationDestination(isPresented: Binding(get: { opened != nil },
                                                    set: { if !$0 { opened = nil } })) {
            if let opened { JourneyDetailView(journey: opened) }
        }
        .sheet(item: $editing) { target in
            StationPickerView(title: target == .from ? "Откуда" : "Куда") { stop in
                if target == .from { query.from = stop } else { query.to = stop }
                reload()
            }
            .environmentObject(favorites)
        }
        .refreshable { await load() }
        .task { if !loaded { await load() } }
    }

    private enum EditTarget: String, Identifiable {
        case from, to
        var id: String { rawValue }
    }

    private func stationButton(_ stop: Stop, target: EditTarget) -> some View {
        Button {
            editing = target
        } label: {
            HStack {
                Text(stop.displayName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTinted)
    }

    private func reload() {
        favorites.addRecentRoute(query.from, query.to)
        reloadTask?.cancel()
        reloadTask = Task { await load() }
    }

    /// Колёсико даты дёргает значение много раз подряд — ждём, пока пользователь остановится
    private func reloadDebounced() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await load()
        }
    }

    private func pagerButton(_ title: String, icon: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Label(title, systemImage: icon)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressRow)
        .disabled(isLoading)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false; loaded = true }
        do {
            let r = try await APIClient.shared.journeys(query)
            if Task.isCancelled { return }
            withAnimation(.snappy) {
                journeys = r.journeys
                earlierRef = r.earlierRef
                laterRef = r.laterRef
                errorText = nil
            }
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
                withAnimation(.snappy) { journeys = fresh + journeys }
                earlierRef = r.earlierRef
            } else {
                withAnimation(.snappy) { journeys += fresh }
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
