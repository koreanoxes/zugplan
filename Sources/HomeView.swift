import SwiftUI

private enum PickerTarget: String, Identifiable {
    case from, to
    var id: String { rawValue }
}

/// Вкладка «Поиск»: приветствие, карточка поиска, сохранённые станции, недавние маршруты.
struct HomeView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var app: AppState

    @State private var date = Date()
    @State private var useNow = true
    @State private var swapTurns = 0.0
    @State private var isArrival = false
    @State private var picker: PickerTarget?
    @State private var activeQuery: JourneyQuery?
    @State private var openStation: Stop?

    private var canSearch: Bool { app.from != nil && app.to != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                greeting.appearIn(0)
                searchCard.appearIn(1)
                if !favorites.stops.isEmpty { savedStations.appearIn(2) }
                if !favorites.recentRoutes.isEmpty { recentRoutes.appearIn(3) }
            }
            .animation(.snappy, value: favorites.stops.map(\.key))
            .animation(.snappy, value: favorites.recentRoutes.map(\.key))
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Поиск")
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $picker) { target in
            StationPickerView(title: target == .from ? "Откуда" : "Куда") { stop in
                if target == .from { app.from = stop } else { app.to = stop }
            }
            .environmentObject(favorites)
        }
        .navigationDestination(item: $activeQuery) { query in
            ConnectionsView(query: query)
        }
        .navigationDestination(item: $openStation) { stop in
            StationView(stop: stop)
        }
    }

    // MARK: Приветствие

    private var greeting: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .leading, spacing: 4) {
                Text(ctx.date.formatted(Date.FormatStyle(locale: Locale(identifier: "ru_RU"))
                    .weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(greetingText(ctx.date))
                    .font(.largeTitle.weight(.bold))
            }
            .padding(.top, 12)
        }
    }

    private func greetingText(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: return "Доброе утро"
        case 12..<18: return "Добрый день"
        case 18..<23: return "Добрый вечер"
        default: return "Доброй ночи"
        }
    }

    // MARK: Карточка поиска

    private var searchCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                VStack(spacing: 4) {
                    Circle().stroke(Color.secondary, lineWidth: 2).frame(width: 10, height: 10)
                    DottedConnector().frame(width: 2, height: 30)
                    Circle().fill(Theme.accent).frame(width: 10, height: 10)
                }
                VStack(spacing: 0) {
                    stationField("Откуда", app.from, .from)
                    Divider()
                    stationField("Куда", app.to, .to)
                }
                Button {
                    withAnimation(.snappy) {
                        let tmp = app.from
                        app.from = app.to
                        app.to = tmp
                        swapTurns += 180
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(swapTurns))
                        .frame(width: 40, height: 40)
                        .background(Theme.accent.opacity(0.12), in: Circle())
                }
                .buttonStyle(.press)
            }

            HStack(spacing: 8) {
                Menu {
                    Picker("", selection: $isArrival) {
                        Label("Отправление", systemImage: "arrow.up.right").tag(false)
                        Label("Прибытие", systemImage: "arrow.down.right").tag(true)
                    }
                } label: {
                    chip(icon: isArrival ? "arrow.down.right" : "arrow.up.right",
                         text: isArrival ? "Прибытие" : "Отправление")
                }
                .menuStyle(.button)
                .buttonStyle(.press)
                Button {
                    withAnimation(.snappy) { useNow.toggle() }
                } label: {
                    chip(icon: "clock", text: useNow ? "Сейчас" : "Выбрать время", active: !useNow)
                }
                .buttonStyle(.press)
                Spacer(minLength: 0)
            }
            if !useNow {
                DatePicker("Когда", selection: $date)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button(action: search) {
                Label("Найти поездки", systemImage: "magnifyingglass")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(canSearch ? Theme.accent : Color(.systemGray3),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .animation(.easeInOut(duration: 0.25), value: canSearch)
            }
            .buttonStyle(.press)
            .disabled(!canSearch)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func stationField(_ label: String, _ stop: Stop?, _ target: PickerTarget) -> some View {
        Button {
            picker = target
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(stop?.displayName ?? "Станция или остановка")
                    .font(.body.weight(stop == nil ? .regular : .semibold))
                    .foregroundStyle(stop == nil ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                    .animation(.snappy, value: stop?.key)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }

    private func chip(icon: String, text: String, active: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy, value: icon)
            Text(text).font(.subheadline.weight(.medium)).rolling(text)
        }
        .foregroundStyle(active ? Theme.accent : Color.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(active ? Theme.accent.opacity(0.12) : Color(.tertiarySystemFill), in: Capsule())
    }

    // MARK: Сохранённые станции

    private var savedStations: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Мои станции")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(favorites.stops, id: \.key) { stop in
                        Button { openStation = stop } label: {
                            StationTile(stop: stop)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
        }
    }

    // MARK: Недавние

    private var recentRoutes: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Недавние поездки")
            VStack(spacing: 10) {
                ForEach(favorites.recentRoutes.prefix(6), id: \.key) { route in
                    Button {
                        app.from = route.from
                        app.to = route.to
                        favorites.addRecentRoute(route.from, route.to)
                        activeQuery = JourneyQuery(from: route.from, to: route.to, date: Date(),
                                                   isArrival: false, regionalOnly: false)
                    } label: {
                        RouteRow(route: route, icon: "clock.arrow.circlepath")
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(RoutePhotoBackground(from: route.from, to: route.to))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.bold))
            .padding(.leading, 2)
    }

    private func search() {
        guard let from = app.from, let to = app.to else { return }
        favorites.addRecentRoute(from, to)
        activeQuery = JourneyQuery(from: from, to: to, date: useNow ? Date() : date,
                                   isArrival: isArrival, regionalOnly: false)
    }
}

/// Плитка сохранённой станции с фото
private struct StationTile: View {
    let stop: Stop

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(.secondarySystemGroupedBackground)
            FadedStationPhoto(stop: stop, leading: false, strength: 1)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                ProductIcons(products: stop.products)
                Text(stop.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(10)
        }
        .frame(width: 150, height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
