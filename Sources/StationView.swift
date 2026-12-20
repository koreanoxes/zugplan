import SwiftUI
import MapKit

private enum StationTab: String, CaseIterable, Identifiable {
    case overview = "Обзор"
    case departures = "Отправления"
    case map = "Карта"
    var id: String { rawValue }
}

struct StationView: View {
    let stop: Stop

    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    @State private var departures: [Departure] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var lastUpdate: Date?
    @State private var tab: StationTab = .overview

    private var coordinate: CLLocationCoordinate2D? {
        guard let lat = stop.latitude, let lon = stop.longitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var platforms: [String] {
        let all = Set(departures.compactMap { $0.platform ?? $0.plannedPlatform })
        return all.sorted { a, b in
            if let x = Int(a), let y = Int(b) { return x < y }
            return a < b
        }
    }

    private var platformsText: String {
        guard let first = platforms.first, let last = platforms.last else { return "—" }
        return first == last ? first : "\(first) – \(last)"
    }

    private var platformChanges: Int { departures.filter { platformChanged($0.platform, $0.plannedPlatform) }.count }
    private var cancellations: Int { departures.filter { $0.cancelled == true }.count }

    private var shareText: String {
        var text = stop.displayName
        if let c = coordinate {
            text += "\nhttps://maps.apple.com/?ll=\(c.latitude),\(c.longitude)"
        }
        return text
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                hero

                Picker("Раздел", selection: $tab) {
                    ForEach(StationTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch tab {
                case .overview: overview
                case .departures: departuresCard(all: true)
                case .map: mapCard(height: 380, interactive: true)
                }
            }
            .padding(16)
        }
        .background(Theme.page)
        .navigationTitle(stop.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
                Button {
                    favorites.toggle(stop)
                } label: {
                    Image(systemName: favorites.isFavorite(stop) ? "heart.fill" : "heart")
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

    // MARK: Шапка

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Theme.accent, Theme.accentDeep],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "building.columns.fill")
                .font(.system(size: 120))
                .foregroundStyle(.white.opacity(0.13))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .offset(x: -10, y: 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(stop.displayName)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .lineLimit(2)
                HStack(spacing: 10) {
                    Text(platforms.isEmpty ? "Станция" : "Станция · путей: \(platforms.count)")
                        .font(.subheadline)
                        .opacity(0.9)
                    Spacer()
                    ProductIcons(products: stop.products)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.white, in: Capsule())
                }
            }
            .foregroundStyle(.white)
            .padding(18)
        }
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: Обзор

    private var overview: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(title: "Ближайшие отправления", actionTitle: "Все", action: { tab = .departures })
            departuresCard(all: false)

            HStack(spacing: 12) {
                InfoTile(icon: "signpost.right.fill", color: Theme.accent,
                         title: "Пути", value: platformsText, subtitle: "по текущему табло")
                InfoTile(icon: "exclamationmark.triangle.fill", color: .orange,
                         title: "Изменения",
                         value: platformChanges == 0 && cancellations == 0 ? "нет" : "\(platformChanges + cancellations)",
                         subtitle: "смен пути: \(platformChanges), отмен: \(cancellations)")
            }

            SectionHeader(title: "Как добраться")
            mapCard(height: 160, interactive: false)

            HStack(spacing: 12) {
                actionButton("Маршрут отсюда", icon: "arrow.up.right.circle.fill") {
                    app.from = stop
                    app.tab = .home
                }
                actionButton("Маршрут сюда", icon: "arrow.down.right.circle.fill") {
                    app.to = stop
                    app.tab = .home
                }
            }
        }
    }

    private func actionButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }

    // MARK: Отправления

    @ViewBuilder
    private func departuresCard(all: Bool) -> some View {
        let list = all ? departures : Array(departures.prefix(5))
        VStack(spacing: 0) {
            if let errorText {
                ErrorRow(text: errorText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            }
            if departures.isEmpty && isLoading {
                ProgressView().padding()
            } else if departures.isEmpty && lastUpdate != nil && errorText == nil {
                Text("Ближайших отправлений не найдено")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding()
            }
            ForEach(Array(list.enumerated()), id: \.offset) { index, d in
                DepartureRow(departure: d)
                if index < list.count - 1 { Divider() }
            }
            if all, let lastUpdate {
                Text("Обновлено в \(lastUpdate.hm) · автообновление раз в минуту")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 10)
            }
        }
        .card(padding: 12)
    }

    // MARK: Карта

    @ViewBuilder
    private func mapCard(height: CGFloat, interactive: Bool) -> some View {
        if let c = coordinate {
            VStack(spacing: 10) {
                Map(initialPosition: .region(MKCoordinateRegion(center: c,
                                                                latitudinalMeters: 700,
                                                                longitudinalMeters: 700))) {
                    Marker(stop.displayName, systemImage: "tram.fill", coordinate: c)
                        .tint(Theme.accent)
                }
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .allowsHitTesting(interactive)

                HStack(spacing: 10) {
                    mapLink("Открыть в Картах", icon: "map.fill",
                            url: "https://maps.apple.com/?ll=\(c.latitude),\(c.longitude)&q=\(encodedName)")
                    mapLink("Пешком сюда", icon: "figure.walk",
                            url: "https://maps.apple.com/?daddr=\(c.latitude),\(c.longitude)&dirflg=w")
                }
            }
            .card(padding: 10)
        } else {
            Text("Координаты станции неизвестны")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .card()
        }
    }

    private var encodedName: String {
        stop.displayName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
    }

    private func mapLink(_ title: String, icon: String, url: String) -> some View {
        Button {
            if let u = URL(string: url) { openURL(u) }
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Загрузка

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

// MARK: - Элементы

struct InfoTile: View {
    let icon: String
    let color: Color
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(color)
                Text(title).font(.subheadline.weight(.semibold))
            }
            Text(value)
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }
}

struct DepartureRow: View {
    let departure: Departure

    private var isCancelled: Bool { departure.cancelled == true }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            TimeLabel(planned: departure.plannedWhen, actual: departure.when,
                      delay: nil, cancelled: isCancelled)
                .frame(width: 50, alignment: .leading)

            LineBadge(line: departure.line)
                .fixedSize()

            VStack(alignment: .leading, spacing: 2) {
                Text(departure.direction ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .strikethrough(isCancelled)
                PlatformText(actual: departure.platform, planned: departure.plannedPlatform)
                if let warning = departure.remarks?.first(where: \.isImportant) {
                    Text(warning.displayText)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            StatusPill(status: .forDeparture(departure))
        }
        .padding(.vertical, 9)
    }
}
