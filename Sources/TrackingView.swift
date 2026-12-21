import SwiftUI

/// Вкладка «Слежу»: поездки, которые сейчас в Dynamic Island и на экране блокировки.
struct TrackingView: View {
    @EnvironmentObject private var tracking: TrackingStore
    @EnvironmentObject private var app: AppState
    @State private var note: String?

    var body: some View {
        List {
            if !tracking.items.isEmpty {
                Section {
                    ForEach(tracking.items) { item in
                        Group {
                            if let journey = TrackedJourneys.journey(for: item.attributes.journeyKey) {
                                NavigationLink {
                                    JourneyDetailView(journey: journey)
                                } label: {
                                    TrackedRow(item: item) { tracking.end(item) }
                                }
                            } else {
                                TrackedRow(item: item) { tracking.end(item) }
                            }
                        }
                            .swipeActions {
                                Button("Отключить", role: .destructive) { tracking.end(item) }
                            }
                    }
                } footer: {
                    Text((note.map { $0 + "\n" } ?? "") + "Эти поездки показываются в Dynamic Island и на экране блокировки. iOS сама убирает их примерно через 8 часов.")
                }

                Section {
                    Button("Отключить все", role: .destructive) { tracking.endAll() }
                        .buttonStyle(.pressTinted)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .overlay {
            if tracking.items.isEmpty {
                ContentUnavailableView {
                    Label("Ничего не отслеживается", systemImage: "bell.slash")
                } description: {
                    Text("Откройте поездку и нажмите 🔔 — она появится в Dynamic Island и здесь.")
                } actions: {
                    Button("Найти поездку") { app.tab = .home }
                        .buttonStyle(.pressTinted)
                }
            }
        }
        .navigationTitle("Слежу")
        .refreshable {
            // отдельная задача: перерисовка списка не должна отменить загрузку
            let ok = await Task { await tracking.reload() }.value
            note = ok ? "Обновлено в \(Date().hm)" : "Не всё удалось обновить. Проверьте интернет и потяните ещё раз."
        }
        .onAppear { tracking.refresh() }
    }
}

private struct TrackedRow: View {
    let item: TrackingStore.Item
    let onStop: () -> Void

    private var line: Line {
        Line(name: item.attributes.lineName, fullName: item.attributes.lineName,
             product: item.attributes.product, color: nil, textColor: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                LineBadge(line: line)
                if !item.attributes.direction.isEmpty {
                    Text("→ \(item.attributes.direction)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(action: onStop) {
                    Image(systemName: "bell.slash.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.late)
                        .frame(width: 34, height: 34)
                        .background(Theme.late.opacity(0.12), in: Circle())
                }
                .buttonStyle(.pressTinted)
                .accessibilityLabel("Отключить")
            }

            HStack(alignment: .top) {
                TimeStack(planned: item.state.plannedDeparture, actual: item.state.departure,
                          realtime: item.state.realtime, cancelled: item.state.cancelled, large: true)
                Text("–").font(.title3.weight(.semibold))
                TimeStack(planned: item.state.plannedArrival, actual: item.state.arrival,
                          realtime: item.state.realtime, cancelled: item.state.cancelled, large: true)
                Spacer(minLength: 6)
                if let p = item.state.platform {
                    Text("Пл. \(p)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.platform, in: RoundedRectangle(cornerRadius: 4))
                }
            }

            Text("\(item.attributes.fromName) → \(item.attributes.toName)")
                .font(.subheadline)
                .lineLimit(1)

            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(status(now: ctx.date))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func status(now: Date) -> String {
        if item.state.cancelled { return "Поездка отменена" }
        let dep = item.state.departure, arr = item.state.arrival
        if now < dep { return "Отправление через \(span(dep.timeIntervalSince(now)))" }
        if now < arr { return "В пути · прибытие через \(span(arr.timeIntervalSince(now)))" }
        return "Поездка завершена"
    }

    private func span(_ t: TimeInterval) -> String {
        let m = max(Int(t / 60), 0)
        return m >= 60 ? "\(m / 60) ч \(m % 60) мин" : "\(m) мин"
    }
}
