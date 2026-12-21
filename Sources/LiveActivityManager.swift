import ActivityKit
import Foundation
import SwiftUI

/// Полные данные отслеживаемых поездок, чтобы открыть их с вкладки «Слежу»
enum TrackedJourneys {
    private static let key = "trackedJourneys.v1"

    static func save(_ journey: Journey, key k: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        if let data = try? JSONEncoder().encode(journey) { all[k] = data }
        // старые поездки (давно приехавшие) не копим
        let now = Date()
        all = all.filter { _, d in
            guard let j = try? JSONDecoder().decode(Journey.self, from: d),
                  let arr = j.arrival ?? j.plannedArrival else { return false }
            return arr.addingTimeInterval(24 * 3600) > now
        }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func journey(for k: String?) -> Journey? {
        guard let k, let d = (UserDefaults.standard.dictionary(forKey: key) as? [String: Data])?[k] else { return nil }
        return try? JSONDecoder().decode(Journey.self, from: d)
    }
}

enum LiveActivityManager {
    static var isEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    static var activities: [Activity<TripActivityAttributes>] { Activity<TripActivityAttributes>.activities }

    static func key(for journey: Journey) -> String { journey.id }

    static func isTracking(_ journey: Journey) -> Bool {
        activities.contains { $0.attributes.journeyKey == key(for: journey)
            && ($0.activityState == .active || $0.activityState == .stale) }
    }

    /// Начать отслеживание поездки в Dynamic Island / на экране блокировки.
    /// Можно следить за несколькими поездками сразу.
    static func start(journey: Journey) async throws {
        guard isEnabled else {
            throw APIError(message: "Live Activities выключены: Настройки iPhone → Zugplan → Live Activities.")
        }
        guard let first = journey.rideLegs.first,
              let last = journey.rideLegs.last,
              let state = contentState(for: journey) else {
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
        // staleDate = ближайшая смена (отправление/прибытие): iOS перерисует остров в этот момент
        PCSync.remember(journey, key: key(for: journey))
        TrackedJourneys.save(journey, key: key(for: journey))
        do {
            _ = try Activity.request(attributes: attributes,
                                     content: ActivityContent(state: state,
                                                              staleDate: state.legs?.nextChange(after: Date()) ?? state.departure),
                                     pushType: nil)
        } catch {
            throw APIError(message: "iOS не разрешила ещё одну Live Activity (обычно не больше 5 сразу). Отключите лишние на вкладке «Слежу».")
        }
    }

    /// Изменяемая часть активности: времена, пути, отмены
    private static func contentState(for journey: Journey) -> TripActivityAttributes.ContentState? {
        guard let first = journey.rideLegs.first,
              let last = journey.rideLegs.last,
              let dep = first.departure ?? first.plannedDeparture,
              let arr = last.arrival ?? last.plannedArrival else { return nil }
        return .init(
            departure: dep,
            plannedDeparture: first.plannedDeparture ?? dep,
            arrival: arr,
            plannedArrival: last.plannedArrival ?? arr,
            platform: first.departurePlatform ?? first.plannedDeparturePlatform,
            cancelled: journey.isCancelled,
            realtime: journey.realtime,
            legs: journey.rideLegs.compactMap { l -> TripLegInfo? in
                guard let d = l.departure ?? l.plannedDeparture,
                      let a = l.arrival ?? l.plannedArrival else { return nil }
                return TripLegInfo(line: l.line?.name ?? "", product: l.line?.product ?? "",
                                   color: paletteHex(product: l.line?.product, name: l.line?.name),
                                   from: l.origin?.displayName ?? "", to: l.destination?.displayName ?? "",
                                   plannedDeparture: l.plannedDeparture ?? d, departure: d, arrival: a,
                                   platform: l.departurePlatform ?? l.plannedDeparturePlatform)
            }
        )
    }

    /// Показать свежие данные в острове и запомнить их для «Слежу» и ПК
    static func update(journey: Journey) async {
        let k = key(for: journey)
        guard let state = contentState(for: journey) else { return }
        let mine = activities.filter {
            $0.attributes.journeyKey == k && ($0.activityState == .active || $0.activityState == .stale)
        }
        guard !mine.isEmpty else { return }
        PCSync.remember(journey, key: k)
        TrackedJourneys.save(journey, key: k)
        for a in mine {
            await a.update(ActivityContent(state: state, staleDate: state.legs?.nextChange(after: Date())))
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

    /// Пока приложение открыто: передвинуть «точку смены» на следующую пересадку,
    /// чтобы остров перерисовался и показал следующий транспорт.
    static func advance() async {
        let now = Date()
        for a in activities where a.activityState == .active || a.activityState == .stale {
            guard let next = (a.content.state.legs ?? a.attributes.legs)?.nextChange(after: now) else { continue }
            if a.content.staleDate != next {
                await a.update(ActivityContent(state: a.content.state, staleDate: next))
            }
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

    /// Потянули вниз: свежие данные для всех отслеживаемых поездок. false — что-то не загрузилось
    func reload() async -> Bool {
        var ok = true
        for item in items {
            guard let journey = TrackedJourneys.journey(for: item.attributes.journeyKey) else { continue }
            let result = await JourneyRefresher.refresh(journey)
            if result.failed > 0 { ok = false }
            if result.updated > 0 { await LiveActivityManager.update(journey: result.journey) }
        }
        refresh()
        await PCSync.shared.push()
        return ok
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
