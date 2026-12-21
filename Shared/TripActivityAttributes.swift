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
        /// Все части поездки по порядку; здесь, а не в атрибутах, чтобы их можно было обновить
        var legs: [TripLegInfo]?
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
    /// Части поездки у активностей, включённых до версии 3.2
    var legs: [TripLegInfo]?
}

extension Array where Element == TripLegInfo {
    /// Какой транспорт сейчас главный: ещё не уехавший или тот, в котором едем
    func currentIndex(at now: Date) -> Int? {
        firstIndex { $0.arrival > now } ?? indices.last
    }

    /// Следующий момент, когда картинка должна смениться (отправление или прибытие)
    func nextChange(after now: Date) -> Date? {
        flatMap { [$0.departure, $0.arrival] }.filter { $0 > now }.min()
    }
}
