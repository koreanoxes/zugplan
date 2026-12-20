import SwiftUI

private enum PickerTarget: String, Identifiable {
    case from, to
    var id: String { rawValue }
}

/// Вкладка «Поиск»: откуда, куда, когда.
struct HomeView: View {
    @EnvironmentObject private var favorites: FavoritesStore
    @EnvironmentObject private var app: AppState

    @State private var date = Date()
    @State private var useNow = true
    @State private var isArrival = false
    @State private var picker: PickerTarget?
    @State private var activeQuery: JourneyQuery?

    private var canSearch: Bool { app.from != nil && app.to != nil }

    var body: some View {
        List {
            Section {
                stationRow(label: "Откуда", stop: app.from, target: .from, showSwap: false)
                stationRow(label: "Куда", stop: app.to, target: .to, showSwap: true)
            }

            Section {
                Picker("Время", selection: $isArrival) {
                    Text("Отправление").tag(false)
                    Text("Прибытие").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Toggle("Сейчас", isOn: $useNow)
                if !useNow {
                    DatePicker("Когда", selection: $date)
                }
            }

            Section {
                Button(action: search) {
                    Text("Найти")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(.white)
                }
                .disabled(!canSearch)
                .listRowBackground(canSearch ? Theme.accent : Color(.systemGray3))
            }

            if !favorites.recentRoutes.isEmpty {
                Section("Недавние") {
                    ForEach(favorites.recentRoutes, id: \.key) { route in
                        Button {
                            app.from = route.from
                            app.to = route.to
                            activeQuery = JourneyQuery(from: route.from, to: route.to, date: Date(),
                                                       isArrival: false, regionalOnly: false)
                        } label: {
                            RouteRow(route: route, icon: "clock.arrow.circlepath")
                        }
                    }
                }
            }
        }
        .navigationTitle("Поиск")
        .sheet(item: $picker) { target in
            StationPickerView(title: target == .from ? "Откуда" : "Куда") { stop in
                if target == .from { app.from = stop } else { app.to = stop }
            }
            .environmentObject(favorites)
        }
        .navigationDestination(item: $activeQuery) { query in
            ConnectionsView(query: query)
        }
    }

    private func stationRow(label: String, stop: Stop?, target: PickerTarget, showSwap: Bool) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(stop?.displayName ?? "Станция или остановка")
                .foregroundStyle(stop == nil ? .tertiary : .primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if showSwap {
                Button {
                    let tmp = app.from
                    app.from = app.to
                    app.to = tmp
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.borderless)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { picker = target }
    }

    private func search() {
        guard let from = app.from, let to = app.to else { return }
        favorites.addRecentRoute(from, to)
        activeQuery = JourneyQuery(from: from, to: to, date: useNow ? Date() : date,
                                   isArrival: isArrival, regionalOnly: false)
    }
}
