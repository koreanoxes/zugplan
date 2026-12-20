import ActivityKit
import Foundation

/// Одна часть поездки (поезд / автобус) для Live Activity
struct TripLegInfo: Codable, Hashable {
    var line: String
    var product: String
    /// Цвет из палитры приложения, hex без «#»
    var color: String
    var from: String
    var to: String
    var plannedDeparture: Date
    var departure: Date
    var arrival: Date
    var platform: String?
}

/// Данные Live Activity (Dynamic Island и экран блокировки) для отслеживаемой поездки.
/// Файл общий для приложения и расширения виджетов.
struct TripActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var departure: Date
        var plannedDeparture: Date
        var arrival: Date
        var plannedArrival: Date
        var platform: String?
        var cancelled: Bool
        var realtime: Bool
    }

    var lineName: String
    var lineColor: String?
    var product: String
    var direction: String
    var fromName: String
    var toName: String
    var changes: Int
    /// Какая это поездка — чтобы не включить одну и ту же дважды
    var journeyKey: String?
    /// Все части поездки по порядку (у старых активностей — нет)
    var legs: [TripLegInfo]?
}

extension TripActivityAttributes {
    /// Какой транспорт сейчас главный: ещё не уехавший или тот, в котором едем
    func currentLegIndex(at now: Date) -> Int? {
        guard let legs, !legs.isEmpty else { return nil }
        if let i = legs.firstIndex(where: { $0.arrival > now }) { return i }
        return legs.count - 1
    }

    /// Следующий момент, когда картинка должна смениться (отправление или прибытие)
    func nextChange(after now: Date) -> Date? {
        guard let legs else { return nil }
        return legs.flatMap { [$0.departure, $0.arrival] }.filter { $0 > now }.min()
    }
}
