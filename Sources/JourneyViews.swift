import SwiftUI

// MARK: - Поиск маршрута

private enum PickerTarget: String, Identifiable {
    case from, to
    var id: String { rawValue }
}

struct JourneySearchView: View {
    @EnvironmentObject private var favorites: FavoritesStore

    @State private var from: Stop?
    @State private var to: Stop?
    @State private var date = Date()
    @State private var isArrival = false
    @AppStorage("regionalOnly") private var regionalOnly = false

    @State private var picker: PickerTarget?
    @State private var showResults = false

    var body: some View {
        Form {
            Section {
                stationButton(label: "Откуда", stop: from) { picker = .from }
                stationButton(label: "Куда", stop: to) { picker = .to }
                Button {
                    let tmp = from
                    from = to
                    to = tmp
                } label: {
                    Label("Поменять местами", systemImage: "arrow.up.arrow.down")
                }
            }

            Section {
                Picker("Время", selection: $isArrival) {
                    Text("Отправление").tag(false)
                    Text("Прибытие").tag(true)
                }
                .pickerStyle(.segmented)
                DatePicker("Когда", selection: $date)
                Button("Сейчас") { date = Date() }
            }

            Section {
                Toggle("Только региональный транспорт", isOn: $regionalOnly)
            } footer: {
                Text("Без ICE / IC / EC — удобно для Deutschlandticket.")
            }

            Section {
                Button {
                    showResults = true
                } label: {
                    Label("Найти маршруты", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                        .bold()
                }
                .disabled(from == nil || to == nil)
            }
        }
        .navigationTitle("Маршрут")
        .sheet(item: $picker) { target in
            StationPickerView(title: target == .from ? "Откуда" : "Куда") { stop in
                if target == .from { from = stop } else { to = stop }
            }
            .environmentObject(favorites)
        }
        .navigationDestination(isPresented: $showResults) {
            if let from, let to {
                JourneyListView(query: JourneyQuery(from: from, to: to, date: date,
                                                    isArrival: isArrival, regionalOnly: regionalOnly))
            }
        }
    }

    private func stationButton(label: String, stop: Stop?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(label).foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                Text(stop?.displayName ?? "Выбрать станцию")
                    .foregroundStyle(stop == nil ? .secondary : .primary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - Список маршрутов

struct JourneyListView: View {
    let query: JourneyQuery

    @State private var journeys: [Journey] = []
    @State private var earlierRef: String?
    @State private var laterRef: String?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var loaded = false

    var body: some View {
        List {
            if earlierRef != nil && !journeys.isEmpty {
                Button {
                    Task { await loadMore(earlier: true) }
                } label: {
                    Label("Раньше", systemImage: "chevron.up").frame(maxWidth: .infinity)
                }
                .disabled(isLoading)
            }

            ForEach(journeys) { journey in
                NavigationLink {
                    JourneyDetailView(journey: journey)
                } label: {
                    JourneyRow(journey: journey)
                }
            }

            if laterRef != nil && !journeys.isEmpty {
                Button {
                    Task { await loadMore(earlier: false) }
                } label: {
                    Label("Позже", systemImage: "chevron.down").frame(maxWidth: .infinity)
                }
                .disabled(isLoading)
            }

            if let errorText { ErrorRow(text: errorText) }
        }
        .overlay {
            if isLoading && journeys.isEmpty {
                ProgressView("Ищем маршруты…")
            } else if loaded && journeys.isEmpty && errorText == nil {
                ContentUnavailableView("Маршрутов нет", systemImage: "tram",
                                       description: Text("Попробуйте другое время или станции."))
            }
        }
        .navigationTitle("\(query.from.displayName) → \(query.to.displayName)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if !loaded { await load() } }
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

struct JourneyRow: View {
    let journey: Journey

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                TimeLabel(planned: journey.plannedDeparture, actual: journey.departure,
                          delay: journey.departureDelay, cancelled: journey.isCancelled)
                Image(systemName: "arrow.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                TimeLabel(planned: journey.plannedArrival, actual: journey.arrival,
                          delay: journey.arrivalDelay, cancelled: journey.isCancelled)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(durationText(journey.duration)).font(.subheadline.bold())
                    Text(journey.changes == 0 ? "без пересадок" : "пересадок: \(journey.changes)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 4) {
                ForEach(Array(journey.rideLegs.prefix(5))) { leg in
                    LineBadge(line: leg.line)
                }
                if journey.rideLegs.count > 5 {
                    Text("…").foregroundStyle(.secondary)
                }
                Spacer()
                if let amount = journey.price?.amount {
                    Text(amount, format: .currency(code: journey.price?.currency ?? "EUR"))
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
            }
            if journey.legs.contains(where: { ($0.remarks ?? []).contains(where: \.isImportant) }) {
                Label("Есть сообщения о нарушениях", systemImage: "exclamationmark.bubble")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Детали маршрута

struct JourneyDetailView: View {
    let journey: Journey

    var body: some View {
        List {
            ForEach(journey.legs) { leg in
                if leg.isWalking {
                    Section {
                        Label(walkText(leg), systemImage: "figure.walk")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        LegDetail(leg: leg)
                    } header: {
                        HStack {
                            LineBadge(line: leg.line)
                            if let d = leg.direction {
                                Text("→ \(d)").textCase(nil).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(durationText(journey.duration))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func walkText(_ leg: Leg) -> String {
        if leg.origin?.key == leg.destination?.key {
            return "Пересадка"
        }
        var text = "Пешком до \(leg.destination?.displayName ?? "")"
        if let d = leg.distance { text += " · \(d) м" }
        return text
    }
}

private struct LegDetail: View {
    let leg: Leg

    private var intermediate: [Stopover] {
        let all = leg.stopovers ?? []
        guard all.count > 2 else { return [] }
        return Array(all.dropFirst().dropLast())
    }

    var body: some View {
        StopLine(time: TimeLabel(planned: leg.plannedDeparture, actual: leg.departure,
                                 delay: leg.departureDelay, cancelled: leg.isCancelled),
                 name: leg.origin?.displayName ?? "",
                 platform: PlatformText(actual: leg.departurePlatform, planned: leg.plannedDeparturePlatform),
                 bold: true)

        if !intermediate.isEmpty {
            DisclosureGroup("Промежуточные остановки: \(intermediate.count)") {
                ForEach(Array(intermediate.enumerated()), id: \.offset) { _, s in
                    StopLine(time: TimeLabel(planned: s.plannedDeparture ?? s.plannedArrival,
                                             actual: s.departure ?? s.arrival,
                                             delay: s.departureDelay ?? s.arrivalDelay,
                                             cancelled: s.cancelled == true),
                             name: s.stop?.displayName ?? "",
                             platform: PlatformText(actual: s.departurePlatform ?? s.arrivalPlatform, planned: nil),
                             bold: false)
                }
            }
            .font(.subheadline)
        }

        StopLine(time: TimeLabel(planned: leg.plannedArrival, actual: leg.arrival,
                                 delay: leg.arrivalDelay, cancelled: leg.isCancelled),
                 name: leg.destination?.displayName ?? "",
                 platform: PlatformText(actual: leg.arrivalPlatform, planned: leg.plannedArrivalPlatform),
                 bold: true)

        ForEach(Array((leg.remarks ?? []).filter(\.isImportant).enumerated()), id: \.offset) { _, r in
            Label(r.displayText, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

private struct StopLine: View {
    let time: TimeLabel
    let name: String
    let platform: PlatformText
    let bold: Bool

    var body: some View {
        HStack(alignment: .top) {
            time.frame(width: 60, alignment: .leading)
            Text(name)
                .font(bold ? .body.bold() : .subheadline)
            Spacer()
            platform
        }
    }
}
