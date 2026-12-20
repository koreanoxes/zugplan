import SwiftUI

private enum PickerTarget: String, Identifiable {
    case from, to
    var id: String { rawValue }
}

struct HomeView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var app: AppState

    @State private var date = Date()
    @State private var isArrival = false
    @State private var picker: PickerTarget?
    @State private var activeQuery: JourneyQuery?
    @State private var selectedStop: Stop?

    private var canSearch: Bool { app.from != nil && app.to != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 0) {
                    HeroHeader()
                    plannerCard
                        .padding(.horizontal, 16)
                        .padding(.top, -78)
                }
                recentRoutesSection
                stationsSection
            }
            .padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.page)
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
        .navigationDestination(item: $selectedStop) { stop in
            StationView(stop: stop)
        }
    }

    // MARK: Планировщик

    private var plannerCard: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .trailing) {
                VStack(spacing: 8) {
                    stationField(label: "Откуда", stop: app.from, icon: "smallcircle.filled.circle") { picker = .from }
                    stationField(label: "Куда", stop: app.to, icon: "mappin.circle.fill") { picker = .to }
                }
                Button {
                    let tmp = app.from
                    app.from = app.to
                    app.to = tmp
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.body.weight(.bold))
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                        .overlay(Circle().stroke(Color(.separator), lineWidth: 1))
                }
                .padding(.trailing, 12)
            }

            Picker("Время", selection: $isArrival) {
                Text("Отправление").tag(false)
                Text("Прибытие").tag(true)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 8) {
                HStack {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                        .labelsHidden()
                }
                Spacer(minLength: 0)
                HStack {
                    Image(systemName: "clock").foregroundStyle(.secondary)
                    DatePicker("Время", selection: $date, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                Button("Сейчас") { date = Date() }
                    .font(.subheadline.weight(.semibold))
            }

            Button(action: search) {
                Label("Найти маршруты", systemImage: "magnifyingglass")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(canSearch ? Theme.accent : Color.gray.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canSearch)
        }
        .card()
    }

    private func stationField(label: String, stop: Stop?, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(stop?.displayName ?? "Выберите станцию")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(stop == nil ? .secondary : .primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 56)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func search() {
        guard let from = app.from, let to = app.to else { return }
        favorites.addRecentRoute(from, to)
        activeQuery = JourneyQuery(from: from, to: to, date: date, isArrival: isArrival, regionalOnly: false)
    }

    // MARK: Недавние маршруты

    @ViewBuilder
    private var recentRoutesSection: some View {
        if !favorites.recentRoutes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Недавние маршруты")
                VStack(spacing: 0) {
                    let routes = Array(favorites.recentRoutes.prefix(4))
                    ForEach(Array(routes.enumerated()), id: \.element.key) { index, route in
                        Button {
                            app.from = route.from
                            app.to = route.to
                            activeQuery = JourneyQuery(from: route.from, to: route.to, date: Date(),
                                                       isArrival: false, regionalOnly: false)
                        } label: {
                            RouteRow(route: route, icon: "clock.arrow.circlepath")
                        }
                        .buttonStyle(.plain)
                        if index < routes.count - 1 { Divider() }
                    }
                }
                .card(padding: 4)
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Мои станции

    private var stationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Мои станции")
                .padding(.horizontal, 16)
            if favorites.stops.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "heart.circle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.accent)
                    Text("Откройте станцию на вкладке «Табло» и нажмите ♥ — она появится здесь.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(favorites.stops, id: \.key) { stop in
                            Button { selectedStop = stop } label: {
                                StationTile(stop: stop)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

// MARK: - Шапка

struct HeroHeader: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            // декоративный поезд и рельсы
            Image(systemName: "train.side.front.car")
                .font(.system(size: 170, weight: .light))
                .foregroundStyle(.white.opacity(0.13))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: 30, y: -40)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "tram.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 32, height: 32)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("Zugplan").font(.title3.bold())
                }
                Spacer().frame(height: 18)
                Text("Куда поедем?")
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text("Поезда, S-Bahn, трамваи и автобусы по всей Германии")
                    .font(.subheadline)
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 66)
        }
        .frame(height: 320)
    }
}

// MARK: - Строки и плитки

struct RouteRow: View {
    let route: SavedRoute
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(.secondary)
            Text(route.from.displayName).lineLimit(1)
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
            Text(route.to.displayName).lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

struct StationTile: View {
    let stop: Stop

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            StationArtwork(cornerRadius: 12, symbolSize: 34)
                .frame(height: 86)
            Text(stop.displayName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true)
            ProductIcons(products: stop.products)
        }
        .frame(width: 150)
        .card(padding: 10)
    }
}
