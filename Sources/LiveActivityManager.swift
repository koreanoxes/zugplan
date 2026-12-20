import ActivityKit
import Foundation

enum LiveActivityManager {
    static var isEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static var hasActive: Bool { !Activity<TripActivityAttributes>.activities.isEmpty }

    /// Начать отслеживание поездки в Dynamic Island / на экране блокировки.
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

        await endAll()

        let attributes = TripActivityAttributes(
            lineName: first.line?.name ?? "",
            // та же палитра, что и в приложении, а не случайный цвет перевозчика
            lineColor: paletteHex(product: first.line?.product, name: first.line?.name),
            product: first.line?.product ?? "",
            direction: first.direction ?? "",
            fromName: first.origin?.displayName ?? "",
            toName: last.destination?.displayName ?? "",
            changes: journey.changes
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
        // staleDate = отправление: после него Dynamic Island переключается на время прибытия
        _ = try Activity.request(attributes: attributes,
                                 content: ActivityContent(state: state, staleDate: dep),
                                 pushType: nil)
    }

    static func endAll() async {
        for activity in Activity<TripActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Убрать активности, поездка которых уже закончилась.
    static func endFinished() async {
        let now = Date()
        for activity in Activity<TripActivityAttributes>.activities
        where activity.content.state.arrival.addingTimeInterval(10 * 60) < now {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
