import ActivityKit
import Foundation
import SwiftUI

enum LiveActivityManager {
    static var isEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static var activities: [Activity<TripActivityAttributes>] { Activity<TripActivityAttributes>.activities }

    static func key(for journey: Journey) -> String { journey.id }

    static func isTracking(_ journey: Journey) -> Bool {
        activities.contains { $0.attributes.journeyKey == key(for: journey) && $0.activityState == .active }
    }

    /// Начать отслеживание поездки в Dynamic Island / на экране блокировки.
    /// Можно следить за несколькими поездками сразу.
    static func start(journey: Journey) async throws {
        guard isEnabled else {
            throw APIError(message: "Live Activities выключены: Настройки iPhone → Zugplan → Live Activities.")
        }
        guard let first = journey.rideLegs.first,
              let last = journey.rideLegs.last,
              let dep = first.departure ?? first.plannedDeparture,
              let arr = last.arrival ?? last.plannedArrival else {
            throw APIError(message: "В этой поездке нет данных для отслеживания.")
        }

        await end(journey: journey)

        let attributes = TripActivityAttributes(
            lineName: first.line?.name ?? "",
            // та же палитра, что и в приложении, а не случайный цвет перевозчика
            lineColor: paletteHex(product: first.line?.product, name: first.line?.name),
            product: first.line?.product ?? "",
            direction: first.direction ?? "",
            fromName: first.origin?.displayName ?? "",
            toName: last.destination?.displayName ?? "",
            changes: journey.changes,
            journeyKey: key(for: journey)
        )
        let state = TripActivityAttributes.ContentState(
            departure: dep,
            plannedDeparture: first.plannedDeparture ?? dep,
            arrival: arr,
            plannedArrival: last.plannedArrival ?? arr,
            platform: first.departurePlatform ?? first.plannedDeparturePlatform,
            cancelled: journey.isCancelled,
            realtime: journey.realtime
        )
        // staleDate = отправление: после него Dynamic Island переключается на прибытие
        PCSync.remember(journey, key: key(for: journey))
        do {
            _ = try Activity.request(attributes: attributes,
                                     content: ActivityContent(state: state, staleDate: dep),
                                     pushType: nil)
        } catch {
            throw APIError(message: "iOS не разрешила ещё одну Live Activity (обычно не больше 5 сразу). Отключите лишние на вкладке «Слежу».")
        }
    }

    static func end(journey: Journey) async {
        for a in activities where a.attributes.journeyKey == key(for: journey) {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func end(id: String) async {
        for a in activities where a.id == id {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    static func endAll() async {
        for a in activities {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Убрать активности, поездка которых уже закончилась.
    static func endFinished() async {
        let now = Date()
        for a in activities where a.content.state.arrival.addingTimeInterval(10 * 60) < now {
            await a.end(nil, dismissalPolicy: .immediate)
        }
    }
}

/// Список отслеживаемых поездок для вкладки «Слежу»; обновляется сам.
@MainActor
final class TrackingStore: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let attributes: TripActivityAttributes
        let state: TripActivityAttributes.ContentState
    }

    @Published private(set) var items: [Item] = []
    private var watcher: Task<Void, Never>?

    init() {
        refresh()
        watcher = Task { [weak self] in
            for await activity in Activity<TripActivityAttributes>.activityUpdates {
                self?.refresh()
                // следим и за окончанием каждой (смахнули с экрана блокировки и т.п.)
                Task { [weak self] in
                    for await _ in activity.activityStateUpdates { self?.refresh() }
                }
            }
        }
        for a in LiveActivityManager.activities {
            Task { [weak self] in
                for await _ in a.activityStateUpdates { self?.refresh() }
            }
        }
    }

    deinit { watcher?.cancel() }

    func refresh() {
        let previous = Set(items.map(\.id))
        items = LiveActivityManager.activities
            .filter { $0.activityState == .active || $0.activityState == .stale }
            .map { Item(id: $0.id, attributes: $0.attributes, state: $0.content.state) }
            .sorted { $0.state.departure < $1.state.departure }
        // список изменился — сообщить ПК
        if Set(items.map(\.id)) != previous {
            Task { await PCSync.shared.push() }
        }
    }

    func end(_ item: Item) {
        Task {
            await LiveActivityManager.end(id: item.id)
            refresh()
        }
    }

    func endAll() {
        Task {
            await LiveActivityManager.endAll()
            refresh()
        }
    }
}
